param(
    [ValidateSet('Info','Request','Confirm','Recover','Boot')][string]$Mode = 'Info',
    [string]$Version,
    [string]$Context,
    [string]$Operation
)
$ErrorActionPreference = 'Stop'
try {
    if ($Mode -eq 'Info') {
        $exe = Join-Path $PSScriptRoot 'endlessnet_client_ui.exe'
        $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
        Write-Output (@($v.FileMajorPart,$v.FileMinorPart,$v.FileBuildPart) -join '.')
        exit 0
    }
    if ($Mode -eq 'Boot') {
        . (Join-Path $PSScriptRoot 'update-policy.ps1')
        Write-Output (Get-UpdateBootId)
        exit 0
    }
    if ($Version -cnotmatch '^0\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,4})$') { throw 'Invalid version' }
    if ($Context -cnotmatch '^[0-9a-f]{64}$') { throw 'Invalid update context' }
    $service = Join-Path ([Environment]::SystemDirectory) 'sc.exe'
    if ($Mode -eq 'Request') {
        $Operation = [guid]::NewGuid().ToString('N')
        & $service start endlessnet-updater $Version $Operation $Context | Out-Null
    } else {
        if ($Operation -cnotmatch '^[0-9a-f]{32}$') { throw 'Invalid operation' }
        $action = if ($Mode -eq 'Confirm') { 'confirm' } else { 'recover' }
        & $service start endlessnet-updater $Version $Operation $Context $action | Out-Null
    }
    if ($LASTEXITCODE) { throw 'Cannot request service' }
    Write-Output $Operation
    exit 0
} catch {
    exit 1
}
exit 1
