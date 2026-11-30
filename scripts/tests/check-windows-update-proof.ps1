param([string]$Fixture)
$ErrorActionPreference = 'Stop'
if (-not $Fixture) {
    & go -C (Join-Path $PSScriptRoot '../..') test ./scripts/ci -run '^TestWindowsUpdateProof$' -count=1
    exit $LASTEXITCODE
}
. (Join-Path $PSScriptRoot '../../app/windows/release-signature.ps1')

function Assert-Rejected([scriptblock]$Action) {
    try { & $Action | Out-Null }
    catch { return }
    throw 'Invalid release proof was accepted'
}

$ReleaseVerifier = Join-Path $Fixture 'release-verify.exe'
$payload = Join-Path $Fixture 'windows-update.json'
$proof = Join-Path $Fixture 'windows-update.sig'
$package = Join-Path $Fixture 'update.msi'
[IO.File]::WriteAllBytes($package, [byte[]]@(1, 2, 3))
$verified = Read-SignedRelease $payload $proof
if ($verified.version -cne '0.9.0') { throw 'Verified release version was lost' }
$stream = [IO.File]::OpenRead($package)
try { Assert-ReleasePackage $stream $verified }
finally { $stream.Dispose() }
[IO.File]::WriteAllBytes($package, [byte[]]@(1, 9, 3))
$stream = [IO.File]::OpenRead($package)
try { Assert-Rejected { Assert-ReleasePackage $stream $verified } }
finally { $stream.Dispose() }
[IO.File]::AppendAllText($payload, ' ')
Assert-Rejected { Read-SignedRelease $payload $proof }
Remove-Item -LiteralPath $proof
Assert-Rejected { Read-SignedRelease $payload $proof }
