#Requires -Version 5.1
<#
.SYNOPSIS
Accepts the matching Apple Distribution certificate and exports a protected .p12.
.DESCRIPTION
Use the same Windows computer and user account as New-AppleSigningRequest.ps1.
The downloaded certificate must match that request, team BR7BCGPYDR, an Apple
Distribution common name, and code-signing usage. certreq -user -accept links the
issued certificate to the existing private key. No unrelated certificate is
changed or removed. An already accepted matching certificate can be reused.

The password is entered only through hidden SecureString prompts. It is never a
script argument, printed value, or file. AppleDistribution.p12 is written in the
request folder and an existing file is never overwritten. Local identity checks
do not establish Apple certificate-chain trust or App Store upload eligibility;
the macOS release workflow performs the signing/upload validation.
.PARAMETER CertificatePath
Path to the Apple Distribution .cer downloaded from the Apple Developer portal.
.PARAMETER RequestDirectory
Exact request folder printed by New-AppleSigningRequest.ps1.
.EXAMPLE
.\ios\scripts\Export-AppleSigningIdentity.ps1 -CertificatePath "$env:USERPROFILE\Downloads\distribution.cer" -RequestDirectory '<folder printed by the request script>'
.LINK
https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certreq_1
.LINK
https://learn.microsoft.com/en-us/powershell/module/pki/export-pfxcertificate
.LINK
https://learn.microsoft.com/en-us/powershell/module/pki/get-pfxdata
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string] $CertificatePath,
    [Parameter(Mandatory = $true)][string] $RequestDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$expectedTeamId = 'BR7BCGPYDR'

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

function Get-SubjectValues {
    param(
        [Parameter(Mandatory = $true)]
        [System.Security.Cryptography.X509Certificates.X509Certificate2] $Certificate,
        [Parameter(Mandatory = $true)][string] $Attribute
    )
    $decoded = $Certificate.SubjectName.Decode(
        [System.Security.Cryptography.X509Certificates.X500DistinguishedNameFlags]::UseNewLines)
    foreach ($line in ($decoded -split '\r?\n')) {
        if ($line -match ('^\s*' + [regex]::Escape($Attribute) + '\s*=\s*(.*?)\s*$')) {
            $value = $Matches[1]
            if ($value.StartsWith('"') -and $value.EndsWith('"')) {
                $value = $value.Substring(1, $value.Length - 2).Replace('""', '"')
            }
            $value
        }
    }
}

function Test-SecureStringsEqual {
    param(
        [Parameter(Mandatory = $true)][Security.SecureString] $First,
        [Parameter(Mandatory = $true)][Security.SecureString] $Second
    )
    if ($First.Length -ne $Second.Length) { return $false }
    $firstPointer = [IntPtr]::Zero
    $secondPointer = [IntPtr]::Zero
    try {
        $firstPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($First)
        $secondPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Second)
        $difference = 0
        for ($index = 0; $index -lt $First.Length; $index++) {
            $difference = $difference -bor (
                [Runtime.InteropServices.Marshal]::ReadInt16($firstPointer, $index * 2) -bxor
                [Runtime.InteropServices.Marshal]::ReadInt16($secondPointer, $index * 2))
        }
        return $difference -eq 0
    } finally {
        if ($firstPointer -ne [IntPtr]::Zero) {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($firstPointer)
        }
        if ($secondPointer -ne [IntPtr]::Zero) {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secondPointer)
        }
    }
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

$directory = Get-Item -LiteralPath $RequestDirectory -ErrorAction Stop
if ($directory -isnot [System.IO.DirectoryInfo]) {
    throw 'RequestDirectory must be the folder created by New-AppleSigningRequest.ps1.'
}
$RequestDirectory = $directory.FullName
$documentsPath = [System.Environment]::GetFolderPath(
    [System.Environment+SpecialFolder]::MyDocuments)
if ([string]::IsNullOrWhiteSpace($documentsPath)) {
    throw 'Windows did not return a Documents folder for the current user.'
}
$signingRoot = [System.IO.Path]::GetFullPath((Join-Path $documentsPath 'ezDealTrackSigning'))
$rootPrefix = $signingRoot.TrimEnd('\') + '\'
if (-not $RequestDirectory.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw 'Use the request folder below this Windows user account''s Documents\ezDealTrackSigning.'
}
Assert-OutsideGitRepository -DirectoryPath $RequestDirectory
$metadataPath = Join-Path $RequestDirectory 'request.json'
$metadata = Get-Content -LiteralPath $metadataPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($metadata.FormatVersion -ne 1 -or $metadata.ExpectedTeamId -cne $expectedTeamId -or
    $metadata.CsrFileName -cne 'AppleDistribution.certSigningRequest') {
    throw 'The request metadata is not for this ezDealTrack signing workflow.'
}
if ($metadata.WindowsUserSid -cne [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or
    $metadata.ComputerName -ine [System.Environment]::MachineName) {
    throw 'Use the same Windows computer and user account that created the certificate request.'
}
$csrPath = Join-Path $RequestDirectory 'AppleDistribution.certSigningRequest'
if ((Get-FileHash -LiteralPath $csrPath -Algorithm SHA256).Hash -cne $metadata.CsrSha256) {
    throw 'The certificate request has changed since it was created. Use the original request folder.'
}
$outputPath = Join-Path $RequestDirectory 'AppleDistribution.p12'
if (Test-Path -LiteralPath $outputPath) {
    throw "The output already exists and will not be overwritten: $outputPath"
}
$certificateFile = Get-Item -LiteralPath $CertificatePath -ErrorAction Stop
if ($certificateFile -isnot [System.IO.FileInfo] -or $certificateFile.Extension -ine '.cer') {
    throw 'CertificatePath must point to the downloaded Apple Distribution .cer file.'
}
$certificateBytes = [System.IO.File]::ReadAllBytes($certificateFile.FullName)
if ([System.Security.Cryptography.X509Certificates.X509Certificate2]::GetCertContentType(
        $certificateBytes) -ne [System.Security.Cryptography.X509Certificates.X509ContentType]::Cert) {
    throw 'The selected file must contain one public certificate, not a certificate bundle or private-key archive.'
}

$certificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new($certificateBytes)
$installedCertificate = $null
$publicKey = $null
$privateKey = $null
$password = $null
$confirmation = $null
try {
    $commonNames = @(Get-SubjectValues -Certificate $certificate -Attribute 'CN')
    $teamUnits = @(Get-SubjectValues -Certificate $certificate -Attribute 'OU')
    if ($commonNames.Count -ne 1 -or -not $commonNames[0].StartsWith(
            'Apple Distribution: ', [System.StringComparison]::Ordinal)) {
        throw 'This is not an Apple Distribution identity. Select Apple Distribution when creating the certificate.'
    }
    if ($teamUnits.Count -ne 1 -or $teamUnits[0] -cne $expectedTeamId) {
        throw "The certificate must belong to Apple Developer team $expectedTeamId."
    }
    if ($certificate.NotBefore.ToUniversalTime() -gt [DateTime]::UtcNow -or
        $certificate.NotAfter.ToUniversalTime() -le [DateTime]::UtcNow) {
        throw 'The certificate is expired or not yet valid. Check the certificate and Windows clock.'
    }
    $ekuExtensions = @($certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.37' })
    if ($ekuExtensions.Count -ne 1) { throw 'The certificate has no code-signing usage extension.' }
    $eku = [System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new(
        $ekuExtensions[0], $ekuExtensions[0].Critical)
    if (@($eku.EnhancedKeyUsages | Where-Object { $_.Value -eq '1.3.6.1.5.5.7.3.3' }).Count -ne 1) {
        throw 'The certificate is not authorized for code signing.'
    }
    $usageExtensions = @($certificate.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.15' })
    if ($usageExtensions.Count -ne 1) { throw 'The certificate has no digital-signature key usage.' }
    $usage = [System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new(
        $usageExtensions[0], $usageExtensions[0].Critical)
    if (($usage.KeyUsages -band [System.Security.Cryptography.X509Certificates.X509KeyUsageFlags]::DigitalSignature) -eq 0) {
        throw 'The certificate does not permit digital signatures.'
    }
    if ($certificate.PublicKey.Oid.Value -ne '1.2.840.113549.1.1.1' -or
        [Convert]::ToBase64String($certificate.PublicKey.EncodedKeyValue.RawData) -cne $metadata.PublicKeyBase64) {
        throw 'This certificate does not match the public key in the saved request. Download the certificate issued from that exact CSR.'
    }
    $publicKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($certificate)
    if ($null -eq $publicKey -or $publicKey.KeySize -ne 2048) {
        throw 'The certificate does not contain the expected RSA 2048-bit public key.'
    }

    $certificateStorePath = 'Cert:\CurrentUser\My\' + $certificate.Thumbprint
    $installedCertificate = Get-Item -LiteralPath $certificateStorePath -ErrorAction SilentlyContinue
    if ($null -eq $installedCertificate -or -not $installedCertificate.HasPrivateKey) {
        $previousErrorAction = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            $null = & $certreq -user -accept $certificateFile.FullName 2>&1
            $certreqExitCode = $LASTEXITCODE
        } finally { $ErrorActionPreference = $previousErrorAction }
        if ($certreqExitCode -ne 0) {
            throw "certreq -accept failed with exit code $certreqExitCode. Use the Windows account that created this request. No keys or certificates were deleted."
        }
        $installedCertificate = Get-Item -LiteralPath $certificateStorePath -ErrorAction Stop
    }
    if (-not $installedCertificate.HasPrivateKey) {
        throw 'The certificate has no matching private key in this Windows user account. A .cer file alone cannot sign the app.'
    }
    $privateKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($installedCertificate)
    if ($null -eq $privateKey) { throw 'Windows cannot access the certificate''s RSA private key.' }
    $challenge = New-Object byte[] 32
    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $random.GetBytes($challenge) } finally { $random.Dispose() }
    $signature = $privateKey.SignData($challenge, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    if (-not $publicKey.VerifyData($challenge, $signature,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256,
            [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)) {
        throw 'The installed private key does not match the downloaded certificate.'
    }

    $password = Read-Host 'Choose a strong .p12 password (at least 12 characters); save it in your password manager' -AsSecureString
    if ($password.Length -lt 12) { throw 'The .p12 password must have at least 12 characters.' }
    $confirmation = Read-Host 'Confirm the .p12 password' -AsSecureString
    if (-not (Test-SecureStringsEqual -First $password -Second $confirmation)) {
        throw 'The passwords did not match. No .p12 was exported; run this export script again.'
    }
    # PKIClient's default TripleDES_SHA1 format is selected explicitly for broad
    # PKCS#12 importer compatibility. The password never becomes a script argument.
    Export-PfxCertificate -Cert $installedCertificate -FilePath $outputPath `
        -Password $password -ChainOption EndEntityCertOnly -NoProperties `
        -CryptoAlgorithmOption TripleDES_SHA1 -NoClobber -ErrorAction Stop | Out-Null
    $exported = Get-PfxData -FilePath $outputPath -Password $password -ErrorAction Stop
    $exportedCertificates = @($exported.EndEntityCertificates)
    if ($exportedCertificates.Count -ne 1 -or
        $exportedCertificates[0].Thumbprint -cne $certificate.Thumbprint) {
        throw 'The exported identity did not pass the read-back check. Do not upload this .p12.'
    }
    Write-Host ''
    Write-Host "Password-protected signing identity exported: $outputPath"
    Write-Host "Team: $expectedTeamId"
    Write-Host "Certificate SHA-1 thumbprint: $($certificate.Thumbprint)"
    Write-Host "Certificate expires (UTC): $($certificate.NotAfter.ToUniversalTime().ToString('u'))"
    Write-Host 'Keep the .p12 and its password private. Use the GitHub app-store environment secrets described in WINDOWS_RELEASE.md.'
    Write-Host 'The original private key remains in this Windows user account. No certificate was revoked or removed.'
    Write-Host 'Local identity checks passed; the macOS release workflow must still validate Apple trust and upload eligibility.'
} finally {
    if ($null -ne $confirmation) { $confirmation.Dispose() }
    if ($null -ne $password) { $password.Dispose() }
    if ($null -ne $privateKey) { $privateKey.Dispose() }
    if ($null -ne $publicKey) { $publicKey.Dispose() }
    if ($null -ne $installedCertificate) { $installedCertificate.Dispose() }
    $certificate.Dispose()
}
