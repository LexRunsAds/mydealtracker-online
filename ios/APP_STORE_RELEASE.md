# ezDealTrack App Store release packet

Prepared for the first native iPhone release. Apple account details, the Windows upload route, and screenshot requirements were updated December 1, 2026. This packet is a draft for a real, tested build; it is not evidence of App Store submission or approval.

## Release status

| Gate | Required result |
| --- | --- |
| Native build | Source commit `43e4d1ca98f3eb9bc577193968067bfd52fddc14` passed [CI](https://github.com/LexRunsAds/mydealtracker-online/actions/runs/46789182187): 30 native unit/API/store, 4 UI, 20 backend, and 37 release-validation tests, with zero failures. Six 1206 × 2622 RGB native screenshots were visually inspected. Any subsequent source change must pass before release. |
| Physical device | Test production/staging authentication, shared account synchronization, checklist edits, tasks, reminders, accessibility, and deletion on owned iPhones. |
| Live connectivity | Workspace anonymous GET probes returned HTTP 403 / Cloudflare code 1010. Verify production login and shared-record synchronization with a real iPhone's native HTTP client, and confirm site protections permit legitimate app and reviewer requests. |
| Shared backend | Existing website authentication is reused. Deploy and verify the new account-deletion endpoint and deal edit-conflict guard with versioned write responses; check account isolation and website compatibility. |
| Website packaging | The current configuration uses the repository root as the Pages output. Before merging, coordinate the Pages build command and `web-dist` output as documented in `README.md`, then verify only public website assets and compiled API routes are served. |
| Developer identity | The owner supplied Team ID `BR7BCGPYDR`; their App Store Connect screenshots confirm app ID `6841740274` and bundle ID `com.ezdealtrack.app`. Confirm the active account's signing access, account holder, and seller identity before distribution. |
| Signing | The project selects owner team `BR7BCGPYDR`. The owner uses Windows; `WINDOWS_RELEASE.md` and the manual GitHub macOS release workflow prepare a route using a reusable Apple Distribution identity, App Store profile, and upload API key. Real signing credentials and the first signed upload remain unverified. |
| Upload API access | Approved API access and an upload key have not been verified. The Account Holder should check **Users and Access → Integrations → App Store Connect API** and request access if required. |
| Support | `support.html` is drafted. Verify `support@ezdealtrack.com` is monitored, review the page for accuracy, deploy it, and confirm the public URL works. Email delivery/ownership is not verified by source inspection. |
| Privacy | Native-app privacy/deletion details are drafted in `privacy.html`. Owner must review accuracy, deploy the update, and audit Cloudflare logging/retention and final App Privacy answers. |
| Account recovery | Clearly disclose the existing lack of password recovery in onboarding. Implement secure recovery before broad launch as a product-quality gate. |
| TestFlight | Install the uploaded build, exercise it with synthetic records, and resolve defects. |
| Review packet | Complete required metadata, real screenshots, privacy answers, age rating, export determination, review contact, and live demo credentials. |
| Apple review | Submit the tested build, resolve review feedback, and release after acceptance. |

Do not mark any gate complete solely because its source or workflow exists. A simulator build is not a signed archive; passing backend tests is not proof that a deployment is live.

The live checks were anonymous GET requests to `/api/auth/me`, `/api/deals`, and `/privacy.html` from the development workspace. All returned HTTP 403 with Cloudflare error code 1010. This records an environment-specific verification limitation, not a confirmed website outage or a diagnosis of the site protection configuration. No production writes were attempted. The release must still exercise real login and two-way website/app updates with synthetic records, plus deletion on a disposable account, through the deployed backend.

## Owner and account information

Apple's Developer Program currently costs **$99 USD per year**. An individual seller uses the person's legal name; an organization requires a qualifying legal entity and D-U-N-S verification. The owner must complete identity verification, agreements, and membership payment in their own Apple account. The app can be free without a Paid Apps Agreement. [Enrollment requirements](https://developer.apple.com/help/account/membership/program-enrollment/) · [Free and paid agreements](https://developer.apple.com/help/app-store-connect/manage-agreements/sign-and-update-agreements)

The owner created the App Store Connect record and supplied the identifiers below on December 1, 2026. Their screenshots show **iOS 1.0 — Prepare for Submission**. The subtitle and categories are visible in the form, but saving those edits has not been independently confirmed. Complete the remaining owner inputs before submission:

| Field | Confirmed value, prepared value, or required owner input |
| --- | --- |
| App name | ezDealTrack: Car Sales — confirmed in the created app record |
| Display name on iPhone | ezDealTrack |
| Bundle ID | `com.ezdealtrack.app` — confirmed in the app record and matches the project |
| Apple app ID | `6841740274` — confirmed in App Store Connect |
| Apple Developer Team ID | `BR7BCGPYDR` — supplied by the owner and configured in `project.yml` |
| SKU | `ezdealtrack-iphone-001` — confirmed in the app record |
| Primary language | English (U.S.) |
| Primary category | Business |
| Secondary category | Productivity, if appropriate for the final listing |
| Price | Free |
| Territories | Owner-selected; do not silently opt into every region |
| Seller/legal entity | Owner must confirm |
| Copyright | Owner's actual rights-holder name and year |
| App Review contact | Owner-provided name, reachable phone number, and email |
| Privacy URL | `https://ezdealtrack.com/privacy.html` — native-app update drafted; owner review and deployment verification required |
| Marketing URL | `https://ezdealtrack.com` |
| Support URL | `https://ezdealtrack.com/support.html` — page drafted; deploy and verify it before submission |

The app record establishes the selected name and bundle ID for this app. It does not establish signing access, a processed upload, or App Review approval. The Team ID and numeric Apple app ID are identifiers, not signing credentials. Do not put account credentials, signing keys, or review-account passwords into this document or commit them to source control.

The owner confirmed that only a Windows PC is available. Follow [Windows release setup](WINDOWS_RELEASE.md) to prepare signing assets on that PC and use GitHub's hosted Mac for the build/upload. The workflow is manual, restricted to main, requires successful verification of its exact source commit, and does not submit App Review or release publicly. API access, encrypted environment secrets, and the first signed execution still need to be completed.

## App Store listing draft

Only publish statements that match the final tested build. The draft deliberately describes post-sale work and goals, not commission calculation.

### Name

ezDealTrack: Car Sales

### Subtitle

Sold deals. Smooth deliveries.

### Promotional text

Keep every sold deal moving. Organize delivery checklists, daily priorities, and monthly goals in one place, with your ezDealTrack website account.

### Description

The sale is made. Keep the next steps organized.

ezDealTrack helps automotive salespeople stay on top of the work between a sold deal and a completed delivery. See what needs attention, update a checklist, and keep your day moving from your iPhone.

YOUR DEALS, IN ONE PLACE
Use your existing ezDealTrack account to access the same deals you manage on ezDealTrack.com. Add a sale, find a stock number, review notes, and update the next step while you are on the lot.

DELIVERY CHECKLISTS
Keep insurance, gas, registration, inspection, detail, delivery, and paid status organized for each deal. See the remaining work at a glance.

TODAY'S PRIORITIES
Focus on open deals, approaching deliveries, and the tasks you set for your day. Keep important follow-through close at hand.

MONTHLY PROGRESS
Review sold deals, deliveries, and monthly progress. Goals count deals marked paid within the selected sale-date month, following the same rules as the website.

BUILT FOR THE WORKDAY
Native iPhone navigation and quick updates make it easy to move between your deals, agenda, and progress.

Free to use. An ezDealTrack account and an internet connection are required to access and save account data. This app is a personal workflow tool for automotive salespeople; it does not calculate commissions or replace your dealership's official records.

### Keywords

car,sales,dealership,automotive,delivery,checklist,deal,tracker,followup,productivity

### Version and release notes

Version: `1.0.0`, initial build: `1`.

Initial iPhone release with shared ezDealTrack accounts, sold-deal checklists, daily tasks, delivery planning, and monthly progress.

## Screenshots and visual review

Capture the real native app with fictional records. Suggested sequence: Today, Deals, a deal's checklist, Agenda, and Progress. Verify customer names in every image are invented. Use clear captions that describe the screen; avoid unsupported claims about saving a fixed amount of time or increasing sales.

Apple's current specification requires an iPhone with Dynamic Island (medium display) screenshot. Accepted portrait sizes include **1179 × 2556** and **1206 × 2622** pixels; verify the live specification again at upload. The app is configured as iPhone-only, so this version does not need iPad screenshots. Screenshots must not contain an alpha channel. Up to 10 images per device size are supported. [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

The verified [CI run 46789182187](https://github.com/LexRunsAds/mydealtracker-online/actions/runs/46789182187) captured six **1206 × 2622 RGB screenshots** on an iPhone 17 Pro simulator running iOS 26.5. Each original PNG was inspected and verified to have no alpha channel or transparency. They contain fictional records and show Today, Deals, Agenda, Progress, a deal checklist, and sign-in. This medium-display set meets the current iPhone dimensions; upload the PNGs into the corresponding App Store Connect screenshot slot and verify they match the eventual submitted build. The earlier 1320 × 2868 large-display set remains a preview from an older verified commit.

The CI artifact contains UI-test screenshots and the `.xcresult` bundle when the native job runs. These are inspection artifacts; review dimensions, appearance, fictional data, and privacy before preparing App Store images. Do not substitute web mockups for actual app screenshots.

## Privacy mapping for final review

The bundled manifest is a baseline derived from this repository's authentication, analytics, deal, and task behavior. Audit the deployed configuration and final binary before certifying App Privacy answers. Account records and service providers count even when there is no advertising SDK.

| Information | Existing source/behavior | Proposed App Privacy type | Purpose/linkage |
| --- | --- | --- | --- |
| Account name and explicitly entered customer names | Registration and deal records | Name | App Functionality; linked to account |
| Account email | Login, registration, account records | Email Address | App Functionality; linked |
| Account identifiers | Users, sessions, authenticated API, event records | User ID | App Functionality and Analytics; linked |
| Deal notes, stock numbers, dates, task text, checklist state, goals | Deals, daily tasks, user settings | Other User Content | App Functionality; linked |
| Login/account-creation and other existing product events | `analytics_events` and authentication handlers | Product Interaction | Analytics and App Functionality; linked |
| Security IP address, authentication/security metadata | `security_events`, `account_lockouts`, provider security logs | Other Data Types is the current conservative manifest mapping; verify the exact App Store label category against actual IP use | Fraud prevention/security under App Functionality; conservatively linked |
| Browser visitor IDs and page paths | Existing website `page_views` | Audit whether in-app legal/support pages or service navigation produce these events; add Device ID/other applicable type only if the shipped app actually collects it | Existing first-party analytics; assess linkage accurately |
| Optional support messages | Existing support contact | Customer Support when collected and disclosure is applicable | App Functionality; review optional-disclosure rules and actual process |

The native data layer keeps customer data in memory and its session token in the device Keychain. It has no advertising identifier, cross-app tracking, third-party analytics SDK, or device contact import. Local notification content should remain generic and not expose customer names on the lock screen. Verify these statements still match the archive and deployed backend at release.

The app does not claim **Data Not Collected**. It declares tracking false; linking data to an ezDealTrack account is not, by itself, cross-app advertising tracking. A generic free-text field is represented by Other User Content; Apple does not require listing every conceivable sensitive detail someone might enter. Explicit fields must disclose the specific requested data type. [App Privacy guidance](https://developer.apple.com/app-store/app-privacy-details/)

`PrivacyInfo.xcprivacy` must be in the app resources. Required-reason declarations must match actual APIs used. The current data layer uses no `UserDefaults` or file metadata APIs. If the UI adds `@AppStorage` or app-only `UserDefaults`, declare `NSPrivacyAccessedAPICategoryUserDefaults` with approved reason `CA92.1`. Third-party SDKs would need their own applicable manifests. [Manifest documentation](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files) · [Required-reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api)

## Account deletion and recovery

The settings deletion action must call the live authenticated `DELETE /api/auth/account` endpoint after the user confirms intent and provides the current password. Explain before confirmation that it deletes the shared website/app account and associated deals, tasks, sessions, and settings. On success, clear the device session and return to signed-out state.

The backend removes identity-linked telemetry. Shared IP-based anti-abuse records can remain under the security policy, so do not promise immediate removal of every infrastructure log or shared security record. Existing security-event cleanup is request-triggered, not a guaranteed scheduled deletion service; verify actual retention and backups before publishing specific deletion timelines.

Apple requires account-creation apps to allow account-deletion initiation in the app. Deactivation or merely signing out is insufficient. [Apple's account deletion guidance](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/)

Password recovery is currently unavailable. State that during registration and in support instructions. Do not invent a working reset link. Secure recovery, monitored support, and documented retention are launch-quality work that should be completed before actively promoting a broad rollout.

## App Review notes draft

**Replace the review-contact and credential fields directly in App Store Connect before submitting. They must never be committed.**

ezDealTrack is a native iPhone workflow app for automotive salespeople. It uses the same account and deal records as ezDealTrack.com. The app is free and contains no in-app purchases or subscriptions.

Please use the dedicated review account supplied in the Sign-in Information fields. It contains fictional customers and sample deals. The backend will be available throughout review. The review account must be prepared so reviewers can add and edit deals, check delivery steps, manage daily tasks, and change the monthly goal.

The app's Today, Deals, Agenda, and Progress sections expose its main functionality. Monthly goal progress counts the Paid checkbox within the selected sale-date month, matching the current website. Delivery status is tracked separately. “Paid” is a workflow flag, not a commission amount or payment transaction.

Account deletion is available in settings and requires the current password. It permanently removes the shared website/app account and its associated records. Please use a separate disposable account for testing deletion; supply that account's credentials privately in App Store Connect, or let the reviewer register a new test account.

The service currently has no password-reset flow, which is disclosed during registration. The provided review credentials must remain valid for the review period.

The `--demo` launch mode used for automated screenshots contains fictional in-memory sample data. It is separate from the live review account and does not prove server connectivity. The submitted app must expose all advertised features through the live review account.

## TestFlight and submission

1. Confirm all release gates above and choose the actual owner team, registered bundle ID, territories, and seller details.
2. Use the existing App Store Connect record, Apple app ID `6841740274`, with bundle ID `com.ezdealtrack.app`; do not create a duplicate record. Complete and save its remaining metadata.
3. Archive the Release build in Xcode 26+ using the owner signing identity, either locally or through the prepared Windows/GitHub workflow; validate and upload it. Increment the build number for each new upload. The hosted workflow must exist on main, and that exact commit must have passed its backend/native checks. Align the App Store version with the build's `1.0.0` marketing version.
4. Complete App Privacy, the age-rating questionnaire, export-compliance determination, support/policy URLs, screenshots, and review details. Never guess an age rating instead of completing the questionnaire.
5. Use TestFlight on real iPhones with synthetic data. Verify login persistence, relaunch, logout, account isolation, website/app consistency, failed network requests, delivery dates/timezones, accessibility, and deletion. Initial external TestFlight testing generally requires review; builds expire after 90 days.
6. Select the tested build in the app version, choose **Add for Review**, and then **Submit for Review**. Adding to a draft review submission alone does not send it to Apple.
7. Resolve any review issues and release once accepted. App Store approval and review timing cannot be guaranteed.

`ITSAppUsesNonExemptEncryption` is false for the current use of platform HTTPS/Keychain functionality. Apple describes ordinary `URLSession` HTTPS as generally exempt from export-document upload requirements; confirm the final app's encryption and distribution answers, especially if dependencies change. [Encryption guidance](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)

Apple's minimum-functionality rule expects a useful app experience beyond a repackaged website. This native client is designed around deal edits, checklists, daily planning, and progress; review still assesses the completed experience. Email/password using only ezDealTrack's own account system does not automatically require Sign in with Apple. [App Review Guidelines, sections 4.2 and 4.8](https://developer.apple.com/app-store/review/guidelines/)

Further official references: [App Store Connect workflow](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-workflow/) · [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) · [Submit an app](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app) · [Age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)
