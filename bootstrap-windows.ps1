# =========================
# PARAMETERS (edit these)
# =========================
#
# Minimal first-run bootstrap for a BLANK, Entra-joined Windows PC.
# Ensures the prerequisites that setup-windows.ps1 assumes already exist:
#   1. winget (App Installer)      - verified, not installed (comes from the Store)
#   2. Git                          - winget-installed if missing
#   3. A Dev Drive at D:            - created as a VHDX (ReFS, trusted) if absent
#   4. This repo cloned to D:\code  - so setup-windows.ps1 is on disk to run
#   5. Windows sudo enabled         - so later runs need no "Run as administrator" window
#   6. PowerShell 7 (pwsh)          - winget-installed if missing; the other scripts
#                                     require it (ADR 0009)
#
# Apart from pwsh it installs no apps and leaves WSL alone - that's setup-windows.ps1's job.
# This is the one script that runs in Windows PowerShell 5.1, the only PowerShell a
# blank PC has. Run it once, then run .\setup-windows.ps1 from pwsh in the cloned folder.

$Config = @{
  # Dev Drive (backed by an expandable VHDX file - needs no unallocated disk space)
  DevDrive = @{
    Create      = $true
    Letter      = "D"                      # target drive letter
    Label       = "Dev"                    # volume label
    SizeGB      = 128                       # VHDX MAX size (Dev Drive min is 50 GB). Expandable -
                                            # consumes real C: space only as it fills, so a big cap
                                            # is cheap. Raise for package caches / many repos on D:.
    VhdxPath    = "C:\DevDrives\Dev.vhdx"   # backing file; re-attached at boot via a scheduled task
    FallbackNTFS = $true                    # if Dev Drive (ReFS) is unsupported, format NTFS instead
  }

  # Repo to clone once the Dev Drive exists
  Repo = @{
    Url       = "https://github.com/tsolbjor/devbox.git"
    CloneRoot = "D:\code"                   # parent dir; repo lands in <CloneRoot>\<repo name>
  }

  # Windows sudo (11 24H2+), enabled if off: forceNewWindow | disableInput | normal (inline).
  # An already-enabled mode is kept. $null = leave alone. Mirrors SudoMode in setup-windows.ps1.
  SudoMode = "forceNewWindow"
}

# =========================
# IMPLEMENTATION
# =========================

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# This file must stay pure ASCII. It runs two ways, and they disagree on
# encoding: `irm | iex` hands it over as a string, where a UTF-8 BOM survives as
# a stray U+FEFF that breaks the first command; run from disk, Windows
# PowerShell 5.1 reads a BOM-less file as Windows-1252, where the UTF-8 bytes of
# a glyph like the check mark include 0x93/0x94 - curly quotes, which PowerShell
# treats as string delimiters. ASCII reads the same either way, so the status
# glyphs are built from code points instead. (The other .ps1 files are only run
# from disk and carry a BOM.)
$OK = [string][char]0x2713   # check mark: already done
$GO = [string][char]0x2192   # arrow: taking action
$WARN = [string][char]0x26A0 # warning sign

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

# A registry value, or $null when the key or the value is missing. Not
# (Get-ItemProperty ... -ErrorAction SilentlyContinue).Name: that returns $null
# for a missing value, and StrictMode Latest throws on the property access.
function Get-RegistryValue($Path, $Name) {
  $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
  if (-not $key) { return $null }
  return $key.GetValue($Name)
}

# Pull the freshly-updated machine + user PATH into this session so a just-installed
# tool (e.g. git) resolves without opening a new terminal.
function Update-SessionPath {
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")
}

function Ensure-Winget {
  if (Test-Command "winget") {
    Write-Host "$OK winget available" -ForegroundColor Green
    return
  }
  throw "winget is not available. Install 'App Installer' from the Microsoft Store (or run 'winget' once to trigger setup), then rerun this script."
}

function Ensure-Git {
  if (Test-Command "git") {
    Write-Host "$OK Git already installed" -ForegroundColor Green
    return
  }
  Write-Host "$GO Installing Git" -ForegroundColor Cyan
  winget install --id Git.Git -e --silent --accept-package-agreements --accept-source-agreements
  if ($LASTEXITCODE -ne 0) {
    throw ("winget could not install Git (exit 0x{0:X8}). Run 'winget install --id Git.Git -e' to see why, then rerun this script." -f $LASTEXITCODE)
  }
  Update-SessionPath
  if (-not (Test-Command "git")) {
    throw "Git was installed but is still not on PATH. Open a new terminal and rerun this script."
  }
}

# pwsh 7: every script but this one starts with #Requires -Version 7.4.
function Ensure-PowerShell7 {
  if (Test-Command "pwsh") {
    Write-Host "$OK PowerShell 7 already installed" -ForegroundColor Green
    return
  }
  Write-Host "$GO Installing PowerShell 7" -ForegroundColor Cyan
  winget install --id Microsoft.PowerShell -e --silent --accept-package-agreements --accept-source-agreements
  if ($LASTEXITCODE -ne 0) {
    throw ("winget could not install PowerShell 7 (exit 0x{0:X8}). Run 'winget install --id Microsoft.PowerShell -e' to see why, then rerun this script." -f $LASTEXITCODE)
  }
  Update-SessionPath
}

# Windows' own sudo, so setup/update can later run elevated from a normal terminal.
# Only switched on when off: a mode the user picked stays. Called by its full path,
# since a scoop/gsudo `sudo` earlier on PATH takes other arguments. Not fatal: an
# older build lacks it and an organisation policy can block it.
function Ensure-Sudo {
  param([Parameter(Mandatory=$true)][string]$Mode)
  $sudoExe = Join-Path $env:SystemRoot "System32\sudo.exe"
  if (-not (Test-Path $sudoExe)) {
    Write-Host "$WARN Windows sudo not available on this build (needs Windows 11 24H2) - skipping" -ForegroundColor Yellow
    return
  }
  $key = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo"
  $current = [int](Get-RegistryValue $key "Enabled")
  if ($current -gt 0) {
    Write-Host "$OK sudo already enabled" -ForegroundColor Green
    return
  }
  Write-Host "$GO Enabling sudo ($Mode)" -ForegroundColor Cyan
  & $sudoExe config --enable $Mode | Out-Null
  $current = [int](Get-RegistryValue $key "Enabled")
  if ($current -gt 0) {
    Write-Host "$OK sudo enabled" -ForegroundColor Green
  } else {
    Write-Host "$WARN sudo could not be enabled (an organisation policy may block it)" -ForegroundColor Yellow
  }
}

# Create an expandable-VHDX-backed Dev Drive and assign it a drive letter.
# Uses diskpart (create/attach/partition) + Format-Volume -DevDrive (ReFS + trust flag).
# No Hyper-V module required.
function Ensure-DevDrive {
  param([Parameter(Mandatory=$true)]$Spec)

  if (-not $Spec.Create) { return }

  $letter = $Spec.Letter.TrimEnd(":")
  if (Test-Path "$letter`:\") {
    Write-Host "$OK Drive $letter`: already exists - skipping Dev Drive creation" -ForegroundColor Green
    # Still (re)register the boot task when the drive is ours: it may be missing,
    # and without it D: is gone after the next reboot. Registering is idempotent.
    if (Test-Path $Spec.VhdxPath) { Register-DevDriveAutoMount -VhdxPath $Spec.VhdxPath }
    return
  }

  if (Test-Path $Spec.VhdxPath) {
    Write-Host "$GO VHDX $($Spec.VhdxPath) exists but is not attached - attaching" -ForegroundColor Cyan
    Mount-DiskImage -ImagePath $Spec.VhdxPath | Out-Null
    Register-DevDriveAutoMount -VhdxPath $Spec.VhdxPath
    return
  }

  Write-Host "$GO Creating Dev Drive $letter`: ($($Spec.SizeGB) GB, VHDX at $($Spec.VhdxPath))" -ForegroundColor Cyan

  $vhdxDir = Split-Path $Spec.VhdxPath -Parent
  if (-not (Test-Path $vhdxDir)) { New-Item -ItemType Directory -Path $vhdxDir -Force | Out-Null }

  $sizeMB = [int]$Spec.SizeGB * 1024
  $diskpartScript = @"
create vdisk file="$($Spec.VhdxPath)" maximum=$sizeMB type=expandable
select vdisk file="$($Spec.VhdxPath)"
attach vdisk
convert gpt
create partition primary
assign letter=$letter
exit
"@
  $dpFile = Join-Path $env:TEMP "devbox-devdrive.txt"
  Set-Content -Path $dpFile -Value $diskpartScript -Encoding ASCII
  try {
    $out = & diskpart.exe /s $dpFile 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "diskpart failed:`n$out" }
  } finally {
    Remove-Item $dpFile -ErrorAction SilentlyContinue
  }

  Format-DevVolume -Letter $letter -Spec $Spec
  Register-DevDriveAutoMount -VhdxPath $Spec.VhdxPath
  Write-Host "$OK Dev Drive $letter`: ready" -ForegroundColor Green
}

# Format the freshly-created partition as a Dev Drive (ReFS + trust), or NTFS as fallback.
function Format-DevVolume {
  param([string]$Letter, $Spec)

  $supportsDevDrive = (Get-Command Format-Volume).Parameters.ContainsKey("DevDrive")
  if ($supportsDevDrive) {
    try {
      Format-Volume -DriveLetter $Letter -DevDrive -FileSystemLabel $Spec.Label -Confirm:$false | Out-Null
      Write-Host "$OK Formatted $Letter`: as a Dev Drive (ReFS)" -ForegroundColor Green
      return
    } catch {
      Write-Warning "Dev Drive formatting failed ($($_.Exception.Message))."
    }
  } else {
    Write-Warning "This Windows build does not support Dev Drive (requires Windows 11 22H2 build 22621.2338+)."
  }

  if ($Spec.FallbackNTFS) {
    Write-Warning "Falling back to NTFS for $Letter`:."
    Format-Volume -DriveLetter $Letter -FileSystem NTFS -NewFileSystemLabel $Spec.Label -Confirm:$false | Out-Null
    Write-Host "$OK Formatted $Letter`: as NTFS" -ForegroundColor Green
  } else {
    throw "Could not format $Letter`: as a Dev Drive and FallbackNTFS is disabled."
  }
}

# A diskpart-attached VHDX does not survive a reboot. Register a startup scheduled task
# (runs as SYSTEM) that re-attaches it so D: is present on every boot.
function Register-DevDriveAutoMount {
  param([Parameter(Mandatory=$true)][string]$VhdxPath)

  $taskName = "DevboxMountDevDrive"
  $action = New-ScheduledTaskAction -Execute "powershell.exe" `
    -Argument "-NoProfile -WindowStyle Hidden -Command `"Mount-DiskImage -ImagePath '$VhdxPath'`""
  $trigger = New-ScheduledTaskTrigger -AtStartup
  $principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger `
    -Principal $principal -Settings $settings -Force | Out-Null
  Write-Host "$OK Registered boot task '$taskName' to re-attach the Dev Drive" -ForegroundColor Green
}

function Ensure-Repo {
  param([Parameter(Mandatory=$true)]$Spec)

  if (-not (Test-Path $Spec.CloneRoot)) {
    New-Item -ItemType Directory -Path $Spec.CloneRoot -Force | Out-Null
  }

  $repoName = [System.IO.Path]::GetFileNameWithoutExtension($Spec.Url)
  $target = Join-Path $Spec.CloneRoot $repoName

  if (Test-Path (Join-Path $target ".git")) {
    Write-Host "$OK Repo already cloned at $target" -ForegroundColor Green
    return $target
  }

  Write-Host "$GO Cloning $($Spec.Url) -> $target" -ForegroundColor Cyan
  git clone $Spec.Url $target
  if ($LASTEXITCODE -ne 0) {
    throw "git clone of $($Spec.Url) failed (exit $LASTEXITCODE). Check the network or proxy, then rerun this script."
  }
  return $target
}

# ---- run ----
Assert-Admin
Ensure-Winget
Ensure-Git
Ensure-PowerShell7
if ($Config.SudoMode) { Ensure-Sudo -Mode $Config.SudoMode }
Ensure-DevDrive -Spec $Config.DevDrive
$repoPath = Ensure-Repo -Spec $Config.Repo

Write-Host ""
Write-Host "Bootstrap complete." -ForegroundColor Green
Write-Host "Next step - run the full setup from PowerShell 7 as Administrator:" -ForegroundColor Yellow
Write-Host "    pwsh" -ForegroundColor White
Write-Host "    Set-Location `"$repoPath`"" -ForegroundColor White
Write-Host "    .\setup-windows.ps1" -ForegroundColor White
