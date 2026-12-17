# Copyright 2025-2026 Coder, Kyle J. (github.com/KCoderVA)
#
# Licensed under the Apache License, Version 2.0 (the "License"); you may not use this file except in compliance with the License.
# You may obtain a copy of the License at http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.

<#
.SYNOPSIS
  Developer script: Authenticode-signs every .ps1 under a folder (normally Publish-ToShare's staging copy).
.DESCRIPTION
  Only needed if VA policy requires signed scripts (execution policy AllSigned/RemoteSigned enforced by GPO for
  network paths, or AppLocker script rules). The certificate must be a code-signing certificate in
  Cert:\CurrentUser\My that staff PCs trust (issued by VA PKI / OIT; ask before buying or self-signing).
  Do not sign the repo copies: a signature block changes the file, and the two variants' shared files would
  stop being byte-identical. Publish-ToShare.ps1 -CertificateThumbprint signs its staging copy instead.
.EXAMPLE
  .\Set-CodeSignature.ps1 -Path C:\temp\stage -CertificateThumbprint 0123ABCD... -TimestampServer http://timestamp.example
.NOTES
  Version 0.3.0. Windows only (uses the certificate store and Set-AuthenticodeSignature).
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$Path,
    [Parameter(Mandatory)][string]$CertificateThumbprint,
    [string]$TimestampServer
)

$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Code signing needs Windows (certificate store + Set-AuthenticodeSignature).' }
$thumb = ($CertificateThumbprint -replace '\s', '').ToUpperInvariant()
$cert = Get-ChildItem -Path 'Cert:\CurrentUser\My' -CodeSigningCert | Where-Object { $_.Thumbprint -eq $thumb } | Select-Object -First 1
if ($null -eq $cert) { throw "No code-signing certificate with thumbprint $thumb in Cert:\CurrentUser\My." }
if ($cert.NotAfter -lt (Get-Date)) { throw "The certificate expired on $($cert.NotAfter)." }
if ($cert.NotAfter -lt (Get-Date).AddDays(30)) { Write-Warning "The certificate expires on $($cert.NotAfter). Without a timestamp, signatures stop being valid then." }

$files = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Include '*.ps1', '*.psm1')
$bad = 0
foreach ($f in $files) {
    if (-not $PSCmdlet.ShouldProcess($f.FullName, 'sign')) { continue }
    $sigArgs = @{ FilePath = $f.FullName; Certificate = $cert; HashAlgorithm = 'SHA256' }
    if ($TimestampServer) { $sigArgs.TimestampServer = $TimestampServer }
    $r = Set-AuthenticodeSignature @sigArgs
    if ($r.Status -ne 'Valid') { $bad++; Write-Warning "$($f.Name): $($r.Status) $($r.StatusMessage)" }
}
if ($bad -gt 0) { throw "$bad file(s) were not signed correctly." }
Write-Host ("Signed {0} script(s) with {1} (expires {2:yyyy-MM-dd})." -f $files.Count, $cert.Subject, $cert.NotAfter)
