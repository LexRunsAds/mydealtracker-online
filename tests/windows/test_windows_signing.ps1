#Requires -Version 5.1
<#
Exercises the real Windows CSR/export helpers with a synthetic, one-hour signing
identity. Run only on a disposable GitHub-hosted Windows runner with Windows
PowerShell 5.1. No Apple services, credentials, or uploaded artifacts are used.

The temporary CA's PUBLIC certificate is trusted in LocalMachine\Root on this
disposable runner, avoiding CurrentUser\Root's interactive trust dialog. The
finally block removes only this run's certificates, private key, and files.

Microsoft APIs used (all available in .NET Framework 4.8):
https://learn.microsoft.com/dotnet/api/system.security.cryptography.x509certificates.certificaterequest.-ctor
https://learn.microsoft.com/dotnet/api/system.security.cryptography.x509certificates.certificaterequest.create
https://learn.microsoft.com/powershell/module/microsoft.powershell.management/remove-item?view=powershell-5.1
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT -or
    $env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'This integration test may run only on a disposable GitHub-hosted Windows runner.'
}
if ($PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or
    $PSVersionTable.PSVersion.Minor -lt 1) {
    throw 'Run this integration test with shell: powershell (Windows PowerShell 5.1).'
}
$principal = [Security.Principal.WindowsPrincipal]::new(
    [Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'The disposable hosted Windows runner must have its default administrator privileges.'
}
$null = [System.Security.Cryptography.X509Certificates.CertificateRequest]

function Assert-True {
    param([bool] $Condition, [string] $Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Rejected {
    param([scriptblock] $Action, [string] $ExpectedMessage)
    $rejected = $false
    try { & $Action } catch {
        $rejected = $true
        if ($ExpectedMessage -and $_.Exception.Message -notmatch $ExpectedMessage) { throw }
    }
    Assert-True $rejected 'An operation that should have been rejected succeeded.'
}

function Invoke-TestExport {
    param([string] $CerPath, [string] $RequestPath, [object] $PromptState)
    # This mock exists only in this invocation's scope. The helper receives new
    # SecureString copies, which it can dispose without affecting the test value.
    function Read-Host {
        param([string] $Prompt, [switch] $AsSecureString)
        if (-not $AsSecureString) { throw 'The export helper requested a visible password prompt.' }
        $PromptState.Count++
        $PromptState.Password.Copy()
    }
    & $exportHelper -CertificatePath $CerPath -RequestDirectory $RequestPath 6>$null
}

function New-TestLeaf {
    param(
        [System.Security.Cryptography.X509Certificates.PublicKey] $PublicKey,
        [string] $TeamId
    )
    $subject = [System.Security.Cryptography.X509Certificates.X500DistinguishedName]::new(
        "CN=Apple Distribution: ezDealTrack CI $runId ($TeamId), OU=$TeamId, O=ezDealTrack CI, C=US")
    # The PublicKey+padding constructor is newer .NET. Use the three-argument
    # Framework overload and an explicit issuer signature generator instead.
    $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
        $subject, $PublicKey, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $request.CertificateExtensions.Add(
        [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false, $false, 0, $true))
    $request.CertificateExtensions.Add(
        [System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new(
            [System.Security.Cryptography.X509Certificates.X509KeyUsageFlags]::DigitalSignature, $true))
    $usages = [System.Security.Cryptography.OidCollection]::new()
    $null = $usages.Add([System.Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))
    $request.CertificateExtensions.Add(
        [System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($usages, $false))
    $serial = [guid]::NewGuid().ToByteArray()
    $serial[0] = ($serial[0] -band 0x7f) -bor 1
    $request.Create($caCertificate.SubjectName, $issuerGenerator,
        [DateTimeOffset]::UtcNow.AddMinutes(-1), [DateTimeOffset]::UtcNow.AddHours(1), $serial)
}

$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$newHelper = Join-Path $repoRoot 'ios\scripts\New-AppleSigningRequest.ps1'
$exportHelper = Join-Path $repoRoot 'ios\scripts\Export-AppleSigningIdentity.ps1'
$signingRoot = Join-Path ([Environment]::GetFolderPath(
    [Environment+SpecialFolder]::MyDocuments)) 'ezDealTrackSigning'
$rootAlreadyExisted = Test-Path -LiteralPath $signingRoot
$beforeFolders = @(Get-ChildItem -LiteralPath $signingRoot -Directory -ErrorAction SilentlyContinue |
    ForEach-Object { $_.FullName })
$runId = [guid]::NewGuid().ToString('N')
$requestCommonName = "ezDealTrack CI $runId"
$requestFolders = @()
$generatedKey = $null
$pendingRequest = $null
$caKey = $null
$caCertificate = $null
$caPublicCertificate = $null
$rootThumbprint = $null
$leafCertificates = [System.Collections.Generic.List[System.Security.Cryptography.X509Certificates.X509Certificate2]]::new()
$importedIdentity = $null
$importedKey = $null
$testPassword = ConvertTo-SecureString ([guid]::NewGuid().ToString('N')) -AsPlainText -Force
$wrongPassword = ConvertTo-SecureString ([guid]::NewGuid().ToString('N')) -AsPlainText -Force
$failure = $null
$cleanupErrors = [System.Collections.Generic.List[string]]::new()

try {
    try {
        & $newHelper -CommonName $requestCommonName -EmailAddress 'ios-ci@example.invalid' 6>$null
    } finally {
        # Identify this call's directory even if the helper fails after creating it.
        $requestFolders = @(Get-ChildItem -LiteralPath $signingRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { $beforeFolders -notcontains $_.FullName } |
            Where-Object {
                $inf = Join-Path $_.FullName 'AppleDistribution.inf'
                (Test-Path -LiteralPath $inf) -and
                    ([IO.File]::ReadAllText($inf).Contains($requestCommonName))
            })
    }
    Assert-True ($requestFolders.Count -eq 1) 'CSR helper did not create exactly one identifiable request folder.'
    $requestFolder = $requestFolders[0].FullName
    $metadata = Get-Content -LiteralPath (Join-Path $requestFolder 'request.json') -Raw | ConvertFrom-Json
    $pendingRequest = Get-Item -LiteralPath ('Cert:\CurrentUser\REQUEST\' + $metadata.PendingRequestThumbprint)
    Assert-True ($pendingRequest.GetNameInfo(
        [System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false) -ceq $requestCommonName) `
        'The metadata selected a different pending request.'
    Assert-True ($pendingRequest.HasPrivateKey) 'The generated request has no private-key association.'
    Assert-True ([Convert]::ToBase64String($pendingRequest.PublicKey.EncodedKeyValue.RawData) -ceq
        $metadata.PublicKeyBase64) 'The saved public key does not match the generated request.'
    $generatedKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($pendingRequest)
    Assert-True ($null -ne $generatedKey) 'The generated request has no accessible RSA private key.'
    # GetRSAPrivateKey returns the RSA abstraction; its concrete wrapper is not a
    # contract about the provider selected by certreq. Actual exportability is
    # exercised below through the real PKIClient export and private-key reimport.
    Write-Host 'PASS: real certreq generated a matching request and private-key association.'

    $caKey = [System.Security.Cryptography.RSACng]::new(2048)
    $caRequest = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
        "CN=ezDealTrack disposable CI root $runId", $caKey,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $caRequest.CertificateExtensions.Add(
        [System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($true, $false, 0, $true))
    $caUsage = [System.Security.Cryptography.X509Certificates.X509KeyUsageFlags]::KeyCertSign -bor
        [System.Security.Cryptography.X509Certificates.X509KeyUsageFlags]::CrlSign
    $caRequest.CertificateExtensions.Add(
        [System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new($caUsage, $true))
    $caCertificate = $caRequest.CreateSelfSigned(
        [DateTimeOffset]::UtcNow.AddMinutes(-5), [DateTimeOffset]::UtcNow.AddHours(2))
    $caPublicCertificate = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new(
        $caCertificate.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
    Assert-True (-not (Test-Path -LiteralPath ('Cert:\LocalMachine\Root\' + $caPublicCertificate.Thumbprint))) `
        'A synthetic root unexpectedly already exists.'
    $rootThumbprint = $caPublicCertificate.Thumbprint
    Write-Host 'CHECK: installing this run''s synthetic public root on the disposable runner.'
    $rootStore = [System.Security.Cryptography.X509Certificates.X509Store]::new('Root', 'LocalMachine')
    try {
        $rootStore.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
        $rootStore.Add($caPublicCertificate)
    } finally { $rootStore.Close() }
    Write-Host 'CHECK: temporary root installed; checking certificate validation and export.'
    $issuerGenerator = [System.Security.Cryptography.X509Certificates.X509SignatureGenerator]::CreateForRSA(
        $caKey, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)

    foreach ($case in @(
        @{ Name = 'wrong-team'; Key = $pendingRequest.PublicKey; Team = 'ZZZZZZZZZZ'; Error = 'must belong to Apple Developer team' },
        @{ Name = 'wrong-request'; Key = $caCertificate.PublicKey; Team = 'BR7BCGPYDR'; Error = 'does not match the public key' }
    )) {
        $leaf = New-TestLeaf -PublicKey $case.Key -TeamId $case.Team
        $leafCertificates.Add($leaf)
        $cerPath = Join-Path $requestFolder ($case.Name + '.cer')
        [IO.File]::WriteAllBytes($cerPath, $leaf.Export(
            [System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
        $prompts = [pscustomobject]@{ Count = 0; Password = $testPassword }
        Assert-Rejected { Invoke-TestExport $cerPath $requestFolder $prompts } $case.Error
        Assert-True ($prompts.Count -eq 0) 'An invalid certificate reached the password prompt.'
        Assert-True (-not (Test-Path -LiteralPath ('Cert:\CurrentUser\My\' + $leaf.Thumbprint))) `
            'An invalid certificate was accepted into the personal store.'
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $requestFolder 'AppleDistribution.p12'))) `
            'An invalid certificate produced a private-key export.'
        Write-Host ('PASS: ' + $case.Name + ' rejected before acceptance/export.')
    }

    $matchingLeaf = New-TestLeaf -PublicKey $pendingRequest.PublicKey -TeamId 'BR7BCGPYDR'
    $leafCertificates.Add($matchingLeaf)
    $matchingPath = Join-Path $requestFolder 'matching-distribution.cer'
    [IO.File]::WriteAllBytes($matchingPath, $matchingLeaf.Export(
        [System.Security.Cryptography.X509Certificates.X509ContentType]::Cert))
    $prompts = [pscustomobject]@{ Count = 0; Password = $testPassword }
    Write-Host 'CHECK: accepting the matching certificate and exporting its private identity.'
    Invoke-TestExport $matchingPath $requestFolder $prompts
    Assert-True ($prompts.Count -eq 2) 'The export did not request and confirm a hidden password.'
    $p12Path = Join-Path $requestFolder 'AppleDistribution.p12'
    $pfxData = Get-PfxData -FilePath $p12Path -Password $testPassword
    $identities = @($pfxData.EndEntityCertificates)
    Assert-True ($identities.Count -eq 1 -and $identities[0].Thumbprint -ceq $matchingLeaf.Thumbprint) `
        'The .p12 does not contain exactly the expected identity.'
    $importedIdentity = [System.Security.Cryptography.X509Certificates.X509Certificate2]::new(
        [IO.File]::ReadAllBytes($p12Path), $testPassword,
        [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)
    Assert-True ($importedIdentity.HasPrivateKey) 'The exported .p12 has no private key.'
    $importedKey = [System.Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($importedIdentity)
    $challenge = [Text.Encoding]::UTF8.GetBytes('ezDealTrack synthetic export verification')
    $signature = $importedKey.SignData($challenge, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    Assert-True ($generatedKey.VerifyData($challenge, $signature,
        [System.Security.Cryptography.HashAlgorithmName]::SHA256,
        [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)) 'The exported private key cannot sign for the original request.'
    Write-Host 'PASS: real certreq accept and PKIClient export produced one usable private identity.'

    Assert-Rejected { Get-PfxData -FilePath $p12Path -Password $wrongPassword | Out-Null } ''
    Write-Host 'PASS: a wrong password cannot open the exported identity.'
    $beforeHash = (Get-FileHash -LiteralPath $p12Path -Algorithm SHA256).Hash
    $prompts = [pscustomobject]@{ Count = 0; Password = $testPassword }
    Assert-Rejected { Invoke-TestExport $matchingPath $requestFolder $prompts } 'already exists and will not be overwritten'
    Assert-True ($prompts.Count -eq 0 -and
        (Get-FileHash -LiteralPath $p12Path -Algorithm SHA256).Hash -ceq $beforeHash) `
        'The overwrite rejection changed the existing export or requested another password.'
    Write-Host 'PASS: an existing private-key export is preserved.'
} catch { $failure = $_ } finally {
    # Find only our uniquely named request, including a partially failed CSR run.
    $ownedPending = @()
    try {
        $ownedPending = @(Get-ChildItem Cert:\CurrentUser\REQUEST -ErrorAction SilentlyContinue |
            Where-Object { $_.GetNameInfo(
                [System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false) -ceq $requestCommonName })
    } catch { $cleanupErrors.Add('Could not inspect this test''s pending request during cleanup.') }
    if ($null -ne $importedKey) { $importedKey.Dispose() }
    if ($null -ne $importedIdentity) { $importedIdentity.Dispose() }
    if ($null -ne $generatedKey) { $generatedKey.Dispose() }
    $ownedCertificatePaths = @($leafCertificates | ForEach-Object { 'Cert:\CurrentUser\My\' + $_.Thumbprint })
    $ownedCertificatePaths += @($ownedPending | ForEach-Object { 'Cert:\CurrentUser\REQUEST\' + $_.Thumbprint })
    $testKeyDeleted = $false
    foreach ($path in $ownedCertificatePaths) {
        try {
            $stored = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
            if ($null -ne $stored) {
                if ($stored.HasPrivateKey -and -not $testKeyDeleted) {
                    # The certificate provider handles both CSP and CNG keys.
                    # Paths contain only our exact generated hex thumbprints.
                    Remove-Item -Path $path -DeleteKey -Force
                    $testKeyDeleted = $true
                } else { Remove-Item -LiteralPath $path -Force }
                $stored.Dispose()
            }
        } catch { $cleanupErrors.Add('Could not remove this test''s identity: ' + $_.Exception.Message) }
    }
    foreach ($leaf in $leafCertificates) { $leaf.Dispose() }
    foreach ($pending in $ownedPending) { $pending.Dispose() }
    if ($rootThumbprint) {
        $path = 'Cert:\LocalMachine\Root\' + $rootThumbprint
        try { if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force } }
        catch { $cleanupErrors.Add('Could not remove this test''s public root certificate.') }
    }
    if ($null -ne $pendingRequest) { $pendingRequest.Dispose() }
    if ($null -ne $caPublicCertificate) { $caPublicCertificate.Dispose() }
    if ($null -ne $caCertificate) { $caCertificate.Dispose() }
    if ($null -ne $caKey) { $caKey.Dispose() }
    $testPassword.Dispose()
    $wrongPassword.Dispose()
    foreach ($folder in $requestFolders) {
        try { Remove-Item -LiteralPath $folder.FullName -Recurse -Force }
        catch { $cleanupErrors.Add('Could not remove this test''s temporary signing files.') }
    }
    if (-not $rootAlreadyExisted -and (Test-Path -LiteralPath $signingRoot) -and
        @(Get-ChildItem -LiteralPath $signingRoot -Force).Count -eq 0) {
        try { Remove-Item -LiteralPath $signingRoot -Force }
        catch { $cleanupErrors.Add('Could not remove this test''s empty output directory.') }
    }
}
if ($null -ne $failure) {
    if ($cleanupErrors.Count -gt 0) { Write-Warning ($cleanupErrors -join ' ') }
    throw $failure
}
if ($cleanupErrors.Count -gt 0) { throw ($cleanupErrors -join ' ') }
Write-Host 'Windows signing integration: 6 checks passed; synthetic signing material removed.'
