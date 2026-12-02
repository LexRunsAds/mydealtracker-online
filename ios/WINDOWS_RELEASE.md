# Release ezDealTrack from a Windows PC

This guide prepares the Apple signing files on your Windows PC and uses a GitHub-hosted Mac to build and upload the iPhone app. You do not need to own a Mac for this route. You will need your Apple Developer account, repository administrator access, and an iPhone for the subsequent TestFlight checks.

The release workflow is **Upload iPhone app to App Store Connect**, defined in `.github/workflows/ios-release.yml`. It runs only when started manually from `main`. It uploads a signed build to App Store Connect; it does **not** submit the app for App Review, publish it, or deploy the website.

**Current status:** signing credentials have not been configured or tested by this guide. No successful signed archive, Apple-processed upload, TestFlight installation, or public release is established. The 91 passing native/backend/release-validation tests in [README.md](README.md) do not establish those results. The first real Windows certificate setup and signed upload remain to be verified. Approved API access and an upload key have not yet been verified.

## The account and app to use

Use these existing identifiers throughout; do not create a second app record:

| Item | Value |
| --- | --- |
| GitHub repository | [LexRunsAds/mydealtracker-online](https://github.com/LexRunsAds/mydealtracker-online) |
| App Store Connect name | ezDealTrack: Car Sales |
| Bundle ID | `com.ezdealtrack.app` |
| Apple Developer Team ID | `BR7BCGPYDR` |
| Numeric Apple app ID | `6841740274` |
| SKU | `ezdealtrack-iphone-001` |
| GitHub environment | `app-store` |

The Team ID, numeric app ID, API Issuer ID, and API Key ID are different values. The last two are obtained when you create the API key below.

## 1. Request App Store Connect API access

You can do this first while the release code is being reviewed.

1. Sign in to [App Store Connect](https://appstoreconnect.apple.com/) as the **Account Holder**.
2. Open **Users and Access → Integrations → App Store Connect API**.
3. If **Request Access** appears, click it, read and accept the terms, and click **Submit**.
4. Return to this page after approval. If **Team Keys → Generate API Key** is already available, proceed to the next section.

Apple reviews access requests individually and does not promise an approval time. The word “Team” does not mean you must enroll as a company; the current access instructions apply to the Account Holder. [Apple: API access](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/)

If the page already says approval is pending, do not submit another request. The certificate and profile preparation in sections 3–5 can proceed while the API request is pending; return to section 2 after approval.

## 2. Create the upload API key

1. On the same page, select **Team Keys → Generate API Key**. If a key already exists, use **+** to add a dedicated key.
2. Name it **ezDealTrack GitHub Upload**.
3. Set **Access** to **Developer**, then click **Generate**.
4. Download its `.p8` file and keep it in a private folder outside the repository. Apple allows this download once.
5. Record the **Key ID** in that key's row and the **Issuer ID** near the top of the API page. Keep them with your private release records.

The Account Holder or an Admin creates the team key. **Developer is sufficient for uploading an already signed build.** This workflow supplies signing assets separately and does not use the API key to create certificates or profiles. Team keys apply across the account's apps, even when assigned the Developer role. [Apple: key creation](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api) · [Upload permissions](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds) · [Key and Issuer IDs](https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests)

Use the **Team Keys** page for this guide. **Edit Profile → Individual API Key** creates a different key type. Also, **Apple Developer → Certificates, Identifiers & Profiles → Keys** creates keys for app services such as push notifications or WeatherKit; it is not the upload-key page. [Apple: service keys](https://developer.apple.com/help/account/keys/create-a-private-key/)

**Keep the `.p8` content, the `.p12` signing identity, and all passwords out of chat, screenshots, issues, and the repository.** Enter them only in the intended GitHub environment secret fields. A filename or Key ID can be used to identify a file without sharing its private contents.

## 3. Create the certificate request on Windows

Use **Windows PowerShell 5.1 or later** on the same Windows user account for both helper scripts. They use Windows' built-in certificate tools; administrator access and OpenSSL are not required. The private signing key is created in your Windows user certificate/key storage.

Obtain the reviewed repository version containing these files. While [PR #5](https://github.com/LexRunsAds/mydealtracker-online/pull/5) is open, choose the **feature/ezdealtrack-ios-app** branch and use **Code → Download ZIP**; after merge, use `main`. Extract the ZIP, open **Windows PowerShell**, and change to the extracted repository folder. Replace the example path with your actual folder; the ZIP folder name depends on the selected branch:

```powershell
Set-Location -LiteralPath 'C:\Users\YOUR-NAME\Downloads\mydealtracker-online-main'
```

Review these two local files before running them:

- `ios\scripts\New-AppleSigningRequest.ps1`
- `ios\scripts\Export-AppleSigningIdentity.ps1`

If Windows marks the reviewed files as downloaded, unblock **only those two files**. If your personal PC's execution policy prevents scripts from running, the following enables reviewed local scripts for this PowerShell session only. A managed work computer's policy must be handled by its administrator.

```powershell
Unblock-File -LiteralPath '.\ios\scripts\New-AppleSigningRequest.ps1'
Unblock-File -LiteralPath '.\ios\scripts\Export-AppleSigningIdentity.ps1'
Set-ExecutionPolicy -Scope Process -ExecutionPolicy RemoteSigned
```

Microsoft documents [reviewing and unblocking downloaded scripts](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.utility/unblock-file?view=powershell-5.1) and [session-specific execution policy](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies?view=powershell-5.1).

Create the request:

```powershell
.\ios\scripts\New-AppleSigningRequest.ps1
```

Enter your name and email when prompted. The script prints a new request folder inside your Windows **Documents\ezDealTrackSigning** folder. Keep that exact path: the second script needs it. The folder contains `AppleDistribution.certSigningRequest` and public request metadata. The script does not write an unencrypted private-key file.

Run the request script once for this signing identity. Keep using the same PC and Windows account until you have exported the signed certificate. Repeating it creates another request and another key; a certificate issued for one request cannot be paired with a different key.

The helper uses Microsoft's [`certreq -new`](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certreq_1) to produce the request. Apple's general [CSR instructions](https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request/) use Keychain Access on a Mac; these Windows helpers are this project's adaptation, and their first real Apple-issued certificate still needs to be verified.

## 4. Create the Apple Distribution certificate and export it

In your browser:

1. Open [Apple Developer → Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/certificates/list). Confirm you are using team **BR7BCGPYDR**.
2. Open **Certificates**, click **+**, and choose **Apple Distribution**.
3. Continue to the certificate request upload and choose the `AppleDistribution.certSigningRequest` file created in the previous section.
4. Continue to issue the certificate, then download the `.cer` file. Keep its location; your browser might name it `distribution.cer`.

Apple Distribution is the certificate type for App Store delivery. Creating it requires the Account Holder or Admin; for individual enrollment, you are the Account Holder. [Apple: certificate types and permissions](https://developer.apple.com/help/account/certificates/certificates-overview/)

Return to the **same Windows account** and repository folder. Replace both example paths below with your actual downloaded certificate and the request folder printed by the first script:

```powershell
.\ios\scripts\Export-AppleSigningIdentity.ps1 `
    -CertificatePath 'C:\Users\YOUR-NAME\Downloads\distribution.cer' `
    -RequestDirectory 'C:\Users\YOUR-NAME\Documents\ezDealTrackSigning\YOUR-REQUEST-FOLDER'
```

Choose a unique export password of **at least 12 characters** and enter it again when the script asks you to confirm. Both prompts hide the password; do not put it in the command. Save it in your password manager—you will enter that same password as `APPLE_DISTRIBUTION_P12_PASSWORD` in GitHub.

The script checks that the certificate is valid for this team, is an Apple Distribution certificate with code-signing usage, and matches the saved request. It accepts the certificate into your Windows user store, verifies that the matching private key can sign a challenge, and exports **AppleDistribution.p12** into the request folder. It refuses to overwrite an existing export. These local checks do not establish Apple's certificate-chain trust or upload acceptance; the Mac workflow must still validate the signing identity. If validation fails, resolve the reported mismatch rather than selecting another unrelated certificate.

The `.p12` includes the certificate **and its private key**, protected by the export password. The downloaded `.cer` alone is insufficient for signing. Keep a protected backup of the `.p12`, its password, and the `.p8` key outside the repository. Check where Windows has placed your Documents folder, including any configured cloud backup. [Microsoft: accepting the certificate](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certreq_1) · [Export-PfxCertificate](https://learn.microsoft.com/en-us/powershell/module/pki/export-pfxcertificate?view=windowsserver2025-ps)

Reuse this valid certificate and export for subsequent uploads. Do not create or revoke a distribution certificate for each build.

## 5. Create the App Store Connect provisioning profile

In [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/profiles/list):

1. Select **Profiles → +**.
2. Under **Distribution**, choose **App Store Connect**, then continue.
3. Select the explicit App ID whose bundle identifier is **com.ezdealtrack.app**.
4. Select the **same Apple Distribution certificate** you just exported. Check its identity and expiration date if there are several.
5. Name the profile **ezDealTrack App Store**, generate it, and download the `.mobileprovision` file.

Use this App Store Connect profile for both the TestFlight upload and the eventual App Store build. It should not ask you to select individual iPhone device IDs; that is a different distribution profile type. The profile must match the app, team, and certificate. [Apple: creating an App Store Connect profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/)

## 6. Create the protected GitHub environment

In [the repository](https://github.com/LexRunsAds/mydealtracker-online):

1. Open **Settings → Environments → New environment**.
2. Name it **app-store** and click **Configure environment**. If it exists, open it.
3. Under **Deployment branches and tags**, choose **Selected branches and tags**.
4. Add a rule with **Ref type: Branch** and the exact name **main**. Add no tag or other branch rule for this release route.
5. Use **Environment secrets → Add secret** to enter the six secrets in the next section.

This environment restriction is required setup, in addition to the workflow's own `main` checks. Do not substitute “Protected branches only”: its behavior depends on the repository's branch protection settings. Environment secrets are released only to jobs using that environment after its rules pass. [GitHub: environment configuration](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) · [Branch restrictions](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)

If the environment controls are unavailable for your repository or plan, have the repository owner resolve that before adding signing secrets. Do not move them into ordinary repository secrets to work around the release restriction.

## 7. Add the six secrets without printing their contents

Use **environment secrets**, not environment variables. Keep these exact names:

| Secret name | Value |
| --- | --- |
| `APPLE_DISTRIBUTION_P12_BASE64` | Base64 encoding of `AppleDistribution.p12` |
| `APPLE_DISTRIBUTION_P12_PASSWORD` | The export password you chose in section 4 |
| `APPLE_PROVISIONING_PROFILE_BASE64` | Base64 encoding of the matching `.mobileprovision` file |
| `APP_STORE_CONNECT_KEY_ID` | Key ID of the Developer-role team API key |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID from the App Store Connect API page |
| `APP_STORE_CONNECT_PRIVATE_KEY` | Raw complete `.p8` text, including its BEGIN and END lines and line breaks |

GitHub documents using encrypted secrets for the `.p12`, its password, and the provisioning profile. The names above are this repository's names. The workflow creates its temporary Mac keychain password itself, so no seventh keychain-password secret is needed. [GitHub: Apple signing assets on macOS runners](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)

Before copying private values, open **Windows Settings → System → Clipboard** and turn off clipboard history and automatic cross-device clipboard syncing for this transfer. Do not pin secret values. Copy one value, paste it straight into its GitHub secret field, and save it before copying the next. [Microsoft: clipboard history and syncing](https://support.microsoft.com/en-us/windows/apps/using-the-clipboard)

In PowerShell, use your real paths in these commands. Each sends the value to the clipboard without displaying it or writing an extra Base64 file.

**Signing identity → `APPLE_DISTRIBUTION_P12_BASE64`:**

```powershell
$ezSigningIdentityPath = 'C:\Users\YOUR-NAME\Documents\ezDealTrackSigning\YOUR-REQUEST-FOLDER\AppleDistribution.p12'
[Convert]::ToBase64String([IO.File]::ReadAllBytes($ezSigningIdentityPath)) | Set-Clipboard
```

Paste into the matching GitHub secret and save. Enter its password separately from your password manager as `APPLE_DISTRIBUTION_P12_PASSWORD`.

**Provisioning profile → `APPLE_PROVISIONING_PROFILE_BASE64`:**

```powershell
$ezProvisioningProfilePath = 'C:\Users\YOUR-NAME\Downloads\ezDealTrack_App_Store.mobileprovision'
[Convert]::ToBase64String([IO.File]::ReadAllBytes($ezProvisioningProfilePath)) | Set-Clipboard
```

Paste and save, then add the Key ID and Issuer ID under their matching names.

**API private key → `APP_STORE_CONNECT_PRIVATE_KEY`:**

```powershell
$ezUploadKeyPath = 'C:\Users\YOUR-NAME\Downloads\AuthKey_YOUR-KEY-ID.p8'
Get-Content -LiteralPath $ezUploadKeyPath -Raw | Set-Clipboard
```

Paste and save the full text. This secret takes **raw `.p8` text**, not Base64. Do not add quotation marks or replace its real line breaks with `\n` text.

When done, replace the current clipboard contents:

```powershell
Set-Clipboard -Value 'Clipboard cleared after ezDealTrack setup'
```

If clipboard history was enabled during the transfer, remove those private entries from **Win+V** and any synced clipboard history; replacing the current clipboard alone does not erase history. The secrets list should show six names after saving, but will not show their saved values. Do not paste private contents into the terminal to check them. Microsoft documents [Base64 conversion](https://learn.microsoft.com/en-us/dotnet/api/system.convert.tobase64string) and [Set-Clipboard](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/set-clipboard?view=powershell-5.1).

## 8. Finish the coordinated merge and verify main

Before starting an upload, the release changes must be reviewed and merged into `main`. The workflow must exist on the default branch for GitHub's manual-run control to appear. [GitHub: manual workflow runs](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow)

Coordinate the merge with the website deployment described in [README.md](README.md#website-packaging): set the Cloudflare Pages build command to `node scripts/build-web.mjs`, set its output to `web-dist`, and update the matching repository setting together. Confirm the website assets and API routes work and native source files are not publicly served. The backend changes include account deletion and deal edit-conflict protection; existing login endpoints are reused.

Then confirm the **iPhone app verification** CI workflow in `.github/workflows/ios.yml` has passed on the **exact current `main` commit**, with **Backend contract and isolation tests** and **Native simulator build and tests** both successful. A green run on the feature branch or an older commit is insufficient. The release workflow checks this prerequisite and checks out the selected immutable commit. If `main` changes, wait for that new commit's CI before uploading it.

Some documentation-only changes do not start verification automatically. If the current `main` commit has no successful run, open **Actions → iPhone app verification → Run workflow**, select **main**, and run it. Wait for both required jobs to pass before starting the upload. The release gate accepts a successful push-triggered or manually triggered verification run only when the workflow, repository, `main` branch, exact commit, and required jobs match.

The signed upload is the next validation step. Real iPhone production login, two-way website/app record synchronization, and account deletion with synthetic data still need to be tested after installation. See the production connectivity limitation and remaining public-release gates in [APP_STORE_RELEASE.md](APP_STORE_RELEASE.md).

## 9. Run the upload manually

1. In the repository, open **Actions → Upload iPhone app to App Store Connect**.
2. Click **Run workflow**.
3. Select **Branch: main**.
4. Enter `build_number`. This workflow accepts a whole number from **1 through 9999**. Use **1** for the first upload only if it has not already been accepted by Apple; use a higher unused number for each subsequent upload, such as **2**, **3**, and **4**. This numeric range is a limit of this workflow.
5. Click **Run workflow** and open the resulting run to follow its progress.

There is no dry-run input. Starting this workflow authorizes building, signing, and uploading that `main` commit with the supplied build number. It uses the existing distribution certificate and profile and the Developer-role API key for upload. It does not request new signing assets from Apple.

If a run fails, check its failing step before retrying. If Apple received the build but a later step failed or timed out, confirm the build in App Store Connect and use a new number for the next upload. Do not assume a red GitHub run means the build number is unused.

After upload, Apple processes the build before it appears for testing. Check **App Store Connect → ezDealTrack: Car Sales → TestFlight** and the processing email. A successful GitHub upload is not App Review approval. [Apple: build processing](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds)

## 10. Test the uploaded build and prepare App Review

Install the processed build through TestFlight on an iPhone using an authorized internal tester account. Exercise the real service with fictional records: sign in, load existing deals, change a checklist, create a task, refresh edits made on the website, verify reminders, sign out, and delete a disposable account. Confirm public support and privacy pages load and that legitimate app requests pass the site's protection rules.

Complete the listing, screenshots, privacy answers, age rating, owner contact details, and a working App Review account in [APP_STORE_RELEASE.md](APP_STORE_RELEASE.md). Submit the chosen tested build for App Review separately when those gates are complete. External TestFlight distribution may also require Apple's beta review. [Apple: TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) · [Submitting an app](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app)

Record the actual result instead of treating this guide as evidence of success:

| Verification | Current evidence |
| --- | --- |
| Windows CSR accepted and matching `.p12` exported | Not yet verified with the owner's Apple-issued certificate |
| Signed GitHub release run | Not yet run; add its URL and exact source commit after success |
| Apple build processed | Not yet verified; record version and build number |
| TestFlight installed on a physical iPhone | Not yet verified |
| Production login, shared records, and deletion | Not yet verified |
| App Review / public release | Not submitted by this workflow |

## Common setup problems

| What you see | What to check |
| --- | --- |
| API access still pending | Return to the API page as Account Holder; Apple approves requests individually. |
| Certificate has no matching private key | Use the original Windows account and request folder. A `.cer` downloaded elsewhere does not contain its private key. |
| Team, certificate type, or request mismatch | Check that you uploaded the intended CSR and downloaded the resulting Apple Distribution certificate for `BR7BCGPYDR`. |
| Profile does not match | Regenerate an App Store Connect profile for `com.ezdealtrack.app` using the certificate exported to the `.p12`; update only the profile secret if the identity is unchanged. |
| Missing secret | Check the exact six names under the repository's `app-store` **environment**, including the raw `.p8` content versus Base64 fields. |
| Environment or branch rejected | Keep the release on `main`; check the environment's explicit `main` branch rule. |
| Exact-commit CI gate fails | Run **iPhone app verification** manually on `main` if needed, then wait for both required jobs to pass on the same commit. A successful matching push run also qualifies. |
| Apple rejects an existing build number | Choose a larger unused integer within this workflow's range. |
| Certificate or profile expired | Renew the relevant asset in the owner account and replace its matching environment secret; keep the profile tied to the signing certificate. |

## Why this route supplies a certificate

Apple supports API-authenticated cloud signing through `xcodebuild`, but an API-key-only archive and upload has not been validated for this project on a fresh GitHub Mac. This guide therefore supplies an explicit, reusable Apple Distribution identity and matching App Store Connect profile. That makes the signing assets known and lets the upload key use the Developer role. It is a project implementation choice, not an Apple requirement that Windows users use this particular method. [Apple: cloud signing and external CI](https://developer.apple.com/videos/play/wwdc2021/10204/) · [Manual distribution signing](https://help.apple.com/xcode/mac/current/en.lproj/devcac6ab5b3.html)

The first real signed run remains the validation of this route. The workflow and helper scripts existing in source control do not establish that Apple has accepted an archive.
