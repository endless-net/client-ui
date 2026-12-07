# Pure decision helpers. Only the SYSTEM worker reads/writes the protected ledger.
function Convert-PreAgentUpdateStatus($Previous, [version]$Installed, [string]$BootId) {
    if ($Previous -and $Previous.PSObject.Properties['schema']) {
        if ($Previous.schema -ne 1) { throw 'Unknown update state schema' }
        return $null
    }
    if (-not $Previous -or @($Previous.PSObject.Properties).Count -ne 3 -or
        $Previous.operation -cnotmatch '^[0-9a-f]{32}$' -or
        $Previous.version -cnotmatch '^0\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,4})$' -or
        ($Previous.exit_code -isnot [int] -and $Previous.exit_code -isnot [long])) {
        throw 'Invalid pre-agent update state'
    }
    $code = [int]$Previous.exit_code
    $phase = 'failed'
    if ($code -in 3010,1641) { $phase = 'restart' }
    elseif ($code -eq 0 -and $Installed -ge [version]$Previous.version) { $phase = 'completed' }
    elseif ($code -eq 0) { $code = 1 }
    return @{
        schema = 1; operation = $Previous.operation; version = $Previous.version
        # A migration receipt is never the authority/context for a new MSI.
        context = ('0' * 64); phase = $phase; attempts = 0; next_attempt_utc = $null
        terminal = $false; reason = $(if ($phase -eq 'failed') { 'migratedOutcome' } else { $null })
        exit_code = $code; ui_launch_pending = $false; boot_id = $BootId
    }
}

function Invoke-UpdateStatusMigration([string]$Root, [version]$Installed, [string]$BootId) {
    $parent = [IO.DirectoryInfo]::new($Root)
    while ($parent) {
        if (-not $parent.Exists -or ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid migration directory' }
        $parent = $parent.Parent
    }
    $lockPath = Join-Path $Root 'operation.lock'
    if ([IO.File]::Exists($lockPath) -and ([IO.File]::GetAttributes($lockPath) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid migration lock' }
    $hold = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        $path = Join-Path $Root 'status.json'
        if (-not [IO.File]::Exists($path)) { return }
        if (([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) -or
            ([IO.FileInfo]::new($path)).Length -gt 65536) { throw 'Invalid migration status' }
        $previous = [IO.File]::ReadAllText($path) | ConvertFrom-Json
        $ledger = Convert-PreAgentUpdateStatus $previous $Installed $BootId
        if (-not $ledger) { return }
        $pending = Join-Path $Root ('migration-' + [guid]::NewGuid().ToString('N') + '.json')
        $archive = Join-Path $Root ('status-before-agent-' + $previous.operation + '.json')
        try {
            [IO.File]::WriteAllText($pending, ($ledger | ConvertTo-Json -Compress), [Text.Encoding]::UTF8)
            [IO.File]::Replace($pending, $path, $archive)
        } finally { if ([IO.File]::Exists($pending)) { [IO.File]::Delete($pending) } }
    } finally { $hold.Dispose() }
}

function Get-UpdateBootId {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    return $os.LastBootUpTime.ToUniversalTime().ToString('o', [Globalization.CultureInfo]::InvariantCulture)
}

function Get-UpdateRecoveryDecision($Previous, [version]$Installed, [bool]$InstallerActive, [string]$BootId) {
    if ($InstallerActive) { return @{ action = 'wait'; exit_code = $Previous.exit_code } }
    if ($Installed -ge [version]$Previous.version) {
        if ($Previous.phase -eq 'restart' -and $Previous.boot_id -ceq $BootId) {
            return @{ action = 'restart'; exit_code = [int]$Previous.exit_code }
        }
        return @{ action = 'completed'; exit_code = 0 }
    }
    return @{ action = 'failed'; exit_code = 1 }
}

function Test-UpdateRecoveryMatch($Previous, [string]$Operation, [string]$Version, [string]$Context) {
    return $Previous -and $Previous.schema -eq 1 -and $Previous.operation -ceq $Operation -and
        $Previous.version -ceq $Version -and $Previous.context -ceq $Context
}

function Get-UpdateRetryDelay([int]$Attempts) {
    if ($Attempts -eq 1) { return 300 }
    if ($Attempts -eq 2) { return 900 }
    return 0
}

function Get-UpdateDecision($Previous, [string]$Version, [string]$Context, [version]$Installed, [datetime]$Now) {
    if ([version]$Version -le $Installed) {
        return @{ action = 'completed'; attempts = 0; exit_code = 0 }
    }
    $attempts = 0
    if ($Previous -and ($Previous.schema -ne 1 -or
        ($Previous.attempts -isnot [int] -and $Previous.attempts -isnot [long]) -or
        $Previous.context -cnotmatch '^[0-9a-f]{64}$' -or
        $Previous.version -cnotmatch '^0\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,4})$')) {
        throw 'Invalid retry ledger'
    }
    if ($Previous -and $Previous.schema -eq 1 -and $Previous.version -ceq $Version -and $Previous.context -ceq $Context) {
        $attempts = [int]$Previous.attempts
        if ($attempts -lt 0 -or $attempts -gt 3) { throw 'Invalid retry ledger' }
        if ($Previous.terminal -or $attempts -ge 3) {
            return @{ action = 'terminal'; attempts = $attempts; exit_code = 1 }
        }
        if ($Previous.next_attempt_utc) {
            $next = [datetime]::Parse($Previous.next_attempt_utc, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
            if ($Now.ToUniversalTime() -lt $next.ToUniversalTime()) {
                return @{ action = 'defer'; attempts = $attempts; exit_code = 1237 }
            }
        }
    }
    return @{ action = 'install'; attempts = $attempts; exit_code = $null }
}
