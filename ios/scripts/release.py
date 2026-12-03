#!/usr/bin/env python3
"""Validate and upload ezDealTrack from a trusted GitHub-hosted macOS job.

No credentials are embedded here. Apple secrets are provided only to the prepare
and upload steps by the app-store GitHub environment.
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shlex
import shutil
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid


REPOSITORY = "LexRunsAds/mydealtracker-online"
TEAM_ID = "BR7BCGPYDR"
BUNDLE_ID = "com.ezdealtrack.app"
APPLE_APP_ID = "6841740274"
MARKETING_VERSION = "1.0.0"
REQUIRED_JOBS = {
    "Backend contract and isolation tests",
    "Native simulator build and tests",
}
SECRET_NAMES = {
    "APPLE_DISTRIBUTION_P12_BASE64",
    "APPLE_DISTRIBUTION_P12_PASSWORD",
    "APPLE_PROVISIONING_PROFILE_BASE64",
    "APP_STORE_CONNECT_PRIVATE_KEY",
    "APP_STORE_CONNECT_KEY_ID",
    "APP_STORE_CONNECT_ISSUER_ID",
    "GH_TOKEN",
}


class ReleaseError(ValueError):
    """A release prerequisite was not established."""


def require(condition: bool, message: str) -> None:
    if not condition:
        raise ReleaseError(message)


def validate_build_number(value: str) -> str:
    require(isinstance(value, str) and re.fullmatch(r"[1-9][0-9]{0,3}", value) is not None,
            "Build number must be an integer from 1 to 9999, increased for each upload.")
    return value


def _uuid(value: object) -> str:
    require(isinstance(value, str) and re.fullmatch(
        r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", value) is not None,
        "A canonical UUID is required.")
    uuid.UUID(value)
    return value


def _utc(value: dt.datetime) -> dt.datetime:
    return value.replace(tzinfo=dt.timezone.utc) if value.tzinfo is None else value.astimezone(dt.timezone.utc)


def validate_profile(profile: dict, team_id: str, bundle_id: str,
                     identity_sha1: str, now: dt.datetime | None = None) -> dict:
    require(isinstance(profile, dict), "Invalid provisioning profile.")
    profile_uuid = _uuid(profile.get("UUID"))
    name = profile.get("Name")
    require(isinstance(name, str) and bool(name.strip()) and not any(c in name for c in "\r\n\x00"),
            "The profile must have a valid name.")
    teams = profile.get("TeamIdentifier")
    require(isinstance(teams, list) and team_id in teams, "The profile belongs to a different Apple team.")
    platforms = profile.get("Platform")
    require(isinstance(platforms, list) and "iOS" in platforms, "An iOS profile is required.")
    entitlements = profile.get("Entitlements")
    require(isinstance(entitlements, dict), "Profile entitlements are missing.")
    require(entitlements.get("application-identifier") == team_id + "." + bundle_id,
            "The profile does not match the registered ezDealTrack app identifier.")
    require(entitlements.get("com.apple.developer.team-identifier") == team_id,
            "Profile entitlements do not match the Apple team.")
    require(entitlements.get("get-task-allow") is False, "A development profile cannot be uploaded.")
    require(entitlements.get("beta-reports-active") is True, "An App Store distribution profile is required.")
    require("ProvisionedDevices" not in profile, "Ad hoc and development profiles are not accepted.")
    require("ProvisionsAllDevices" not in profile or profile["ProvisionsAllDevices"] is False,
            "An enterprise profile cannot be used for this App Store release.")
    expires = profile.get("ExpirationDate")
    require(isinstance(expires, dt.datetime), "Profile expiration is missing or malformed.")
    now = now or dt.datetime.now(dt.timezone.utc)
    require(_utc(expires) > _utc(now), "The provisioning profile has expired.")
    require(isinstance(identity_sha1, str) and re.fullmatch(r"[0-9a-fA-F]{40}", identity_sha1) is not None,
            "The signing identity fingerprint is malformed.")
    certificates = profile.get("DeveloperCertificates")
    require(isinstance(certificates, list) and certificates and all(isinstance(c, bytes) for c in certificates),
            "The profile's distribution certificates are missing or malformed.")
    require(any(hashlib.sha1(c).hexdigest().upper() == identity_sha1.upper() for c in certificates),
            "The profile does not contain the imported signing certificate.")
    return {
        "profile_uuid": profile_uuid,
        "profile_name": name,
        "identity_sha1": identity_sha1.upper(),
        "team_id": team_id,
        "bundle_id": bundle_id,
    }


def select_verification_run(runs: list[dict], sha: str, repository: str) -> dict:
    candidates = []
    for run in runs:
        if not isinstance(run, dict):
            continue
        head_repo = run.get("head_repository")
        if not isinstance(head_repo, dict):
            continue
        if (run.get("path") == ".github/workflows/ios.yml"
                and run.get("event") in {"push", "workflow_dispatch"}
                and run.get("head_branch") == "main"
                and run.get("head_sha") == sha
                and run.get("status") == "completed"
                and run.get("conclusion") == "success"
                and str(head_repo.get("full_name", "")).lower() == repository.lower()
                and type(run.get("id")) is int and run["id"] > 0):
            candidates.append(run)
    require(bool(candidates), "This exact main commit has no successful iPhone verification run. Run iPhone app verification on main, wait for it to pass, then run the upload workflow again.")
    return max(candidates, key=lambda run: run["id"])


def validate_jobs(jobs: list[dict]) -> None:
    for name in REQUIRED_JOBS:
        matches = [job for job in jobs if isinstance(job, dict) and job.get("name") == name]
        require(len(matches) == 1, "Verification is missing a unique required job: " + name)
        require(matches[0].get("status") == "completed" and matches[0].get("conclusion") == "success",
                "Required verification did not pass: " + name)


class _NoRedirects(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ReleaseError("GitHub API redirected; verify the repository configuration before retrying.")


def _github_get(route: str) -> dict:
    token = os.environ.get("GH_TOKEN", "")
    require(bool(token), "The read-only GitHub token is unavailable.")
    require(route.startswith("/repos/" + REPOSITORY + "/"), "Unexpected GitHub API route.")
    request = urllib.request.Request("https://api.github.com" + route, headers={
        "Authorization": "Bearer " + token,
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "ezDealTrack-release-preflight",
    })
    try:
        with urllib.request.build_opener(_NoRedirects).open(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        raise ReleaseError("GitHub verification lookup failed with HTTP " + str(error.code)) from None
    except urllib.error.URLError:
        raise ReleaseError("GitHub verification lookup could not connect.") from None


def _summary(text: str) -> None:
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path:
        with open(path, "a", encoding="utf-8") as output:
            output.write(text + "\n")


def preflight() -> None:
    require(os.environ.get("GITHUB_REPOSITORY") == REPOSITORY, "Release is restricted to the owner repository.")
    require(os.environ.get("GITHUB_REF") == "refs/heads/main", "Run the release workflow from main.")
    require(os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch", "Release must be started manually.")
    sha = os.environ.get("GITHUB_SHA", "")
    require(re.fullmatch(r"[0-9a-f]{40}", sha) is not None, "Missing immutable source commit.")
    number = validate_build_number(os.environ.get("BUILD_NUMBER", ""))
    query = urllib.parse.urlencode({"head_sha": sha, "status": "success", "per_page": 100})
    response = _github_get(f"/repos/{REPOSITORY}/actions/workflows/ios.yml/runs?{query}")
    run = select_verification_run(response.get("workflow_runs", []), sha, REPOSITORY)
    job_response = _github_get(f"/repos/{REPOSITORY}/actions/runs/{run['id']}/jobs?per_page=100")
    require(job_response.get("total_count", 0) <= 100, "Verification job pagination must be reviewed.")
    validate_jobs(job_response.get("jobs", []))
    print("Verified exact main source " + sha + " for build " + number)
    _summary(f"### Release preflight\n\nSource: `{sha}`\n\nBuild: `{MARKETING_VERSION} ({number})`\n\nPassed [iPhone verification](https://github.com/{REPOSITORY}/actions/runs/{run['id']}).")


def _work_dir(create: bool = False) -> Path:
    temp = os.environ.get("RUNNER_TEMP")
    require(bool(temp), "RUNNER_TEMP is required.")
    base = Path(temp).resolve()
    work = base / "ezdealtrack-app-store"
    require(not work.is_symlink(), "Unexpected signing-directory symlink.")
    if create:
        work.mkdir(mode=0o700, parents=False, exist_ok=False)
    return work


def _tool_env() -> dict:
    return {key: value for key, value in os.environ.items() if key not in SECRET_NAMES}


def _run(args: list[str], capture: bool = True) -> bytes:
    result = subprocess.run(args, env=_tool_env(),
                            stdout=subprocess.PIPE if capture else None,
                            stderr=subprocess.PIPE if capture else None)
    if result.returncode:
        raise ReleaseError(Path(args[0]).name + " failed (exit " + str(result.returncode) + "). Check the selected certificate/profile and the build log.")
    return result.stdout or b""


def _write_private(path: Path, content: bytes) -> None:
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as output:
        output.write(content)


def _decode_secret(name: str) -> bytes:
    value = os.environ.get(name, "")
    require(bool(value), "Missing GitHub environment secret: " + name)
    try:
        return base64.b64decode("".join(value.split()), validate=True)
    except (ValueError, UnicodeError):
        raise ReleaseError("Invalid Base64 in GitHub environment secret: " + name) from None


def _profile_paths(profile_uuid: str) -> list[Path]:
    _uuid(profile_uuid)
    return [
        Path.home() / "Library/MobileDevice/Provisioning Profiles" / (profile_uuid + ".mobileprovision"),
        Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles" / (profile_uuid + ".mobileprovision"),
    ]


def _state(work: Path) -> dict:
    return json.loads((work / "state.json").read_text())


def _save_state(work: Path, state: dict) -> None:
    path = work / "state.json"
    path.write_text(json.dumps(state), encoding="utf-8")
    path.chmod(0o600)


def prepare() -> None:
    require(sys.platform == "darwin", "Signing requires the GitHub-hosted macOS runner.")
    work = _work_dir(create=True)
    originals = shlex.split(_run(["security", "list-keychains", "-d", "user"]).decode())
    state = {"original_keychains": originals, "installed_profiles": []}
    _save_state(work, state)
    password = os.environ.get("APPLE_DISTRIBUTION_P12_PASSWORD", "")
    require(bool(password), "Missing GitHub environment secret: APPLE_DISTRIBUTION_P12_PASSWORD")
    certificate = work / "distribution.p12"
    profile_file = work / "distribution.mobileprovision"
    _write_private(certificate, _decode_secret("APPLE_DISTRIBUTION_P12_BASE64"))
    _write_private(profile_file, _decode_secret("APPLE_PROVISIONING_PROFILE_BASE64"))
    keychain = work / "signing.keychain-db"
    keychain_password = secrets.token_urlsafe(32)
    print("::add-mask::" + keychain_password)
    _run(["security", "create-keychain", "-p", keychain_password, str(keychain)])
    _run(["security", "set-keychain-settings", "-lut", "7200", str(keychain)])
    _run(["security", "unlock-keychain", "-p", keychain_password, str(keychain)])
    _run(["security", "import", str(certificate), "-P", password, "-A", "-t", "cert", "-f", "pkcs12", "-k", str(keychain)])
    certificate.unlink()
    _run(["security", "set-key-partition-list", "-S", "apple-tool:,apple:,codesign:", "-s", "-k", keychain_password, str(keychain)])
    _run(["security", "list-keychains", "-d", "user", "-s", str(keychain), *originals])
    identities = _run(["security", "find-identity", "-v", "-p", "codesigning", str(keychain)]).decode()
    matches = re.findall(r'^\s*\d+\)\s+([A-Fa-f0-9]{40})\s+"([^"]+)"', identities, re.MULTILINE)
    require(len(matches) == 1, "Import one valid Apple Distribution identity, including its private key.")
    identity, label = matches[0]
    require(label.startswith(("Apple Distribution:", "iPhone Distribution:")) and label.endswith("(" + TEAM_ID + ")"),
            "The signing identity is not an Apple distribution certificate for this team.")
    profile = plistlib.loads(_run(["security", "cms", "-D", "-i", str(profile_file)]))
    state.update(validate_profile(profile, TEAM_ID, BUNDLE_ID, identity))
    _save_state(work, state)
    for target in _profile_paths(state["profile_uuid"]):
        target.parent.mkdir(parents=True, exist_ok=True)
        require(not target.exists(), "A profile with this UUID already exists on the runner.")
        _write_private(target, profile_file.read_bytes())
        state["installed_profiles"].append(str(target))
        _save_state(work, state)
    print("Prepared the matching App Store signing identity and profile.")


def _check_xcode() -> None:
    version = _run(["xcodebuild", "-version"]).decode()
    match = re.search(r"Xcode\s+(\d+)", version)
    require(match is not None and int(match.group(1)) >= 26, "Xcode 26 or newer is required.")


def _verify_archive(work: Path, number: str) -> None:
    app = work / "ezDealTrack.xcarchive/Products/Applications/ezDealTrack.app"
    require(app.is_dir(), "The iPhone archive is missing.")
    info = plistlib.loads((app / "Info.plist").read_bytes())
    require(info.get("CFBundleIdentifier") == BUNDLE_ID, "Archived bundle ID does not match App Store Connect.")
    require(info.get("CFBundleShortVersionString") == MARKETING_VERSION and info.get("CFBundleVersion") == number,
            "The archive version/build does not match the requested release.")
    require(info.get("CFBundleSupportedPlatforms") == ["iPhoneOS"], "A device archive, not a simulator app, is required.")
    _run(["codesign", "--verify", "--deep", "--strict", str(app)])
    entitlements = plistlib.loads(_run(["codesign", "-d", "--entitlements", ":-", str(app)]))
    require(entitlements.get("application-identifier") == TEAM_ID + "." + BUNDLE_ID
            and entitlements.get("com.apple.developer.team-identifier") == TEAM_ID
            and entitlements.get("get-task-allow", False) is False,
            "The archived app has unexpected signing entitlements.")


def archive() -> None:
    _check_xcode()
    work = _work_dir()
    state = _state(work)
    number = validate_build_number(os.environ.get("BUILD_NUMBER", ""))
    _run([
        "xcodebuild", "archive", "-project", "ios/ezDealTrack.xcodeproj",
        "-scheme", "ezDealTrack", "-configuration", "Release",
        "-destination", "generic/platform=iOS",
        "-archivePath", str(work / "ezDealTrack.xcarchive"),
        "-derivedDataPath", str(work / "DerivedData"),
        "DEVELOPMENT_TEAM=" + TEAM_ID,
        "CURRENT_PROJECT_VERSION=" + number,
        "MARKETING_VERSION=" + MARKETING_VERSION,
        "CODE_SIGN_STYLE=Manual", "CODE_SIGNING_ALLOWED=YES",
        "CODE_SIGN_IDENTITY=" + state["identity_sha1"],
        "PROVISIONING_PROFILE_SPECIFIER=" + state["profile_uuid"],
        "OTHER_CODE_SIGN_FLAGS=--keychain " + shlex.quote(str(work / "signing.keychain-db")),
    ], capture=False)
    _verify_archive(work, number)
    print("Verified the signed iPhone archive for " + BUNDLE_ID)


def upload() -> None:
    work = _work_dir()
    state = _state(work)
    number = validate_build_number(os.environ.get("BUILD_NUMBER", ""))
    _verify_archive(work, number)
    key_id = os.environ.get("APP_STORE_CONNECT_KEY_ID", "")
    issuer_id = os.environ.get("APP_STORE_CONNECT_ISSUER_ID", "")
    require(re.fullmatch(r"[A-Z0-9]{10}", key_id) is not None, "The App Store Connect Key ID must contain 10 letters/digits.")
    _uuid(issuer_id)
    private_key = os.environ.get("APP_STORE_CONNECT_PRIVATE_KEY", "").strip()
    require(private_key.startswith("-----BEGIN PRIVATE KEY-----") and len(private_key) <= 16384,
            "Missing or malformed App Store Connect private .p8 key.")
    key_path = work / ("AuthKey_" + key_id + ".p8")
    _write_private(key_path, (private_key + "\n").encode())
    _run(["openssl", "pkey", "-in", str(key_path), "-noout"])
    options = {
        "method": "app-store-connect", "destination": "upload",
        "teamID": TEAM_ID, "signingStyle": "manual",
        "signingCertificate": state["identity_sha1"],
        "provisioningProfiles": {BUNDLE_ID: state["profile_uuid"]},
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True, "stripSwiftSymbols": True,
    }
    options_path = work / "ExportOptions.plist"
    _write_private(options_path, plistlib.dumps(options))
    _run([
        "xcodebuild", "-exportArchive", "-archivePath", str(work / "ezDealTrack.xcarchive"),
        "-exportPath", str(work / "export"), "-exportOptionsPlist", str(options_path),
        "-authenticationKeyPath", str(key_path), "-authenticationKeyID", key_id,
        "-authenticationKeyIssuerID", issuer_id,
    ], capture=False)
    _summary(f"### Uploaded to App Store Connect\n\nApp: `{APPLE_APP_ID}` / `{BUNDLE_ID}`\n\nVersion/build: `{MARKETING_VERSION} ({number})`\n\nApple still needs to process the upload. Check the app's TestFlight tab. This workflow does not submit App Review or release the app publicly.")
    print("Upload command succeeded. Check App Store Connect for processing and TestFlight availability.")


def cleanup() -> None:
    work = _work_dir()
    if not work.exists():
        return
    try:
        state = _state(work) if (work / "state.json").is_file() else {}
        originals = state.get("original_keychains")
        if isinstance(originals, list) and all(isinstance(path, str) for path in originals) and originals:
            subprocess.run(["security", "list-keychains", "-d", "user", "-s", *originals],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        if state.get("profile_uuid"):
            allowed = set(_profile_paths(state["profile_uuid"]))
            installed = state.get("installed_profiles", [])
            require(isinstance(installed, list), "Unexpected profile cleanup state.")
            for entry in installed:
                require(isinstance(entry, str) and Path(entry) in allowed, "Unexpected profile cleanup path.")
                Path(entry).unlink(missing_ok=True)
        keychain = work / "signing.keychain-db"
        if keychain.exists():
            subprocess.run(["security", "delete-keychain", str(keychain)],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
    finally:
        shutil.rmtree(work)
    print("Removed temporary signing files. Apple certificates and profiles were not revoked.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("preflight", "prepare", "archive", "upload", "cleanup"))
    args = parser.parse_args()
    try:
        globals()[args.command]()
    except (ReleaseError, OSError, plistlib.InvalidFileException, json.JSONDecodeError) as error:
        print("Release stopped: " + str(error), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
