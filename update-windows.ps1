#Requires -Version 7.4
# =========================
# PARAMETERS (edit these)
# =========================

$Config = @{
  UpdateWindowsOS    = $true   # PSWindowsUpdate — installs OS updates, no auto-reboot
  UpdateDefender     = $true   # Update-MpSignature — Windows Defender definitions
  UpdateStoreApps    = $true   # trigger Microsoft Store "update all" (runs in background)
  UpdateWSL          = $true   # wsl --update — WSL kernel/runtime
  UpdatePSModules    = $false  # Update-Module — all installed PowerShell modules (slow, low payoff)
  WingetUpgradeAll   = $true   # winget upgrade --all
}

# =========================
# IMPLEMENTATION
# =========================

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# A console this process has to itself (sudo in "new window" mode, a double-click,
# Run as administrator) closes the moment the script exits, taking the summary and
# any error with it. Rerun the script inside this one and wait for a key before
# closing. In an existing terminal other processes share the console, so nothing
# changes; with no console at all (CI, a scheduled task) the count is 0.
function Test-ConsoleClosesOnExit {
  if (-not [Environment]::UserInteractive) { return $false }
  try {
    Add-Type -Namespace Devbox -Name ConsoleInfo -MemberDefinition `
      '[DllImport("kernel32.dll")] public static extern uint GetConsoleProcessList(uint[] list, uint count);'
    return [Devbox.ConsoleInfo]::GetConsoleProcessList((New-Object UInt32[] 16), 16) -eq 1
  } catch { return $false }
}

if ($PSCommandPath -and -not $env:DEVBOX_NO_PAUSE -and (Test-ConsoleClosesOnExit)) {
  $env:DEVBOX_NO_PAUSE = "1"
  $exitCode = 0
  try {
    & $PSCommandPath @args
    if ($LASTEXITCODE) { $exitCode = $LASTEXITCODE }
  } catch {
    Write-Host "`n⚠ $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
  }
  Write-Host "`nPress Enter to close this window..." -ForegroundColor Cyan -NoNewline
  [void](Read-Host)
  exit $exitCode
}

function Assert-Admin {
  $isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()
    ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  if (-not $isAdmin) {
    throw "Please run this script as Administrator."
  }
}

function Test-Command($Name) {
  return [bool](Get-Command $Name -ErrorAction SilentlyContinue)
}

function Update-WindowsOS {
  if (-not (Get-Module -ListAvailable -Name PSWindowsUpdate)) {
    Write-Host "→ Installing PSWindowsUpdate module" -ForegroundColor Cyan
    # A fresh box has no NuGet provider and an untrusted gallery, which turn into
    # prompts or hard failures. Handle them non-interactively.
    if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
      Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser | Out-Null
    }
    Install-Module -Name PSWindowsUpdate -Force -Scope CurrentUser -Confirm:$false -AllowClobber
  }
  Import-Module PSWindowsUpdate
  Write-Host "→ Installing Windows Updates" -ForegroundColor Cyan
  $results = Install-WindowsUpdate -AcceptAll -AutoReboot:$false -IgnoreReboot
  if ($results) {
    $needsReboot = $results | Where-Object { $_.RebootRequired }
    if ($needsReboot) {
      Write-Host "⚠ Updates installed — reboot required to finish." -ForegroundColor Yellow
    } else {
      Write-Host "✓ Windows Updates installed" -ForegroundColor Green
    }
  } else {
    Write-Host "✓ Windows is up to date" -ForegroundColor Green
  }
}

function Update-Defender {
  Write-Host "→ Updating Windows Defender definitions" -ForegroundColor Cyan
  Update-MpSignature
  Write-Host "✓ Defender definitions up to date" -ForegroundColor Green
}

function Update-WSL {
  Write-Host "→ Updating WSL" -ForegroundColor Cyan
  wsl --update
  Write-Host "✓ WSL up to date" -ForegroundColor Green
}

function Update-PSModules {
  Write-Host "→ Updating PowerShell modules" -ForegroundColor Cyan
  Update-Module -Force
  Write-Host "✓ PowerShell modules up to date" -ForegroundColor Green
}

function Update-StoreApps {
  Write-Host "→ Triggering Microsoft Store update scan" -ForegroundColor Cyan
  # The MDM app-management class is absent on some Windows editions/configs;
  # treat that as a graceful skip rather than a run-ending error.
  try {
    $obj = Get-CimInstance -Namespace "root\cimv2\mdm\dmmap" `
      -ClassName "MDM_EnterpriseModernAppManagement_AppManagement01" -ErrorAction Stop
  } catch {
    Write-Warning "Store update scan unavailable on this Windows edition/config. Skipping."
    return
  }
  Invoke-CimMethod -InputObject $obj -MethodName UpdateScanMethod | Out-Null
  Write-Host "✓ Store update scan triggered (updates install in background)" -ForegroundColor Green
}

function Ensure-Winget {
  if (-not (Test-Command "winget")) {
    throw "winget is not available. Install 'App Installer' from Microsoft Store, then rerun."
  }
}

# Run a native command, echoing its output live while keeping it for inspection.
# stderr merges into the stream as text, with "Continue" so no stderr line can
# stop the run.
function Invoke-NativeCaptured {
  param([Parameter(Mandatory=$true)][scriptblock]$Command)
  $ErrorActionPreference = "Continue"
  $lines = New-Object System.Collections.Generic.List[string]
  & $Command 2>&1 | ForEach-Object {
    $line = "$_"
    $lines.Add($line)
    Write-Host $line
  }
  return ,$lines.ToArray()
}

function Update-WingetAll {
  Write-Host "→ Running winget upgrade --all" -ForegroundColor Cyan
  $out = Invoke-NativeCaptured { winget upgrade --all --accept-package-agreements --accept-source-agreements }
  $exit = $LASTEXITCODE
  if ($exit -eq 0 -or $exit -eq $script:WingetNoUpgrade) {
    Write-Host "✓ winget upgrade complete" -ForegroundColor Green
    return
  }
  # Something failed. winget will not upgrade a per-user install from an elevated
  # session, and this script must run elevated — but its error text for that
  # varies by version and is localized, so it decides nothing here. Every package
  # the run tried ("(n/m) Found <name> [<id>]", the brackets survive translation)
  # that still has an upgrade pending is retried without elevation. A machine-wide
  # one that failed for another reason simply fails again; --disable-interactivity
  # keeps it from waiting on a prompt.
  $tried = @($out | ForEach-Object {
    if ($_ -match '^\(\d+/\d+\) .*\[(?<id>[^\]]+)\]') { $Matches.id }
  } | Select-Object -Unique)
  $failed = @($tried | Where-Object { Test-WingetUpgradePending $_ })
  if (-not $failed) {
    if ($tried) {
      Write-Host "✓ winget upgrade complete" -ForegroundColor Green
      return
    }
    throw ("winget upgrade --all failed (exit 0x{0:X8})" -f $exit)
  }
  # Upgraded where they are installed, as the same user, rather than moved to
  # machine scope: a second, machine-wide copy would leave a per-user one on PATH
  # in front of it, still stale.
  foreach ($p in $failed) {
    Write-Host "→ Retrying $p without elevation" -ForegroundColor Cyan
    $code = Invoke-Unelevated "winget upgrade --id $p -e --silent --disable-interactivity --accept-package-agreements --accept-source-agreements"
    if ($null -ne $code -and $code -ne 0 -and $code -ne $script:WingetNoUpgrade) {
      Write-Host ("  winget exit 0x{0:X8}" -f $code) -ForegroundColor Yellow
    }
  }
  # The exit codes above are only a hint: what is still pending is the answer.
  $left = @($failed | Where-Object { Test-WingetUpgradePending $_ })
  foreach ($p in $failed) {
    if ($left -notcontains $p) { Write-Host "✓ $p upgraded" -ForegroundColor Green }
  }
  if ($left) {
    Write-Host "⚠ $($left.Count) package(s) failed to upgrade both elevated and unelevated." -ForegroundColor Yellow
    Write-Host "  Rerun by hand to see the full error (unelevated for a per-user install):" -ForegroundColor Yellow
    foreach ($p in $left) { Write-Host "    winget upgrade --id $p -e" -ForegroundColor Yellow }
    throw "winget could not upgrade: $($left -join ', ')"
  }
  Write-Host "✓ winget upgrade complete" -ForegroundColor Green
}

# Whether winget still offers an upgrade for $Id. Read from the output, not the
# exit code: `winget list --upgrade-available --id <id> -e` exits 0 whether or not
# it matched (winget 1.30). The id is printed verbatim, so this is language-free.
function Test-WingetUpgradePending {
  param([Parameter(Mandatory=$true)][string]$Id)
  $ErrorActionPreference = "Continue"
  $text = (winget list --id $Id -e --upgrade-available --accept-source-agreements --disable-interactivity 2>&1) | Out-String
  return $text -match "(?m)(^|\s)$([regex]::Escape($Id))(\s|$)"
}

$script:WingetNoUpgrade = -1978335189   # 0x8A15002B: no applicable upgrade

# Run a command line as the current user *without* elevation: a one-off scheduled
# task with a Limited run level on that user's interactive session. winget refuses
# to touch a per-user install from an elevated session, and this script must run
# elevated. Output goes through a log file and is echoed afterwards. Returns the
# exit code, or $null when the task never started — e.g. the elevated account is
# not the one signed in (over-the-shoulder admin), so there is no session to use.
function Invoke-Unelevated {
  param([Parameter(Mandatory=$true)][string]$CommandLine)
  $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
  $name = "DevboxUnelevated-" + [guid]::NewGuid().ToString("N")
  $log = Join-Path $env:TEMP "$name.log"
  $notYetRun = 267011   # 0x41303 SCHED_S_TASK_HAS_NOT_RUN
  $running = 267009     # 0x41301 SCHED_S_TASK_RUNNING
  try {
    $action = New-ScheduledTaskAction -Execute "cmd.exe" -Argument "/d /c $CommandLine > `"$log`" 2>&1"
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
      -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
    Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $name
    $started = Get-Date
    do {
      Start-Sleep -Milliseconds 500
      $result = (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult
      if ($result -eq $notYetRun -and ((Get-Date) - $started).TotalSeconds -gt 30) { break }
    } while ($result -eq $notYetRun -or $result -eq $running)
    if (Test-Path $log) {
      Get-Content $log -Encoding UTF8 | Where-Object { $_.Trim() } | ForEach-Object { Write-Host "  $_" }
    }
    if ($result -eq $notYetRun) {
      Write-Host "⚠ Could not start a task as $user (not signed in at this console?)" -ForegroundColor Yellow
      return $null
    }
    # LastTaskResult is a UInt32; winget's codes are negative Int32s (0x8A15....)
    return [BitConverter]::ToInt32([BitConverter]::GetBytes([uint32]$result), 0)
  } catch {
    Write-Host "⚠ Could not run unelevated: $($_.Exception.Message)" -ForegroundColor Yellow
    return $null
  } finally {
    Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item $log -Force -ErrorAction SilentlyContinue
  }
}

$script:currentStep = 0
$script:totalSteps  = 0

# No Write-Progress: its bar stays up while winget writes, and when its
# output scrolls the window the bar puts back the stale text it drew over.
function Show-Progress {
  param([Parameter(Mandatory=$true)][string]$Status)
  $script:currentStep++
  Write-Host "`n[$($script:currentStep)/$($script:totalSteps)] $Status" -ForegroundColor White
}

$script:failures = @()

# Run one update step; a failure is reported and recorded, then the run continues
# to the next step instead of aborting. Mirrors update-ubuntu.sh's run_step.
function Invoke-Step {
  param(
    [Parameter(Mandatory=$true)][string]$Status,
    [Parameter(Mandatory=$true)][scriptblock]$Action
  )
  Show-Progress $Status
  try {
    & $Action
  } catch {
    Write-Warning "Step failed: $Status — $($_.Exception.Message)"
    $script:failures += $Status
  }
}

# =========================
# RUN
# =========================

Assert-Admin
Ensure-Winget

$totalSteps = 1  # always: Done
if ($Config.UpdateWindowsOS)  { $totalSteps++ }
if ($Config.UpdateDefender)   { $totalSteps++ }
if ($Config.UpdateStoreApps)  { $totalSteps++ }
if ($Config.UpdateWSL)        { $totalSteps++ }
if ($Config.UpdatePSModules)  { $totalSteps++ }
if ($Config.WingetUpgradeAll) { $totalSteps++ }
$script:totalSteps = $totalSteps

if ($Config.UpdateWindowsOS)  { Invoke-Step "Installing Windows Updates"       { Update-WindowsOS } }
if ($Config.UpdateDefender)   { Invoke-Step "Updating Defender definitions"    { Update-Defender } }
if ($Config.UpdateStoreApps)  { Invoke-Step "Triggering Microsoft Store updates" { Update-StoreApps } }
if ($Config.UpdateWSL)        { Invoke-Step "Updating WSL"                      { Update-WSL } }
if ($Config.UpdatePSModules)  { Invoke-Step "Updating PowerShell modules"      { Update-PSModules } }
if ($Config.WingetUpgradeAll) { Invoke-Step "Upgrading all winget packages"    { Update-WingetAll } }

Show-Progress "Done"
if ($script:failures.Count -gt 0) {
  Write-Host "`nCompleted with failures in $($script:failures.Count) step(s):" -ForegroundColor Yellow
  $script:failures | ForEach-Object { Write-Host "  ⚠ $_" -ForegroundColor Yellow }
  exit 1
} else {
  Write-Host "All updates complete." -ForegroundColor Green
}
