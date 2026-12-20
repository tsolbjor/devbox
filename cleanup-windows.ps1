#Requires -Version 7.4
# Frees space on C: without touching what an app needs to run: caches the Dev
# Drive relocation left behind and superseded Windows components, which come
# back by themselves or are not needed. Each item shows its size and asks first.
# What cannot come back is opt-in: -RecycleBin, and -TempFiles (apps keep
# recovery files in %TEMP% too).
#
# -Compact shrinks the disk images WSL and Rancher Desktop keep their files in.
# An ext4.vhdx grows as the distro writes and never shrinks by itself, so space
# freed inside WSL (cleanup-ubuntu.sh, docker prune) only reaches C: through
# this. It shuts WSL down. -CompactDevDrive does the same for the Dev Drive's
# VHDX, which means detaching D: for the duration.
#
# Run as Administrator: diskpart, DISM and the Recycle Bin of every user need it.

param(
  [switch]$Yes,               # answer yes to every prompt
  [switch]$DryRun,            # list sizes, delete nothing
  [switch]$Compact,           # shut down WSL, compact every WSL distro's disk image
  [switch]$CompactDevDrive,   # detach the Dev Drive, compact its VHDX, attach it again
  [switch]$RecycleBin,        # also empty the Recycle Bin: deleted files are gone for good
  [switch]$TempFiles          # also delete old files in %TEMP% and C:\Windows\Temp
)

# =========================
# PARAMETERS (edit these)
# =========================

$Config = @{
  StalePackageCaches = $true   # npm/NuGet caches on C: that DevDrivePackageCaches in setup-windows.ps1 replaced
  # Not recoverable, so off unless set here or passed as -TempFiles / -RecycleBin.
  TempFiles          = $false  # files in %TEMP% and C:\Windows\Temp untouched for TempOlderThanDays
  TempOlderThanDays  = 7
  RecycleBin         = $false  # empty the Recycle Bin
  ComponentStore     = $true   # DISM /StartComponentCleanup: superseded Windows components
  MinSizeMB          = 100     # skip items smaller than this
  DevDriveLetter     = "D"     # keep in step with bootstrap-windows.ps1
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
    & $PSCommandPath @PSBoundParameters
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

$script:failures = @()

function Format-Size([double]$Bytes) {
  if ($Bytes -ge 1GB) { return "{0:N1} GB" -f ($Bytes / 1GB) }
  return "{0:N0} MB" -f ($Bytes / 1MB)
}

function Get-PathSize {
  param([string[]]$Path)
  $files = foreach ($p in $Path) {
    if (Test-Path -LiteralPath $p) {
      Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue
    }
  }
  return Get-TotalLength $files
}

# Not Measure-Object: on empty input under strict mode its result has no Sum.
function Get-TotalLength($Files) {
  [double]$sum = 0
  foreach ($f in $Files) { $sum += $f.Length }
  return $sum
}

# Defaults to NO, and never blocks without a console: a scripted run without
# -Yes lists and skips rather than hangs.
function Confirm-Step([string]$Prompt = "Delete?") {
  if ($DryRun) { return $false }
  if ($Yes) { return $true }
  if (-not [Environment]::UserInteractive -or [Console]::IsInputRedirected) {
    Write-Host "  ⚠ no console to prompt on and -Yes not given — skipping" -ForegroundColor Yellow
    return $false
  }
  $reply = Read-Host "  $Prompt [y/N]"
  return $reply -match '^[yY]$'
}

# One cleanup item: show its size and what it costs, ask, act. $Bytes = $null
# when the size cannot be known up front (DISM).
function Invoke-CleanupItem {
  param(
    [Parameter(Mandatory=$true)][string]$Label,
    [AllowNull()]$Bytes,
    [Parameter(Mandatory=$true)][string]$Note,
    [Parameter(Mandatory=$true)][scriptblock]$Action
  )
  if ($null -ne $Bytes -and $Bytes -lt $Config.MinSizeMB * 1MB) {
    Write-Host "✓ ${Label}: $(Format-Size $Bytes), nothing worth clearing" -ForegroundColor Green
    return
  }
  $size = if ($null -eq $Bytes) { "size known only after the run" } else { Format-Size $Bytes }
  Write-Host "→ ${Label}: $size" -ForegroundColor Cyan
  Write-Host "  $Note"
  if (-not (Confirm-Step)) { return }
  try {
    & $Action
    Write-Host "  ✓ cleared" -ForegroundColor Green
  } catch {
    Write-Warning "$Label failed — $($_.Exception.Message)"
    $script:failures += $Label
  }
}

# The default location of a cache is stale only once its environment variable
# points somewhere else: then nothing reads or writes it any more.
function Test-Relocated([string]$EnvVar, [string]$DefaultPath) {
  $value = [Environment]::GetEnvironmentVariable($EnvVar, "User")
  return $value -and ($value.TrimEnd('\') -ne $DefaultPath.TrimEnd('\'))
}

function Clear-StalePackageCaches {
  # Only caches. Not %USERPROFILE%\.nuget as a whole: its plugins\ holds
  # credential providers (Azure Artifacts), which are installed, not cached.
  $stale = @(
    @{ Var = "npm_config_cache";         Path = "$env:LOCALAPPDATA\npm-cache";          What = "npm cache" },
    @{ Var = "NUGET_PACKAGES";           Path = "$env:USERPROFILE\.nuget\packages";     What = "NuGet packages" },
    @{ Var = "NUGET_HTTP_CACHE_PATH";    Path = "$env:LOCALAPPDATA\NuGet\v3-cache";     What = "NuGet HTTP cache" },
    @{ Var = "NUGET_PLUGINS_CACHE_PATH"; Path = "$env:LOCALAPPDATA\NuGet\plugins-cache"; What = "NuGet plugins cache" }
  )
  foreach ($c in $stale) {
    if (-not (Test-Path -LiteralPath $c.Path)) { continue }
    if (-not (Test-Relocated $c.Var $c.Path)) {
      Write-Host "✓ $($c.What) at $($c.Path) is in use ($($c.Var) not relocated) — kept" -ForegroundColor Green
      continue
    }
    $path = $c.Path
    Invoke-CleanupItem -Label "Old $($c.What) ($path)" -Bytes (Get-PathSize $path) `
      -Note "Unused: $($c.Var) points to $([Environment]::GetEnvironmentVariable($c.Var, 'User'))." `
      -Action { Remove-Item -LiteralPath $path -Recurse -Force }.GetNewClosure()
  }
}

function Clear-OldTempFiles {
  $cutoff = (Get-Date).AddDays(-$Config.TempOlderThanDays)
  foreach ($dir in @($env:TEMP, "$env:SystemRoot\Temp")) {
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    $files = @(Get-ChildItem -LiteralPath $dir -Recurse -Force -File -ErrorAction SilentlyContinue |
      Where-Object { $_.LastWriteTime -lt $cutoff })
    $bytes = Get-TotalLength $files
    Invoke-CleanupItem -Label "Temp files older than $($Config.TempOlderThanDays) days in $dir" -Bytes $bytes `
      -Note "Not recoverable. Mostly leftovers, but apps keep recovery files here too; files in use are skipped." `
      -Action {
        foreach ($f in $files) { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction SilentlyContinue }
      }.GetNewClosure()
  }
}

function Clear-RecycleBinItem {
  $bytes = Get-PathSize "$env:SystemDrive\`$Recycle.Bin"
  Invoke-CleanupItem -Label "Recycle Bin (all users)" -Bytes $bytes `
    -Note "Not recoverable: files someone deleted, gone for good once emptied." `
    -Action { Clear-RecycleBin -DriveLetter $env:SystemDrive.TrimEnd(':') -Force }
}

function Clear-ComponentStore {
  # Without /ResetBase: installed updates stay uninstallable.
  Invoke-CleanupItem -Label "Windows component store (WinSxS)" -Bytes $null `
    -Note "Superseded component versions. Takes several minutes; installed updates stay uninstallable." `
    -Action {
      Dism.exe /Online /Cleanup-Image /StartComponentCleanup
      if ($LASTEXITCODE -ne 0) { throw "DISM exited with $LASTEXITCODE" }
    }
}

function Show-HibernationFile {
  # Listed through its folder: Get-Item opens the file, which can be refused
  # unelevated.
  $hiber = Get-ChildItem -LiteralPath "$env:SystemDrive\" -Force -Filter hiberfil.sys -ErrorAction SilentlyContinue
  if (-not $hiber -or $hiber.Length -lt $Config.MinSizeMB * 1MB) { return }
  # Reported, not changed: it also turns off Fast Startup and hibernate, which is
  # a power decision, not cleanup.
  Write-Host "⚠ hiberfil.sys: $(Format-Size $hiber.Length). Not changed here." -ForegroundColor Yellow
  Write-Host "  powercfg /h /type reduced  keeps Fast Startup, drops hibernate, shrinks it"
  Write-Host "  powercfg /h off            removes it, with Fast Startup and hibernate"
}

# diskpart is the route that works on every edition: Optimize-VHD needs the
# Hyper-V module, which Windows Home lacks and Pro has only with Hyper-V enabled.
function Invoke-CompactVhdx([string]$Path) {
  $before = (Get-Item -LiteralPath $Path).Length
  $script = Join-Path $env:TEMP "devbox-compact.txt"
  @"
select vdisk file="$Path"
attach vdisk readonly
compact vdisk
detach vdisk
"@ | Set-Content -LiteralPath $script -Encoding ASCII
  $out = diskpart /s $script
  $code = $LASTEXITCODE
  Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue
  if ($code -ne 0) {
    $out | ForEach-Object { Write-Host "    $_" }
    throw "diskpart exited with $code"
  }
  $after = (Get-Item -LiteralPath $Path).Length
  Write-Host "  ✓ $(Format-Size $before) → $(Format-Size $after) (freed $(Format-Size ($before - $after)))" -ForegroundColor Green
}

# Every registered WSL distro, Rancher Desktop's two included, from the registry
# wsl.exe itself reads. BasePath may carry a \\?\ prefix.
function Get-WslDiskImage {
  $lxss = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss"
  if (-not (Test-Path $lxss)) { return }
  foreach ($key in Get-ChildItem $lxss) {
    $p = Get-ItemProperty $key.PSPath
    if (-not ($p.PSObject.Properties.Name -contains "BasePath")) { continue }
    $file = if ($p.PSObject.Properties.Name -contains "VhdFileName") { $p.VhdFileName } else { "ext4.vhdx" }
    $path = Join-Path ($p.BasePath -replace '^\\\\\?\\', '') $file
    if (Test-Path -LiteralPath $path) {
      [pscustomobject]@{ Name = $p.DistributionName; Path = $path }
    }
  }
}

function Invoke-CompactWsl {
  $images = @(Get-WslDiskImage)
  if ($images.Count -eq 0) {
    Write-Host "✓ No WSL disk images found" -ForegroundColor Green
    return
  }
  foreach ($i in $images) {
    Write-Host "  $($i.Name): $(Format-Size (Get-Item -LiteralPath $i.Path).Length)  $($i.Path)"
  }
  Write-Host "→ Compacting shuts down every WSL distro and Rancher Desktop. Save your work in them first." -ForegroundColor Cyan
  if (-not (Confirm-Step "Shut down WSL and compact?")) { return }

  # Rancher Desktop restarts its distro when WSL stops under it, so quit it first.
  # rdctl is on PATH only in a shell started after Rancher Desktop's install; the
  # machine-wide install (setup's) and the per-user one keep it in these places.
  if (Get-Process "Rancher Desktop" -ErrorAction SilentlyContinue) {
    $rdctlCmd = Get-Command rdctl -ErrorAction SilentlyContinue
    $rdctl = if ($rdctlCmd) { $rdctlCmd.Source } else {
      @(
        (Join-Path $env:ProgramFiles "Rancher Desktop\resources\resources\win32\bin\rdctl.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Rancher Desktop\resources\resources\win32\bin\rdctl.exe")
      ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    }
    if (-not $rdctl) {
      Write-Warning "Rancher Desktop is running and rdctl was not found — quit Rancher Desktop, then rerun with -Compact. Skipping compaction."
      $script:failures += "Compact WSL (Rancher Desktop running)"
      return
    }
    Write-Host "→ Quitting Rancher Desktop" -ForegroundColor Cyan
    & $rdctl shutdown | Out-Null
  }
  wsl.exe --shutdown
  if ($LASTEXITCODE -ne 0) { throw "wsl --shutdown exited with $LASTEXITCODE" }

  foreach ($i in $images) {
    Write-Host "→ Compacting $($i.Name)" -ForegroundColor Cyan
    try {
      Invoke-CompactVhdx $i.Path
    } catch {
      Write-Warning "Compacting $($i.Name) failed — $($_.Exception.Message)"
      $script:failures += "Compact $($i.Name)"
    }
  }
}

function Invoke-CompactDevDrive {
  $letter = $Config.DevDriveLetter
  $partition = Get-Partition -DriveLetter $letter -ErrorAction SilentlyContinue
  if (-not $partition) {
    Write-Host "✓ No $letter`: drive — nothing to compact" -ForegroundColor Green
    return
  }
  $disk = $partition | Get-Disk
  if ($disk.BusType -ne "File Backed Virtual") {
    Write-Host "✓ $letter`: is not a VHDX-backed Dev Drive — nothing to compact" -ForegroundColor Green
    return
  }
  $path = $disk.Location
  $vol = Get-Volume -DriveLetter $letter
  Write-Host "→ Dev Drive $letter`: holds $(Format-Size ($vol.Size - $vol.SizeRemaining)); its VHDX is $(Format-Size (Get-Item -LiteralPath $path).Length)" -ForegroundColor Cyan
  Write-Host "  $letter`: is detached while it compacts: close editors, terminals and builds using it."
  if (-not (Confirm-Step "Detach $letter`: and compact?")) { return }

  # Tell the VHDX which blocks the file system no longer uses, so compact can drop them.
  Optimize-Volume -DriveLetter $letter -ReTrim -ErrorAction SilentlyContinue | Out-Null
  # Run from D:\code\devbox, this script's own working directory would hold the volume.
  Push-Location $env:USERPROFILE
  try {
    Dismount-DiskImage -ImagePath $path | Out-Null
    try {
      Invoke-CompactVhdx $path
    } catch {
      Write-Warning "Compacting the Dev Drive failed — $($_.Exception.Message)"
      $script:failures += "Compact Dev Drive"
    } finally {
      Mount-DiskImage -ImagePath $path | Out-Null
    }
  } finally {
    # Back to D:, or left in the profile folder when D: did not come back.
    Pop-Location -ErrorAction SilentlyContinue
  }
  if (Test-Path "$letter`:\") {
    Write-Host "  ✓ $letter`: attached again" -ForegroundColor Green
  } else {
    Write-Warning "$path is attached but has no $letter`: — assign it in Disk Management."
    $script:failures += "Dev Drive letter"
  }
}

# =========================
# RUN
# =========================

# A dry run only reads, so it runs unelevated too (it then measures your own
# Recycle Bin only).
if (-not $DryRun) { Assert-Admin }
$freeBefore = (Get-PSDrive $env:SystemDrive.TrimEnd(':')).Free
if ($DryRun) { Write-Host "Dry run: nothing is deleted." -ForegroundColor White }

Write-Host "`nCaches and temporary files" -ForegroundColor White
if ($Config.StalePackageCaches)    { Clear-StalePackageCaches }
if ($TempFiles -or $Config.TempFiles)   { Clear-OldTempFiles }
else { Write-Host "✓ Temp files: not checked (add -TempFiles; deleting them cannot be undone)" -ForegroundColor Green }
if ($RecycleBin -or $Config.RecycleBin) { Clear-RecycleBinItem }
else { Write-Host "✓ Recycle Bin: not checked (add -RecycleBin; emptying it cannot be undone)" -ForegroundColor Green }
if ($Config.ComponentStore)        { Clear-ComponentStore }
Show-HibernationFile

Write-Host "`nDisk images" -ForegroundColor White
if ($Compact) {
  Invoke-CompactWsl
} else {
  foreach ($i in @(Get-WslDiskImage)) {
    Write-Host "  $($i.Name): $(Format-Size (Get-Item -LiteralPath $i.Path).Length)"
  }
  Write-Host "  Not compacted. Clear space inside WSL first (bash cleanup-ubuntu.sh --docker), then rerun with -Compact."
}
if ($CompactDevDrive) { Invoke-CompactDevDrive }

$freeAfter = (Get-PSDrive $env:SystemDrive.TrimEnd(':')).Free
Write-Host "`n$env:SystemDrive has $(Format-Size $freeAfter) free (was $(Format-Size $freeBefore))." -ForegroundColor White

if ($script:failures.Count -gt 0) {
  Write-Host "Completed with failures:" -ForegroundColor Yellow
  $script:failures | ForEach-Object { Write-Host "  ⚠ $_" -ForegroundColor Yellow }
  exit 1
}
