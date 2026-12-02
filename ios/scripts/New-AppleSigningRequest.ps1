#Requires -Version 5.1
<#
.SYNOPSIS
Creates an Apple Distribution certificate request using Windows built-in tools.
.DESCRIPTION
Run in a normal Windows PowerShell session on the account that will later export
the signing identity. certreq creates an exportable RSA 2048-bit private key in
the current user's certificate/key stores. No private key is written to this
script's output folder. Upload only the .certSigningRequest file to Apple.

Public request files are written to a new folder below Documents\ezDealTrackSigning.
Existing files are never replaced. No certificate or key is deleted by this script.
.PARAMETER CommonName
Your name for the certificate request. Prompts when omitted.
.PARAMETER EmailAddress
Your Apple developer contact email address. Prompts when omitted.
.EXAMPLE
.\ios\scripts\New-AppleSigningRequest.ps1
.LINK
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certreq_1
.LINK
https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.security/about/about_certificate_provider
#>
[CmdletBinding()]
param(
    [string] $CommonName,
    [string] $EmailAddress
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-OutsideGitRepository {
    param([Parameter(Mandatory = $true)][string] $DirectoryPath)
    $directory = [System.IO.DirectoryInfo]::new([System.IO.Path]::GetFullPath($DirectoryPath))
    while ($null -ne $directory) {
        if (Test-Path -LiteralPath (Join-Path $directory.FullName '.git')) {
            throw 'The signing output folder must be outside a Git repository.'
        }
        $directory = $directory.Parent
    }
}

function Write-NewTextFile {
    param(
        [Parameter(Mandatory = $true)][string] $Path,
        [Parameter(Mandatory = $true)][string] $Text,
        [Parameter(Mandatory = $true)][System.Text.Encoding] $Encoding
    )
    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::CreateNew,
        [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $writer = [System.IO.StreamWriter]::new($stream, $Encoding)
        try { $writer.Write($Text) } finally { $writer.Dispose() }
    } finally { $stream.Dispose() }
}

if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    throw 'Run this script in Windows PowerShell 5.1 or later on Windows.'
}
$certreq = Join-Path ([System.Environment]::GetFolderPath(
    [System.Environment+SpecialFolder]::System)) 'certreq.exe'
if (-not (Test-Path -LiteralPath $certreq -PathType Leaf)) {
    throw 'Windows certreq.exe was not found in the Windows system directory.'
}
Get-Command Export-PfxCertificate -ErrorAction Stop | Out-Null
Get-Command Get-PfxData -ErrorAction Stop | Out-Null
try { $null = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions] } catch {
    throw 'This script requires Windows PowerShell with .NET Framework 4.6 or later, as included with Windows 10 and 11.'
}
if ([string]::IsNullOrWhiteSpace($CommonName)) {
    $CommonName = Read-Host 'Your name for the certificate request'
}
if ([string]::IsNullOrWhiteSpace($EmailAddress)) {
    $EmailAddress = Read-Host 'Your Apple developer contact email'
}
$CommonName = $CommonName.Trim()
$EmailAddress = $EmailAddress.Trim()
if ($CommonName.Length -lt 1 -or $CommonName.Length -gt 128) {
    throw 'Enter a name between 1 and 128 characters.'
}
# These characters have special meaning in INF or X.500 syntax. A plus sign is
# permitted because CERT_NAME_STR_NO_PLUS_FLAG is set in the request below.
if ($CommonName -match '[\x00-\x1F\x7F",;=<>\\%]' -or
    $EmailAddress -match '[\x00-\x1F\x7F",;=<>\\%]') {
    throw 'The name and email cannot contain control characters, quotes, commas, semicolons, equals signs, angle brackets, backslashes, or percent signs.'
}
try { $mailAddress = [System.Net.Mail.MailAddress]::new($EmailAddress) } catch {
    throw 'Enter a valid email address without a display name.'
}
if ($mailAddress.Address -cne $EmailAddress) {
    throw 'Enter only the email address, without a display name.'
}

$documentsPath = [System.Environment]::GetFolderPath(
    [System.Environment+SpecialFolder]::MyDocuments)
if ([string]::IsNullOrWhiteSpace($documentsPath)) {
    throw 'Windows did not return a Documents folder for the current user.'
}
$signingRoot = Join-Path $documentsPath 'ezDealTrackSigning'
Assert-OutsideGitRepository -DirectoryPath $signingRoot
if (-not (Test-Path -LiteralPath $signingRoot)) {
    New-Item -ItemType Directory -Path $signingRoot -ErrorAction Stop | Out-Null
}
if (-not (Test-Path -LiteralPath $signingRoot -PathType Container)) {
    throw 'The signing output location is not a directory.'
}
$requestName = '{0}-{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'),
    ([guid]::NewGuid().ToString('N').Substring(0, 8))
$requestDirectory = Join-Path $signingRoot $requestName
New-Item -ItemType Directory -Path $requestDirectory -ErrorAction Stop | Out-Null
$infPath = Join-Path $requestDirectory 'AppleDistribution.inf'
$csrPath = Join-Path $requestDirectory 'AppleDistribution.certSigningRequest'
$metadataPath = Join-Path $requestDirectory 'request.json'

# Let Windows choose and retain the key container. Snapshot the pending-request
# store so that we can record exactly the new request's public key, not another
# certificate with a similar subject. A concurrent second request fails safely.
$requestStore = [System.Security.Cryptography.X509Certificates.X509Store]::new(
    'REQUEST', [System.Security.Cryptography.X509Certificates.StoreLocation]::CurrentUser)
try {
    $requestStore.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
    $beforeThumbprints = @($requestStore.Certificates | ForEach-Object { $_.Thumbprint })
} finally { $requestStore.Close() }

$infText = @'
[Version]
Signature="$Windows NT$"

[NewRequest]
Subject = "CN={0}, E={1}"
X500NameFlags = 0x20000003
KeyAlgorithm = RSA
KeyLength = 2048
HashAlgorithm = SHA256
KeySpec = AT_SIGNATURE
KeyUsage = 0x80
Exportable = TRUE
MachineKeySet = FALSE
UserProtected = FALSE
ProviderName = "Microsoft Enhanced RSA and AES Cryptographic Provider"
ProviderType = 24
RequestType = PKCS10
'@ -f $CommonName, $EmailAddress
Write-NewTextFile -Path $infPath -Text $infText -Encoding ([System.Text.Encoding]::Unicode)

# PowerShell 5.1 may wrap native stderr as ErrorRecords. Check the process exit
# code instead of treating every native diagnostic as a terminating error.
$previousErrorAction = $ErrorActionPreference
try {
    $ErrorActionPreference = 'Continue'
    $null = & $certreq -user -new $infPath $csrPath 2>&1
    $certreqExitCode = $LASTEXITCODE
} finally { $ErrorActionPreference = $previousErrorAction }
if ($certreqExitCode -ne 0) {
    throw "certreq -new failed with exit code $certreqExitCode. Keep the request folder for troubleshooting: $requestDirectory. No keys or certificates were deleted."
}
if (-not (Test-Path -LiteralPath $csrPath -PathType Leaf) -or
    (Get-Item -LiteralPath $csrPath).Length -eq 0) {
    throw 'certreq reported success but did not create a certificate request.'
}
$csrText = [System.IO.File]::ReadAllText($csrPath)
if ($csrText -notmatch '-----BEGIN (NEW )?CERTIFICATE REQUEST-----') {
    throw 'The output is not a PEM-encoded certificate request. Do not upload it.'
}

try {
    $requestStore.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
    $newRequests = @($requestStore.Certificates | Where-Object {
        $beforeThumbprints -notcontains $_.Thumbprint
    })
    if ($newRequests.Count -ne 1) {
        throw 'Could not uniquely identify the new pending request. Do not create another request concurrently. No keys or certificates were deleted.'
    }
    $pendingRequest = $newRequests[0]
    if (-not $pendingRequest.HasPrivateKey -or
        $pendingRequest.PublicKey.Oid.Value -ne '1.2.840.113549.1.1.1') {
        throw 'The new pending request is missing its RSA private-key association.'
    }
    $rsa = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey(
        $pendingRequest)
    try {
        if ($null -eq $rsa -or $rsa.KeySize -ne 2048) {
            throw 'The pending request does not contain the required RSA 2048-bit key.'
        }
    } finally { if ($null -ne $rsa) { $rsa.Dispose() } }
    $metadata = [ordered]@{
        FormatVersion = 1
        ExpectedTeamId = 'BR7BCGPYDR'
        CommonName = $CommonName
        EmailAddress = $EmailAddress
        WindowsUserSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        ComputerName = [System.Environment]::MachineName
        CreatedUtc = [DateTime]::UtcNow.ToString('o')
        CsrFileName = 'AppleDistribution.certSigningRequest'
        CsrSha256 = (Get-FileHash -LiteralPath $csrPath -Algorithm SHA256).Hash
        PendingRequestThumbprint = $pendingRequest.Thumbprint
        PublicKeyBase64 = [Convert]::ToBase64String($pendingRequest.PublicKey.EncodedKeyValue.RawData)
    }
    Write-NewTextFile -Path $metadataPath -Text ($metadata | ConvertTo-Json) `
        -Encoding ([System.Text.UTF8Encoding]::new($false))
} finally { $requestStore.Close() }

Write-Host ''
Write-Host 'Certificate request created. The private key remains in this Windows user account.'
Write-Host "Upload this file to Apple when creating an Apple Distribution certificate: $csrPath"
Write-Host "Keep this request folder for the export step: $requestDirectory"
Write-Host 'After downloading the issued .cer, run Export-AppleSigningIdentity.ps1 with that certificate and this request folder.'
Write-Host 'Do not generate a replacement request unless you intend to create another signing identity.'
