param(
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$Operation,
    [Parameter(Mandatory)][string]$Context,
    [switch]$Confirm,
    [switch]$Recover
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'release-signature.ps1')
. (Join-Path $PSScriptRoot 'update-policy.ps1')
Add-Type -AssemblyName System.Net.Http

function Save-Status($Code) {
    $target = Join-Path $root 'status.json'
    $pending = Join-Path $stage 'status.json'
    $previous = Join-Path $stage 'previous-status.json'
    $ledger.exit_code = $Code
    $json = $ledger | ConvertTo-Json -Compress
    [IO.File]::WriteAllText($pending, $json, [Text.Encoding]::UTF8)
    for ($attempt = 0; $attempt -lt 8; $attempt++) {
        try {
            if ([IO.File]::Exists($target)) { [IO.File]::Replace($pending, $target, $previous) }
            else { [IO.File]::Move($pending, $target) }
            return
        } catch [IO.IOException] { Start-Sleep -Milliseconds 30 }
    }
    throw 'Cannot save update status'
}

function Save-ReleaseAsset([string]$Name, [long]$Maximum) {
    $target = Join-Path $stage $Name
    $uri = [uri]"https://github.com/endless-net/client-ui/releases/download/v$Version/$Name"
    $hosts = @('github.com','release-assets.githubusercontent.com','objects.githubusercontent.com','github-releases.githubusercontent.com')
    $timeout = [Threading.CancellationTokenSource]::new([TimeSpan]::FromMinutes(2))
    try {
        for ($hop = 0; $hop -le 3; $hop++) {
            if ($uri.Scheme -ne 'https' -or $uri.Port -ne 443 -or $uri.UserInfo -or $uri.Fragment -or $uri.Host -notin $hosts) {
                throw 'Unexpected release asset URL'
            }
            $response = $http.GetAsync($uri, [Net.Http.HttpCompletionOption]::ResponseHeadersRead, $timeout.Token).GetAwaiter().GetResult()
            try {
                $status = [int]$response.StatusCode
                if ($status -in 301,302,303,307,308 -and $response.Headers.Location -and $hop -lt 3) {
                    $uri = [uri]::new($uri, $response.Headers.Location)
                    continue
                }
                if ($status -ne 200 -or $response.Content.Headers.ContentLength -gt $Maximum) { throw 'Release asset response rejected' }
                $inputStream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                $output = [IO.File]::Open($target, 'CreateNew', 'Write', 'None')
                try {
                    $buffer = [byte[]]::new(65536)
                    $total = 0L
                    while (($size = $inputStream.ReadAsync($buffer, 0, $buffer.Length, $timeout.Token).GetAwaiter().GetResult()) -gt 0) {
                        $total += $size
                        if ($total -gt $Maximum) { throw 'Release asset too large' }
                        $output.Write($buffer, 0, $size)
                    }
                } finally { $output.Dispose() }
                return $target
            } finally { $response.Dispose() }
        }
    } finally { $timeout.Dispose() }
    throw 'Too many release asset redirects'
}

function Assert-InstallerIdentity([string]$Path) {
    $installer = New-Object -ComObject WindowsInstaller.Installer
    try {
        $db = $installer.OpenDatabase($Path, 0)
        try {
            foreach ($entry in @(@('ProductVersion', $Version), @('UpgradeCode', '{FA0F488C-9869-47EC-A2B0-F41313F40657}'))) {
                $quote = [char]96
                $query = ('SELECT {0}Value{0} FROM {0}Property{0} WHERE {0}Property{0} = ''{1}''' -f $quote, $entry[0])
                $view = $db.OpenView($query)
                try {
                    $view.Execute()
                    $record = $view.Fetch()
                    if (-not $record -or $record.StringData(1) -cne $entry[1]) { throw 'Wrong package identity' }
                } finally { $view.Close() }
            }
        } finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($db) }
    } finally { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer) }
}

function Test-AppProcessesExited {
    foreach ($process in @(Get-Process -Name endlessnet_client_ui,endlessnet_update_agent,endlessnet_update_launcher -ErrorAction SilentlyContinue)) {
        try {
            $path = $process.Path
            if (-not $path -or $path -ieq (Join-Path $PSScriptRoot ($process.ProcessName + '.exe'))) { return $false }
        } catch { return $false }
    }
    return $true
}

if ($Version -cnotmatch '^0\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,4})$' -or
    $Operation -cnotmatch '^[0-9a-f]{32}$' -or $Context -cnotmatch '^[0-9a-f]{64}$') { exit 1 }
if (-not [Security.Principal.WindowsIdentity]::GetCurrent().IsSystem) { exit 1 }
$root = Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'EndlessNet\Client\updates'
try {
    $parent = [IO.DirectoryInfo]::new($root)
    while ($parent) {
        if (!$parent.Exists -or ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid update directory' }
        $parent = $parent.Parent
    }
    if ($Confirm) {
        $status = Get-Content -LiteralPath (Join-Path $root 'status.json') -Raw | ConvertFrom-Json
        if ($status.operation -cne $Operation -or $status.version -cne $Version -or
            $status.context -cne $Context -or $status.phase -cne 'awaitingConfirmation') { exit 1 }
        $confirmation = [IO.File]::Open((Join-Path $root "confirm-$Operation"), 'CreateNew', 'Write', 'None')
        try {
            $bytes = [Text.Encoding]::ASCII.GetBytes($Context)
            $confirmation.Write($bytes, 0, $bytes.Length)
        } finally { $confirmation.Dispose() }
        exit 0
    }
    $lockFile = Join-Path $root 'operation.lock'
    if ([IO.File]::Exists($lockFile) -and ([IO.File]::GetAttributes($lockFile) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid lock' }
    $hold = [IO.File]::Open($lockFile, 'OpenOrCreate', 'ReadWrite', 'None')
} catch { exit 1 }

$stopMarker = Join-Path $root 'stop.flag'
$stage = Join-Path $root ([guid]::NewGuid().ToString('N'))
$result = 1
$restoreProcesses = $false
$saveLedger = -not $Recover
$ledger = @{
    schema = 1; operation = $Operation; version = $Version; context = $Context
    phase = 'checking'; attempts = 0; next_attempt_utc = $null; terminal = $false
    reason = $null; exit_code = $null; ui_launch_pending = $false; boot_id = $null
}
try {
    $null = New-Item -ItemType Directory -Path $stage
    if ([IO.File]::Exists($stopMarker)) { Remove-Item -LiteralPath $stopMarker }
    $previous = $null
    $statusPath = Join-Path $root 'status.json'
    if ([IO.File]::Exists($statusPath)) {
        if ([IO.File]::GetAttributes($statusPath) -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid status' }
        $previous = Get-Content -LiteralPath $statusPath -Raw | ConvertFrom-Json
    }
    $exe = Join-Path $PSScriptRoot 'endlessnet_client_ui.exe'
    $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
    $current = [version](@($v.FileMajorPart,$v.FileMinorPart,$v.FileBuildPart) -join '.')
    if ($Recover) {
        # A stale/foreign recovery request must not replace another ledger.
        if (-not (Test-UpdateRecoveryMatch $previous $Operation $Version $Context)) { return }
        foreach ($property in $previous.PSObject.Properties) { $ledger[$property.Name] = $property.Value }
        $saveLedger = $true
        $boot = Get-UpdateBootId
        $recovery = Get-UpdateRecoveryDecision $previous $current ([bool](Get-Process -Name msiexec -ErrorAction SilentlyContinue)) $boot
        $result = $recovery.exit_code
        if ($recovery.action -eq 'wait') { return }
        $ledger.phase = $recovery.action
        $ledger.reason = if ($recovery.action -eq 'failed') { 'interrupted' } else { $null }
        $restoreProcesses = $previous.ui_launch_pending -or $previous.reason -in 'stopProcesses','runInstaller'
        $ledger.boot_id = $boot
        return
    }
    $ledger.boot_id = Get-UpdateBootId
    $decision = Get-UpdateDecision $previous $Version $Context $current ([datetime]::UtcNow)
    $ledger.attempts = $decision.attempts
    if ($decision.action -eq 'completed') {
        $result = 0
        $ledger.phase = 'completed'
        return
    }
    if ($decision.action -ne 'install') {
        $result = $decision.exit_code
        $ledger.phase = 'failed'
        $ledger.reason = if ($decision.action -eq 'terminal' -and $previous.reason) { $previous.reason } else { $decision.action }
        $ledger.next_attempt_utc = $previous.next_attempt_utc
        $ledger.terminal = $decision.action -eq 'terminal'
        return
    }
    # A worker may have died while Windows Installer continued independently.
    # Do not start a replacement transaction while any MSI process still lives.
    if (Get-Process -Name msiexec -ErrorAction SilentlyContinue) {
        $result = 1618
        $ledger.phase = 'failed'
        $ledger.reason = 'installerBusy'
        return
    }
    $ledger.phase = 'installing'
    $ledger.reason = 'download'
    Save-Status $null
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.SslProtocols = [Security.Authentication.SslProtocols]::Tls13
    $handler.AllowAutoRedirect = $false
    $http = [Net.Http.HttpClient]::new($handler)
    try {
        $http.DefaultRequestHeaders.UserAgent.ParseAdd('EndlessNet-Updater')
        $manifest = Save-ReleaseAsset 'windows-update.json' 16384
        $proof = Save-ReleaseAsset 'windows-update.sig' 64
        $ledger.reason = 'verifyRelease'
        $ledger.terminal = $true
        $release = Read-SignedRelease $manifest $proof
        if ($release.version -cne $Version) { throw 'Release version mismatch' }
        $ledger.reason = 'download'
        $ledger.terminal = $false
        $package = Save-ReleaseAsset "EndlessNet-v$Version-windows-amd64.msi" $release.msi.size
    } finally { $http.Dispose() }
    $msi = [IO.File]::Open($package, 'Open', 'Read', 'Read')
    try {
        $ledger.reason = 'verifyPackage'
        $ledger.terminal = $true
        Assert-ReleasePackage $msi $release
        Assert-InstallerIdentity $package
        $ledger.terminal = $false
        $ledger.phase = 'awaitingConfirmation'
        $ledger.reason = 'confirmTarget'
        Save-Status $null
        $confirmationPath = Join-Path $root "confirm-$Operation"
        $wait = [Diagnostics.Stopwatch]::StartNew()
        while (-not [IO.File]::Exists($confirmationPath) -and $wait.Elapsed.TotalSeconds -lt 60) {
            Start-Sleep -Milliseconds 250
        }
        if (-not [IO.File]::Exists($confirmationPath) -or
            [IO.File]::ReadAllText($confirmationPath) -cne $Context) { throw 'Update target not confirmed' }
        Remove-Item -LiteralPath $confirmationPath
        $ledger.phase = 'installing'
        $ledger.reason = 'stopProcesses'
        $ledger.ui_launch_pending = $true
        $ledger.attempts++
        $delay = Get-UpdateRetryDelay $ledger.attempts
        if ($delay) { $ledger.next_attempt_utc = [datetime]::UtcNow.AddSeconds($delay).ToString('o') }
        Save-Status $null
        [IO.File]::WriteAllText($stopMarker, $Operation, [Text.Encoding]::ASCII)
        $restoreProcesses = $true
        $stopping = [Diagnostics.Stopwatch]::StartNew()
        while (-not (Test-AppProcessesExited) -and $stopping.Elapsed.TotalSeconds -lt 30) {
            Start-Sleep -Milliseconds 250
        }
        if (-not (Test-AppProcessesExited)) { throw 'Application processes did not exit' }
        $ledger.reason = 'runInstaller'
        Save-Status $null
        $arguments = @('/i', ('"' + $package + '"'), '/quiet', '/norestart')
        $child = Start-Process -FilePath (Join-Path ([Environment]::SystemDirectory) 'msiexec.exe') -ArgumentList $arguments -PassThru -Wait -WindowStyle Hidden
        try { $result = $child.ExitCode } finally { $child.Dispose() }
    } finally { $msi.Dispose() }
    if ($result -eq 0) {
        $v = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
        $actual = [version](@($v.FileMajorPart,$v.FileMinorPart,$v.FileBuildPart) -join '.')
        if ($actual -lt [version]$Version) { throw 'Installed version mismatch' }
    }
    if ($result -in 0,3010,1641) {
        $ledger.phase = if ($result -eq 0) { 'completed' } else { 'restart' }
        $ledger.reason = $null
        $ledger.next_attempt_utc = $null
    } else { $ledger.phase = 'failed' }
} catch {
    $result = 1
    $ledger.phase = 'failed'
    if (-not $ledger.reason) { $ledger.reason = 'state' }
} finally {
    try {
        if (Test-Path -LiteralPath $stage -PathType Container) {
            if ($ledger.phase -eq 'failed' -and $ledger.reason -in 'runInstaller','stopProcesses') {
                $delay = Get-UpdateRetryDelay $ledger.attempts
                if ($delay) { $ledger.next_attempt_utc = [datetime]::UtcNow.AddSeconds($delay).ToString('o') }
            }
            try {
                try { if ($saveLedger) { Save-Status $result } }
                finally {
                    if ($restoreProcesses) {
                        if ([IO.File]::Exists($stopMarker)) { Remove-Item -LiteralPath $stopMarker }
                        $ledger.ui_launch_pending = $true
                        try { Save-Status $result }
                        finally {
                            $launcher = Start-Process -FilePath (Join-Path $PSScriptRoot 'endlessnet_update_launcher.exe') -ArgumentList '--start' -Wait -PassThru -WindowStyle Hidden
                            try { $ledger.ui_launch_pending = $launcher.ExitCode -ne 0 }
                            finally { $launcher.Dispose() }
                            Save-Status $result
                        }
                    }
                }
            }
            finally {
                Get-ChildItem -LiteralPath $stage -File | Remove-Item -Force
                Remove-Item -LiteralPath $stage
            }
        }
    } finally { $hold.Dispose() }
}
