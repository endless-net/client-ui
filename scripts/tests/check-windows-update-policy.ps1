$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../../app/windows/update-policy.ps1')

function Expect($Actual, $Expected) {
    if ($Actual -cne $Expected) { throw "Expected $Expected; received $Actual" }
}

# One-way MSI migration, not a legacy runtime protocol or retry-budget fallback.
$root = Join-Path ([IO.Path]::GetTempPath()) ('endlessnet-migration-unit-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($root)
try {
    $path = Join-Path $root 'status.json'
    $legacy = '{"operation":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","version":"0.19.1","exit_code":0}'
    [IO.File]::WriteAllText($path, $legacy)
    $hold = [IO.File]::Open((Join-Path $root 'operation.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $blocked = $false
    try { Invoke-UpdateStatusMigration $root ([version]'0.19.1') '2026-12-08T00:00:00Z' }
    catch [IO.IOException] { $blocked = $true }
    finally { $hold.Dispose() }
    Expect $blocked $true
    Expect ([IO.File]::ReadAllText($path)) $legacy
    Invoke-UpdateStatusMigration $root ([version]'0.19.1') '2026-12-08T00:00:00Z'
    $migrated = [IO.File]::ReadAllText($path) | ConvertFrom-Json
    Expect $migrated.schema 1
    Expect $migrated.phase 'completed'
    Expect $migrated.context ('0' * 64)
    Expect ([IO.File]::ReadAllText((Join-Path $root 'status-before-agent-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.json'))) $legacy
    $migrated.attempts = 3
    $migrated.terminal = $true
    [IO.File]::WriteAllText($path, ($migrated | ConvertTo-Json -Compress))
    $bytes = [IO.File]::ReadAllText($path)
    Invoke-UpdateStatusMigration $root ([version]'0.19.1') '2026-12-08T00:00:00Z'
    Expect ([IO.File]::ReadAllText($path)) $bytes
    $old = $legacy | ConvertFrom-Json
    $old.exit_code = 3010
    Expect (Convert-PreAgentUpdateStatus $old ([version]'0.19.1') '2026-12-08T00:00:00Z').phase 'restart'
    $old.exit_code = 1603
    Expect (Convert-PreAgentUpdateStatus $old ([version]'0.18.2') '2026-12-08T00:00:00Z').phase 'failed'
    $old.exit_code = 0
    Expect (Convert-PreAgentUpdateStatus $old ([version]'0.18.2') '2026-12-08T00:00:00Z').phase 'failed'
    $old.operation = '../untrusted'
    $rejected = $false
    try { $null = Convert-PreAgentUpdateStatus $old ([version]'0.19.1') '2026-12-08T00:00:00Z' }
    catch { $rejected = $true }
    Expect $rejected $true
} finally {
    # Only the exact unique fixture files in this newly created temp directory.
    foreach ($file in [IO.Directory]::GetFiles($root)) { [IO.File]::Delete($file) }
    [IO.Directory]::Delete($root)
}

$now = [datetime]::Parse('2026-12-07T10:00:00Z').ToUniversalTime()
$context = 'a' * 64
$previous = @{
    schema = 1; version = '0.2.0'; context = $context; attempts = 0
    terminal = $false; next_attempt_utc = $null
}
$decision = Get-UpdateDecision $null '0.2.0' $context ([version]'0.1.0') $now
Expect $decision.action 'install'
Expect $decision.attempts 0

# A restarted agent/worker consumes the saved budget, not an in-memory counter.
foreach ($attempt in 1,2) {
    $previous.attempts = $attempt
    $delay = Get-UpdateRetryDelay $attempt
    Expect $delay (@(300,900)[$attempt - 1])
    $previous.next_attempt_utc = $now.AddSeconds($delay).ToString('o')
    $decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.1.0') $now.AddSeconds($delay - 1)
    Expect $decision.action 'defer'
    $decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.1.0') $now.AddSeconds($delay)
    Expect $decision.action 'install'
    Expect $decision.attempts $attempt
}
$previous.attempts = 3
$decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.1.0') $now.AddDays(1)
Expect $decision.action 'terminal'
Expect $decision.attempts 3

# A successful but unobserved MSI is reconciled before considering retry budget.
$decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.2.0') $now
Expect $decision.action 'completed'
Expect $decision.exit_code 0
$decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.3.0') $now
Expect $decision.action 'completed'

# Invalid proof/product is terminal even before an MSI has been attempted.
$previous.attempts = 0
$previous.terminal = $true
$decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.1.0') $now
Expect $decision.action 'terminal'
$decision = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' ('b' * 64) ([version]'0.1.0') $now
Expect $decision.action 'install'
Expect $decision.attempts 0
$decision = Get-UpdateDecision ([pscustomobject]$previous) '0.3.0' $context ([version]'0.1.0') $now
Expect $decision.action 'install'

# Corrupt state fails closed; arbitrary retry values do not widen the budget.
$previous.operation = 'a' * 32
$previous.attempts = 3
$previous.terminal = $false
$previous.exit_code = $null
$previous.phase = 'installing'
$previous.boot_id = 'boot-before'
Expect (Test-UpdateRecoveryMatch $previous ('a' * 32) '0.2.0' $context) $true
Expect (Test-UpdateRecoveryMatch $previous ('c' * 32) '0.2.0' $context) $false
Expect (Test-UpdateRecoveryMatch $previous ('a' * 32) '0.3.0' $context) $false
Expect (Test-UpdateRecoveryMatch $previous ('a' * 32) '0.2.0' ('b' * 64)) $false
$recovery = Get-UpdateRecoveryDecision $previous ([version]'0.2.0') $true 'boot-after'
Expect $recovery.action 'wait'
$recovery = Get-UpdateRecoveryDecision $previous ([version]'0.2.0') $false 'boot-after'
Expect $recovery.action 'completed'
Expect $recovery.exit_code 0
$recovery = Get-UpdateRecoveryDecision $previous ([version]'0.1.0') $false 'boot-after'
Expect $recovery.action 'failed'
Expect $recovery.exit_code 1
Expect $previous.attempts 3
Expect (Get-UpdateDecision $previous '0.2.0' $context ([version]'0.1.0') $now.AddDays(1)).action 'terminal'
$previous.phase = 'restart'
$previous.exit_code = 3010
Expect (Get-UpdateRecoveryDecision $previous ([version]'0.2.0') $false 'boot-before').action 'restart'
Expect (Get-UpdateRecoveryDecision $previous ([version]'0.2.0') $false 'boot-after').action 'completed'

$previous.attempts = -1
try {
    $null = Get-UpdateDecision ([pscustomobject]$previous) '0.2.0' $context ([version]'0.1.0') $now
} catch { exit 0 }
throw 'Invalid retry ledger accepted'
