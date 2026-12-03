# ezDealTrack for iPhone

Native SwiftUI client for the existing ezDealTrack service. The app uses the website's accounts, API, and Cloudflare D1 records. It does not create a second customer database or require users to import deals.

## Build status and release boundary

The iPhone app has a passing unsigned simulator build at the commit recorded below. Apple signing, physical-device validation, TestFlight, review, and release remain before public distribution. The verification workflow builds and tests an **unsigned simulator app**; the separate manual release workflow is described under Windows uploading below.

Use `APP_STORE_RELEASE.md` for the release checklist, listing draft, privacy mapping, and owner-specific information still needed.

### Validation record

CI passed for source commit `43e4d1ca98f3eb9bc577193968067bfd52fddc14`: **30 native unit/API/store tests, 4 native UI tests, 20 backend tests, and 37 release-validation tests**, with zero failures. The public website build produced 13 assets, and both Windows signing helpers passed PowerShell syntax parsing. The native run used Xcode 26.6 and an iPhone 17 Pro simulator running iOS 26.5, and produced six real **1206 × 2622 RGB screenshots** with fictional data. Each screenshot was visually inspected and checked for the required dimensions and absence of transparency. The images cover Today, Deals, Agenda, Progress, a deal checklist, and sign-in.

[Verified CI run](https://github.com/LexRunsAds/mydealtracker-online/actions/runs/46789182187) · [Original screenshots and native result bundle](https://github.com/LexRunsAds/mydealtracker-online/actions/runs/46789182187/artifacts/15560962151). The immediate-logout/new-login regression and create/search UI workflow both passed. These results include the owner-team configuration and release scripts at the source commit above. They do not establish production authentication, shared-record synchronization on an iPhone, or real Apple signing. Require any subsequent source or project configuration change to pass CI before release.

## Requirements

- A macOS build environment supported by Xcode 26 or newer. Windows users can use the GitHub-hosted macOS release workflow described in `WINDOWS_RELEASE.md`.
- Xcode 26 or newer with an installed iOS simulator runtime.
- XcodeGen 2.44 or newer to generate the project from `project.yml`.
- iPhone running iOS 17 or newer for physical-device testing.
- A paid Apple Developer Program membership for TestFlight and App Store distribution; it is not needed for an unsigned simulator build.

The app has **no third-party runtime libraries**. XcodeGen is a development tool only. The target is iPhone (`TARGETED_DEVICE_FAMILY = 1`); iPad, Mac Catalyst, Mac-designed-for-iPhone, and visionOS compatibility are not offered by this project configuration.

Apple currently requires Xcode 26+ with the iOS 26 SDK+ for uploads. Building with that SDK does not require users to run iOS 26; this project supports iOS 17+. See [Apple's upload requirements](https://developer.apple.com/news/upcoming-requirements/).

## Generate and build

Run from the repository root on a Mac:

```bash
brew install xcodegen
cd ios
xcodegen generate --spec project.yml
xcodebuild build \
  -project ezDealTrack.xcodeproj \
  -scheme ezDealTrack \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO
open ezDealTrack.xcodeproj
```

`project.yml` is the project configuration source of truth. Regenerate after adding or renaming files. It includes Swift sources recursively and copies the asset catalog and privacy manifest once. `Info.plist` is processed as target metadata, not copied as a resource.

The app target and shared scheme are `ezDealTrack`. The unit-test target is `ezDealTrackTests`; the UI-test target is `ezDealTrackUITests`. Swift 5 language mode is intentional; the compiler and SDK still come from Xcode 26+.

## Run tests and inspect native screenshots

List destinations, select an installed iPhone simulator, and supply its UDID:

```bash
cd ios
xcodegen generate --spec project.yml
xcodebuild -showdestinations -project ezDealTrack.xcodeproj -scheme ezDealTrack
```

```bash
EZDEALTRACK_SIMULATOR_ID="paste-an-available-iPhone-UDID"
xcodebuild test \
  -project ezDealTrack.xcodeproj \
  -scheme ezDealTrack \
  -configuration Debug \
  -destination "platform=iOS Simulator,id=$EZDEALTRACK_SIMULATOR_ID" \
  -derivedDataPath build/DerivedData \
  -resultBundlePath build/TestResults.xcresult \
  -parallel-testing-enabled NO \
  CODE_SIGNING_ALLOWED=NO
open build/TestResults.xcresult
```

Use a fresh result-bundle path for a subsequent run, because `xcodebuild` does not overwrite an existing result bundle. UI tests use `--demo` and `--uitesting` launch arguments with fictional data. Screenshots attached by the tests are preserved in the result bundle. A demo screenshot is not evidence that production login, synchronization, or account deletion has been tested.

The repository workflow runs the same simulator test scheme on GitHub's `macos-26` image, selects an available medium-display Dynamic Island iPhone running iOS 26+ for Apple's required screenshot slot, and retains test results and exported screenshot attachments for 14 days. Verify the exported PNG dimensions before upload. Its separate Node 24 job runs:

```bash
node --test tests/backend/*.test.mjs
```

The backend tests need no npm dependencies. They use Node's built-in SQLite with synthetic records. See [GitHub's supported runner images](https://github.com/actions/runner-images) and [macOS 26 image inventory](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-Readme.md).

That job also runs `python3 -m unittest discover -s tests/ios-release -p 'test_*.py'` and parses the Windows signing helpers with PowerShell. The Python tests cover rejected signing profiles, source/verification mismatches, build-number validation, and cleanup ownership. PowerShell syntax parsing does not execute Windows certificate tools or prove Apple certificate issuance.

The separate `Windows signing helper verification` workflow exercises the real CSR and export helpers on a disposable GitHub-hosted Windows runner using a temporary synthetic certificate. It checks key association, protected export, wrong-team/key/password rejection, and preservation of an existing export, then removes its own temporary signing material. Run this integration test only in that hosted workflow, never on the owner's PC. A successful synthetic check still does not establish Apple issuance or a signed Mac upload.

## Accounts and data

The native client talks to the HTTPS API on `https://ezdealtrack.com`. All authorization remains on the server. D1 credentials must never be embedded in an app bundle.

The data layer keeps the session token and expiry in the iOS Keychain, restricted to this device. It uses an ephemeral `URLSession`, adds the existing session cookie explicitly, and avoids URLSession disk caching. Customer/deal data is held in memory. The app requires connectivity for account reads and writes; it does not claim offline editing or queued synchronization.

Login, registration, and session refresh reuse the website's existing authentication endpoints and session-cookie response. No new authentication endpoint or mobile authentication response is required. The new account-deletion endpoint and the deal edit-conflict guard, including versioned write responses, must be deployed and verified before release. Use the repository's normal Cloudflare release process and the website packaging instructions below; this iOS workflow does not perform that deployment.

`DELETE /api/auth/account` requires a signed-in session and the current password. Deletion affects the **shared website and app account**: its deals, tasks, settings, sessions, and identity-linked records are removed. Shared IP-based anti-abuse records can remain under the service's security-retention policy. Do not describe this operation as removing only local app data.

Password reset/account recovery is not currently implemented by the service. Keep that limitation clear during registration. Secure, verified password recovery is a priority before a broad public launch; it needs a separate backend/email flow and must not be approximated by disclosing or recovering existing passwords.

### Production connection check remains open

Anonymous GET probes from the development workspace to `/api/auth/me`, `/api/deals`, and `/privacy.html` returned **HTTP 403 with Cloudflare error code 1010**. This environment could not verify those live URLs. That result does not establish that the website is broken or that ordinary app clients are blocked. No production writes were attempted.

Anonymous requests to the PR preview's `/api/auth/me` and `/ios/README.md` also returned HTTP 403 from this workspace. The live preview and source-file exclusion remain unverified here. Resolve website packaging before merging, as described below, and verify that native source and test files are not served as public assets.

Before TestFlight/public release, test the real iPhone's native HTTP client against the deployed service: sign in, load existing records, save a synthetic deal, confirm the update on the website, refresh an update made on the website, and test the deployed account-deletion flow with a disposable account. Confirm the site's protections allow legitimate native app and App Review requests. Simulator demo tests and mocked API tests do not replace this check.

## Demo mode

Add `--demo` to the Xcode scheme's launch arguments to use fictional sample deals without signing into a real account. UI tests also pass `--uitesting`. Keep demo data separate from production credentials and records.

Demo mode supports UI development and screenshots. For App Review, create a dedicated live review account with fictional records and test the actual API flows. Do not rely on screenshots or demo mode to conceal an unavailable backend.

## Signing for an owned device and distribution

The owner supplied Apple Developer Team ID `BR7BCGPYDR`. Their App Store Connect screenshot confirms the app record **ezDealTrack: Car Sales**, bundle identifier `com.ezdealtrack.app`, numeric Apple app ID `6841740274`, and SKU `ezdealtrack-iphone-001`. The app record is in **Prepare for Submission**. These account details were supplied on December 1, 2026; no signed build or upload is established by them.

`project.yml` sets `DEVELOPMENT_TEAM` to `BR7BCGPYDR` and retains automatic signing for local Xcode use. In Xcode, authenticate with the owner-controlled Apple account and select the matching team under Signing & Capabilities. The hosted release workflow overrides signing to use the owner's reusable Apple Distribution identity and matching App Store profile. The simulator workflow continues to pass `CODE_SIGNING_ALLOWED=NO` and does not require signing credentials.

For release builds, use the Release configuration and increase `CURRENT_PROJECT_VERSION` for each upload. Review the final app icon, privacy manifest, permissions, deployment target, and app metadata. Upload a candidate for TestFlight, then complete live-backend and physical-device validation before App Review. The release checklist in `APP_STORE_RELEASE.md` records the remaining work.

There are no signing certificates, provisioning profiles, App Store API keys, passwords, or production session tokens in this repository configuration.

### Uploading from Windows through GitHub

See [Windows release setup](WINDOWS_RELEASE.md). The owner confirmed that only a Windows PC is available. The prepared workflow `.github/workflows/ios-release.yml` runs Xcode on GitHub's `macos-26` runner, with a manually supplied build number from 1 to 9999.

The workflow runs only from `main` in the owner repository, checks out the immutable run SHA, and requires successful backend/native verification for that exact main commit. Either a push or a manually started `iPhone app verification` run on main can satisfy this requirement; PR merge-ref runs cannot. The separate `app-store` environment supplies the signing identity, profile, and upload API key only to the steps that need them. Configure that environment to permit main before adding its secrets.

The Windows helpers use `certreq` and PowerShell's certificate tools to prepare a CSR and export a password-protected distribution identity on the owner's PC. They do not need a Mac, and no private key belongs in this repository or chat. The release script checks the profile's team, exact app identifier, expiration, distribution entitlements, and signing certificate, verifies the device archive, then uploads it for Apple's processing. Temporary runner signing material is removed without revoking Apple's server-side certificate or profile.

This workflow has not yet signed or uploaded an app: its real Apple credentials still need to be configured. It also must be merged onto the default branch before GitHub permits manual dispatch. Coordinate that merge with the Cloudflare website packaging changes below. An upload does not submit App Review or publish the app.

## Website packaging

The current Pages configuration still uses the repository root (`.`) as its output directory. The new `scripts/build-web.mjs` stages only the website's explicitly listed public HTML, CSS, image/icon assets, and `_headers` in `web-dist/`. It excludes native sources, tests, workflows, SQL schemas, archives, and documentation. It needs only Node, with no npm dependencies:

```bash
node scripts/build-web.mjs
```

**Before merging the web-side update, configure the Pages build command and output together:** set the build command to `node scripts/build-web.mjs` and the output directory to `web-dist`. At that coordinated change, set `pages_build_output_dir = "web-dist"` in `wrangler.toml`; do not change that setting alone without arranging the build command. Keep the Pages project root at the repository root and keep `functions/` there so Pages compiles the API routes separately. The script deliberately does not copy function source into public assets.

Do not commit generated `web-dist/` output. Add future public assets to `PUBLIC_FILES` in the script. Verify the preview serves the website assets and API while `/ios/`, `/tests/`, and `/.github/` do not serve source files before publishing. An invented `.cfignore` file is not a verified Pages exclusion mechanism. See [Cloudflare's build configuration](https://developers.cloudflare.com/pages/configuration/build-configuration/) and [Functions routing](https://developers.cloudflare.com/pages/functions/routing/).

## Privacy implementation notes

`PrivacyInfo.xcprivacy` includes account data, user content, first-party authentication analytics, and security records already processed by the shared service. It declares no advertising tracking. Account data is linked to the account, so “Data Not Collected” is not accurate.

The current data layer does not use `UserDefaults`, file timestamps, or other required-reason APIs. If settings or reminders later use `@AppStorage`/`UserDefaults`, add the app-only `NSPrivacyAccessedAPICategoryUserDefaults` reason `CA92.1` and verify the compiled archive's privacy report. Do not predeclare APIs merely because a future feature might need them.

The non-exempt-encryption flag is false because this app uses platform-provided HTTPS/Keychain functionality rather than implementing custom encryption. Recheck that determination if the app's encryption or dependencies change. Apple documents ordinary `URLSession` HTTPS as generally exempt from documentation-upload requirements: [encryption export guidance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations).
