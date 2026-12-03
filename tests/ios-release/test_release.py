"""Offline release-gate tests. All profile/certificate data is synthetic."""

from copy import deepcopy
from datetime import datetime, timedelta, timezone
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
HELPER_PATH = REPOSITORY_ROOT / "ios" / "scripts" / "release.py"
SPEC = importlib.util.spec_from_file_location("ezdealtrack_release", HELPER_PATH)
release = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = release
SPEC.loader.exec_module(release)

TEAM_ID = "TESTTEAM01"
BUNDLE_ID = "com.example.ezdealtrack.tests"
PROFILE_UUID = "12345678-1234-4234-8234-123456789abc"
NOW = datetime(2026, 12, 2, 12, 0, tzinfo=timezone.utc)
# These bytes test fingerprint membership only; they are not a usable certificate.
CERTIFICATE = b"synthetic distribution certificate fixture"
OTHER_CERTIFICATE = b"different synthetic certificate fixture"
IDENTITY_SHA1 = hashlib.sha1(CERTIFICATE).hexdigest().upper()
SHA = "7ed43c6847a3eb71e117e3b8df53295bd9b298b3"
REPOSITORY = "LexRunsAds/mydealtracker-online"
REQUIRED_JOBS = (
    "Backend contract and isolation tests",
    "Native simulator build and tests",
)


def profile_fixture():
    return {
        "UUID": PROFILE_UUID,
        "Name": "Synthetic ezDealTrack App Store Profile",
        "TeamIdentifier": [TEAM_ID],
        "Platform": ["iOS"],
        "ExpirationDate": NOW + timedelta(days=30),
        "DeveloperCertificates": [CERTIFICATE],
        "Entitlements": {
            "application-identifier": f"{TEAM_ID}.{BUNDLE_ID}",
            "com.apple.developer.team-identifier": TEAM_ID,
            "get-task-allow": False,
            "beta-reports-active": True,
        },
    }


def run_fixture(run_id=100, **changes):
    result = {
        "id": run_id,
        "path": ".github/workflows/ios.yml",
        "event": "push",
        "head_branch": "main",
        "head_sha": SHA,
        "status": "completed",
        "conclusion": "success",
        "head_repository": {"full_name": REPOSITORY},
    }
    result.update(changes)
    return result


def jobs_fixture():
    return [
        {"name": name, "status": "completed", "conclusion": "success"}
        for name in REQUIRED_JOBS
    ]


class BuildNumberTests(unittest.TestCase):
    def test_accepts_supported_positive_integer_boundaries(self):
        for value in ("1", "2", "99", "1000", "9999"):
            with self.subTest(value=value):
                self.assertEqual(release.validate_build_number(value), value)

    def test_rejects_zero_leading_zeros_and_out_of_range_values(self):
        for value in ("", "0", "00", "01", "0001", "10000", "999999999", "-1", "+1"):
            with self.subTest(value=value):
                with self.assertRaises(release.ReleaseError):
                    release.validate_build_number(value)

    def test_rejects_whitespace_unicode_digits_and_version_strings(self):
        for value in (" 1", "1 ", "1\n", "\t1", "1.0", "1.2.3", "1e2", "١", "１"):
            with self.subTest(value=value):
                with self.assertRaises(release.ReleaseError):
                    release.validate_build_number(value)

    def test_rejects_shell_and_workflow_injection_payloads(self):
        for value in ("1; id", "$(id)", "`id`", "1 && true", "1\nEVIL=1", "${{ secrets.KEY }}", "1/../../tmp"):
            with self.subTest(value=value):
                with self.assertRaises(release.ReleaseError):
                    release.validate_build_number(value)


class ProfileTests(unittest.TestCase):
    def validate(self, profile=None, identity_sha1=IDENTITY_SHA1):
        return release.validate_profile(
            profile_fixture() if profile is None else profile,
            TEAM_ID,
            BUNDLE_ID,
            identity_sha1,
            now=NOW,
        )

    def assert_rejected(self, profile, identity_sha1=IDENTITY_SHA1):
        with self.assertRaises(release.ReleaseError):
            self.validate(profile, identity_sha1)

    def test_accepts_distribution_profile_and_returns_signing_metadata(self):
        profile = profile_fixture()
        result = self.validate(profile)
        self.assertEqual(result["profile_uuid"], PROFILE_UUID)
        self.assertEqual(result["profile_name"], profile["Name"])
        self.assertEqual(result["identity_sha1"].upper(), IDENTITY_SHA1)
        self.assertEqual(result["team_id"], TEAM_ID)
        self.assertEqual(result["bundle_id"], BUNDLE_ID)

    def test_accepts_naive_plist_expiration_as_utc(self):
        profile = profile_fixture()
        profile["ExpirationDate"] = (NOW + timedelta(minutes=1)).replace(tzinfo=None)
        self.assertEqual(self.validate(profile)["profile_uuid"], PROFILE_UUID)

    def test_accepts_case_insensitive_identity_hash_and_matching_certificate_in_list(self):
        profile = profile_fixture()
        profile["DeveloperCertificates"] = [OTHER_CERTIFICATE, CERTIFICATE]
        self.assertEqual(self.validate(profile, IDENTITY_SHA1.lower())["identity_sha1"].upper(), IDENTITY_SHA1)

    def test_accepts_explicit_false_all_devices_flag(self):
        profile = profile_fixture()
        profile["ProvisionsAllDevices"] = False
        self.assertEqual(self.validate(profile)["team_id"], TEAM_ID)

    def test_rejects_missing_required_profile_fields(self):
        for key in ("UUID", "Name", "TeamIdentifier", "Platform", "ExpirationDate", "DeveloperCertificates", "Entitlements"):
            with self.subTest(key=key):
                profile = profile_fixture()
                del profile[key]
                self.assert_rejected(profile)

    def test_rejects_unsafe_or_noncanonical_uuid(self):
        for value in ("", None, "../profile", "../../tmp/signing", "12345678123442348234123456789abc",
                      "{12345678-1234-4234-8234-123456789abc}", "zzzzzzzz-1234-4234-8234-123456789abc",
                      PROFILE_UUID + "\n", "/" + PROFILE_UUID):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["UUID"] = value
                self.assert_rejected(profile)

    def test_rejects_blank_or_nonstring_profile_names(self):
        for value in ("", " \t\n", None, 123, ["Profile"]):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["Name"] = value
                self.assert_rejected(profile)

    def test_rejects_wrong_or_invalid_team_list(self):
        for value in (["OTHERTEAM1"], [], None, TEAM_ID):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["TeamIdentifier"] = value
                self.assert_rejected(profile)

    def test_rejects_wrong_bundle_wildcard_or_application_prefix(self):
        for value in (f"{TEAM_ID}.com.other.app", f"{TEAM_ID}.*", f"OTHERTEAM1.{BUNDLE_ID}", BUNDLE_ID, None):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["Entitlements"]["application-identifier"] = value
                self.assert_rejected(profile)

    def test_rejects_wrong_entitlement_team_even_when_profile_team_matches(self):
        profile = profile_fixture()
        profile["Entitlements"]["com.apple.developer.team-identifier"] = "OTHERTEAM1"
        self.assert_rejected(profile)

    def test_rejects_missing_entitlements_and_development_debugging_access(self):
        for key in ("application-identifier", "com.apple.developer.team-identifier", "get-task-allow", "beta-reports-active"):
            with self.subTest(missing=key):
                profile = profile_fixture()
                del profile["Entitlements"][key]
                self.assert_rejected(profile)
        for value in (True, "false", "true", 0, 1, None):
            with self.subTest(get_task_allow=value):
                profile = profile_fixture()
                profile["Entitlements"]["get-task-allow"] = value
                self.assert_rejected(profile)

    def test_rejects_profiles_without_true_app_store_beta_entitlement(self):
        for value in (False, None, 0, 1, "true"):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["Entitlements"]["beta-reports-active"] = value
                self.assert_rejected(profile)

    def test_rejects_device_bound_profiles_even_when_device_list_is_empty(self):
        for value in ([], ["synthetic-device-id"], None):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["ProvisionedDevices"] = value
                self.assert_rejected(profile)

    def test_rejects_enterprise_and_malformed_all_devices_flags(self):
        for value in (True, "false", "true", 0, 1, None, []):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["ProvisionsAllDevices"] = value
                self.assert_rejected(profile)

    def test_rejects_non_ios_or_invalid_platform_lists(self):
        for value in ([], ["OSX"], ["tvOS"], "iOS", None):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["Platform"] = value
                self.assert_rejected(profile)

    def test_rejects_expired_profiles_including_exact_expiration_and_naive_dates(self):
        for value in (NOW, NOW - timedelta(seconds=1), NOW.replace(tzinfo=None),
                      (NOW - timedelta(days=1)).replace(tzinfo=None)):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["ExpirationDate"] = value
                self.assert_rejected(profile)

    def test_rejects_malformed_expiration_dates(self):
        for value in (None, "2099-01-01T00:00:00Z", 9999999999, True):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["ExpirationDate"] = value
                self.assert_rejected(profile)

    def test_rejects_profiles_without_the_selected_signing_certificate(self):
        for value in ([], [OTHER_CERTIFICATE], None, CERTIFICATE, ["not-certificate-bytes"]):
            with self.subTest(value=value):
                profile = profile_fixture()
                profile["DeveloperCertificates"] = value
                self.assert_rejected(profile)

    def test_rejects_invalid_signing_identity_fingerprints(self):
        for value in ("", "A" * 39, "A" * 41, "Z" * 40, IDENTITY_SHA1 + "\n", "$(id)"):
            with self.subTest(value=value):
                self.assert_rejected(profile_fixture(), value)


class VerificationRunTests(unittest.TestCase):
    def select(self, runs):
        return release.select_verification_run(runs, SHA, REPOSITORY)

    def test_selects_latest_successful_exact_source_run_numerically(self):
        runs = [run_fixture(99), run_fixture(100), run_fixture(101, conclusion="failure"), run_fixture(9)]
        self.assertEqual(self.select(runs)["id"], 100)

    def test_accepts_case_insensitive_repository_name(self):
        run = run_fixture(head_repository={"full_name": REPOSITORY.lower()})
        self.assertEqual(self.select([run])["id"], run["id"])

    def test_accepts_manual_verification_of_the_exact_main_commit(self):
        run = run_fixture(event="workflow_dispatch")
        self.assertEqual(self.select([run])["id"], run["id"])

    def test_rejects_empty_or_missing_successful_verification(self):
        with self.assertRaises(release.ReleaseError):
            self.select([])

    def test_rejects_other_workflow_events_branches_sources_and_repositories(self):
        changes = (
            {"path": ".github/workflows/unrelated.yml"},
            {"path": ".github/workflows/ios.yml@refs/heads/main"},
            {"event": "pull_request"},
            {"event": "workflow_run"},
            {"event": "pull_request_target"},
            {"head_branch": "feature/ezdealtrack-ios-app"},
            {"head_branch": "main-copy"},
            {"head_sha": "a" * 40},
            {"head_repository": {"full_name": "someone-else/mydealtracker-online"}},
            {"head_repository": None},
            {"event": "workflow_dispatch", "head_branch": "feature/ezdealtrack-ios-app"},
            {"event": "workflow_dispatch", "head_sha": "a" * 40},
            {"event": "workflow_dispatch", "head_repository": {"full_name": "someone-else/mydealtracker-online"}},
        )
        for change in changes:
            with self.subTest(change=change):
                with self.assertRaises(release.ReleaseError):
                    self.select([run_fixture(**change)])

    def test_rejects_incomplete_failed_cancelled_and_skipped_runs(self):
        for change in (
            {"status": "in_progress", "conclusion": None},
            {"status": "queued", "conclusion": None},
            {"status": "in_progress", "conclusion": "success"},
            {"conclusion": "failure"}, {"conclusion": "cancelled"},
            {"conclusion": "skipped"}, {"conclusion": "neutral"},
        ):
            with self.subTest(change=change):
                with self.assertRaises(release.ReleaseError):
                    self.select([run_fixture(**change)])

    def test_ignores_a_newer_unrelated_run(self):
        selected = self.select([run_fixture(1), run_fixture(999, head_sha="b" * 40)])
        self.assertEqual(selected["id"], 1)


class VerificationJobsTests(unittest.TestCase):
    def test_accepts_both_completed_successful_jobs_and_ignores_extra_jobs(self):
        jobs = jobs_fixture() + [{"name": "Optional unrelated job", "status": "completed", "conclusion": "skipped"}]
        self.assertIsNone(release.validate_jobs(jobs))

    def test_rejects_missing_required_jobs(self):
        for jobs in ([], jobs_fixture()[:1], jobs_fixture()[1:]):
            with self.subTest(jobs=jobs):
                with self.assertRaises(release.ReleaseError):
                    release.validate_jobs(jobs)

    def test_rejects_failed_skipped_cancelled_or_pending_required_jobs(self):
        for index, name in enumerate(REQUIRED_JOBS):
            for status, conclusion in (("completed", "failure"), ("completed", "skipped"),
                                       ("completed", "cancelled"), ("completed", "neutral"),
                                       ("queued", None), ("in_progress", None), ("in_progress", "success")):
                with self.subTest(name=name, status=status, conclusion=conclusion):
                    jobs = jobs_fixture()
                    jobs[index].update(status=status, conclusion=conclusion)
                    with self.assertRaises(release.ReleaseError):
                        release.validate_jobs(jobs)

    def test_rejects_duplicate_required_job_names_even_when_successful(self):
        for index in range(len(REQUIRED_JOBS)):
            with self.subTest(index=index):
                jobs = jobs_fixture()
                jobs.append(deepcopy(jobs[index]))
                with self.assertRaises(release.ReleaseError):
                    release.validate_jobs(jobs)

    def test_rejects_near_matching_job_names(self):
        for replacement in ("Backend contract and isolation tests ", "backend contract and isolation tests"):
            with self.subTest(replacement=replacement):
                jobs = jobs_fixture()
                jobs[0]["name"] = replacement
                with self.assertRaises(release.ReleaseError):
                    release.validate_jobs(jobs)


class CleanupTests(unittest.TestCase):
    def test_removes_only_recorded_installed_profile_after_partial_prepare(self):
        with tempfile.TemporaryDirectory(prefix="ezdealtrack-release-test-") as directory:
            root = Path(directory)
            work = root / "signing-work"
            work.mkdir()
            installed = root / "installed.mobileprovision"
            existing = root / "preexisting.mobileprovision"
            unrelated = root / "unrelated.file"
            installed.write_bytes(b"synthetic installed profile")
            existing.write_bytes(b"preexisting profile must remain")
            unrelated.write_bytes(b"unrelated file must remain")
            (work / "state.json").write_text(json.dumps({
                "profile_uuid": PROFILE_UUID,
                "installed_profiles": [str(installed)],
            }))
            with patch.object(release, "_work_dir", return_value=work), \
                    patch.object(release, "_profile_paths", return_value=[installed, existing]), \
                    patch.object(release.subprocess, "run") as command:
                release.cleanup()
            self.assertFalse(installed.exists())
            self.assertEqual(existing.read_bytes(), b"preexisting profile must remain")
            self.assertEqual(unrelated.read_bytes(), b"unrelated file must remain")
            self.assertFalse(work.exists())
            command.assert_not_called()

    def test_preserves_existing_profiles_when_prepare_recorded_no_installation(self):
        with tempfile.TemporaryDirectory(prefix="ezdealtrack-release-test-") as directory:
            root = Path(directory)
            work = root / "signing-work"
            work.mkdir()
            existing = root / "preexisting.mobileprovision"
            existing.write_bytes(b"preexisting profile must remain")
            (work / "state.json").write_text(json.dumps({"profile_uuid": PROFILE_UUID}))
            with patch.object(release, "_work_dir", return_value=work), \
                    patch.object(release, "_profile_paths", return_value=[existing]), \
                    patch.object(release.subprocess, "run") as command:
                release.cleanup()
            self.assertEqual(existing.read_bytes(), b"preexisting profile must remain")
            self.assertFalse(work.exists())
            command.assert_not_called()


if __name__ == "__main__":
    unittest.main()
