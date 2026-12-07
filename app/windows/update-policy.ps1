# Pure decision helpers. Only the SYSTEM worker reads/writes the protected ledger.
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
