$ReleaseVerifier = Join-Path $PSScriptRoot 'release-verify.exe'

function Read-SignedRelease([string]$Manifest, [string]$Signature) {
    $encoded = & $ReleaseVerifier $Manifest $Signature
    if ($LASTEXITCODE -ne 0) { throw 'Invalid ML-DSA-65 release proof' }
    $bytes = [Convert]::FromBase64String($encoded)
    $release = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
    if ($release.schema -cne 2 -or $release.algorithm -cne 'ml-dsa-65' -or
        $release.key_id -cnotmatch '^ml-dsa-65:[0-9a-f]{64}$' -or $release.repository -cne 'endless-net/client-ui' -or
        $release.version -cnotmatch '^0\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,4})$' -or
        $release.commit -cnotmatch '^[0-9a-f]{40}$' -or
        $release.msi.sha256 -cnotmatch '^[0-9a-f]{64}$' -or
        ($release.msi.size -isnot [int] -and $release.msi.size -isnot [long]) -or $release.msi.size -lt 1 -or $release.msi.size -gt 1GB) {
        throw 'Invalid Windows release manifest'
    }
    return $release
}

function Assert-ReleasePackage([IO.Stream]$Stream, $Release) {
    if ($Stream.Length -ne $Release.msi.size) { throw 'Incorrect release package size' }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($Stream)).Replace('-', '') }
    finally { $sha.Dispose() }
    if ($hash -ine $Release.msi.sha256) { throw 'Package bytes differ from signed release' }
}
