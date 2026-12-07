$ErrorActionPreference = 'Stop'
if (-not [Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) { exit 1 }
$installed = Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'EndlessNet'
if (-not [string]::Equals($PSScriptRoot, $installed, [StringComparison]::OrdinalIgnoreCase)) { exit 1 }
. (Join-Path $PSScriptRoot 'update-policy.ps1')

# The old worker writes its final status only AFTER msiexec returns. This process
# is detached from the MSI commit action, so waiting for that lock cannot deadlock
# the transaction. Normal schema-1 worker state and its retry budget stay intact.
$root = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'EndlessNet\Client\updates'
$boot = Get-UpdateBootId
$v = [Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $PSScriptRoot 'endlessnet_client_ui.exe'))
$version = [version](@($v.FileMajorPart,$v.FileMinorPart,$v.FileBuildPart) -join '.')
$waiting = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
    try { Invoke-UpdateStatusMigration $root $version $boot; break }
    catch [IO.IOException] {
        if ($waiting.Elapsed.TotalMinutes -ge 20) { throw }
        Start-Sleep -Milliseconds 250
    }
}
& (Join-Path $PSScriptRoot 'endlessnet_update_launcher.exe') --start
exit $LASTEXITCODE
