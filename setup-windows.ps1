#Requires -Version 7.4
# =========================
# PARAMETERS (edit these)
# =========================

$Config = @{
  # Apps
  InstallPowerShell7     = $true   # pwsh — gets the Starship / PSReadLine / mise profile blocks
  InstallVSCode          = $true
  InstallRancherDesktop  = $true
  InstallGit             = $true
  InstallPowerToys       = $true
  Install1Password       = $true   # 1Password desktop app — also unlocks `op` (CliTools) and, via op.exe, WSL

  # Git for Windows global config (applied after Git is installed)
  GitConfig = @{
    Configure       = $true
    # Identity. $null = keep what git already has, else detect it the way
    # setup-ubuntu.sh does: email from the Entra UPN (whoami /upn), name from the
    # Windows logon display name. Set a value to force it.
    UserName        = $null
    UserEmail       = $null
    AutoCRLF        = "true"   # Windows: convert LF→CRLF on checkout (opposite of WSL's "input")
    DefaultBranch   = "main"
    PullRebase      = "false"
    AutoSetupRemote = "true"
    UseDelta        = $true    # core.pager + interactive.diffFilter, matching ensure_delta on Ubuntu
  }
  Install7Zip            = $true
  # Language toolchains live in WSL; the host is the terminal, GUI apps and the
  # Azure CLIs (ADR 0021). These stay available for someone who builds on the
  # host, but are off by default. Turning one off never uninstalls it: the audit
  # lists an existing install as an extra, with the uninstall command.
  InstallNode            = $false  # host Node via fnm (per-project versions; see Ensure-Node)
  NodeMajorVersion       = 26      # fnm default — keep in step with NODE_MAJOR_VERSION in setup-ubuntu.sh
  NpmGlobalPrefix        = $null   # npm -g target shared by every Node version; $null = %APPDATA%\npm
  MigrateLegacyNode      = "ask"   # ask | yes | no — move off the Node MSI / nvm-windows (see Ensure-Node)
  InstallAzureFunctionsCoreTools = $false  # `func` CLI via winget (self-updates on `winget upgrade`)
  InstallAspire          = $false  # `aspire` CLI via winget (Microsoft.Aspire). Self-contained binary —
                                   # a .NET SDK is only needed to build/run an AppHost, not to install it.

  # Agentic CLIs. All are native builds (Codex's winget package is the Rust
  # binary, not the npm JS wrapper), so none carries a Node dependency. They
  # differ in how they stay current: Claude Code comes from Anthropic's own
  # installer and updates itself in the background (see Ensure-ClaudeCode), so it
  # stays outside winget; Codex has no self-updater and rides
  # `winget upgrade --all` in update-windows.ps1 like every other app.
  InstallClaudeCode      = $true   # `claude` — native install, self-updating
  InstallCodex           = $true   # `codex`  — OpenAI.Codex
  # OpenCode (opencode.ai) — a provider-agnostic agent CLI. It has no winget
  # package, and its npm package is a wrapper whose postinstall picks the binary
  # (npm skips postinstall scripts it was not told to allow), so Ensure-OpenCode
  # fetches the native build itself into ~/.opencode/bin, where opencode.ai's own
  # installer puts it. update-windows.ps1 refreshes it (Update-OpenCode).
  InstallOpenCode        = $true   # `opencode`
  # T3 Code (t3.codes) — a desktop GUI over those agent CLIs. winget's package is
  # the desktop app, and like Codex it stays current through `winget upgrade --all`.
  # A T3 CLI background service sharing its home is removed (Remove-T3CliService).
  # For code in WSL, select the distro in the app (Settings → Sharing & access):
  # the app runs its own server there, and setup-ubuntu.sh installs no `t3` on WSL.
  InstallT3Code          = $true   # T3Tools.T3Code

  # Starship — cross-shell prompt engine; configures the pwsh 7 profile
  Starship = @{
    Configure = $true
    Preset    = "nerd-font-symbols"   # `starship preset --list`; "" keeps starship's built-in default
  }

  # PowerShell experience — fzf + PSFzf (Ctrl+T / Ctrl+R) and PSReadLine predictive IntelliSense
  ConfigurePwshExtras = $true

  # Report the current directory as the shell's title, so terminals that label a
  # tab with it (Windows Terminal, VS Code) show the directory instead of the
  # profile name. Rides on Starship's pre-command hook, so it needs Starship above.
  ShowCwdInTabTitle = $true

  # Per-folder environment via mise: a trusted mise.toml's [env] above a client's
  # repos sets that client's KUBECONFIG and AZURE_CONFIG_DIR on entering the folder
  # and drops them on leaving it. Same tool and file format as the WSL shell
  # (ADR 0014). Its profile block wraps Starship's prompt, so it is written after
  # the Starship line. See docs/windows.md.
  InstallMise = $true

  # Modern CLI tools — the Windows half of what setup-ubuntu.sh installs, so a
  # pwsh shell on the host has the same basics as the WSL one. Listed here rather
  # than as individual Install* switches because they are all plain binaries that
  # work the moment they are on PATH; zoxide and eza are deliberately absent, as
  # both need a managed profile block to be useful.
  # EDITOR/VISUAL (user env) and git core.editor. Git for Windows' installer writes
  # its own core.editor into the system config, which outranks the env vars — hence
  # the global git key too. $null leaves all three alone.
  Editor = "micro"

  CliTools = @(
    "BurntSushi.ripgrep.MSVC",   # rg
    "sharkdp.bat",               # bat
    "sharkdp.fd",                # fd
    "jqlang.jq",                 # jq
    "MikeFarah.yq",              # yq — jq for YAML/TOML/XML
    "SecretsOPerationS.SOPS",    # sops — encrypted secrets files (age / Azure Key Vault / KMS)
    "AgileBits.1Password.CLI",   # op — 1Password CLI; also the one WSL calls (op.exe) for desktop-app unlock
    "dandavison.delta",          # git-delta — wired into git by GitConfig.UseDelta
    "JesseDuffield.lazygit",     # lazygit
    "charmbracelet.glow",        # glow — rendered markdown in the terminal
    "sxyazi.yazi",               # yazi — file manager; YAZI_FILE_ONE points it at Git's file.exe
    "zyedidia.micro",            # micro — terminal editor with familiar keys
    "GitHub.cli"                 # gh
  )

  # Fonts (winget IDs). The Nerd Font is installed from its release zip, not winget
  # (see NerdFont below). Cascadia Code has no winget package.
  Fonts = @(
    "NERD-Fonts.JetBrainsMono"
  )

  # The Nerd Font the Starship preset's glyphs need. Installed from its release
  # zip rather than winget. Select it in your terminal's font settings (Windows
  # Terminal: Settings → Defaults → Appearance → Font face).
  NerdFont = @{
    PackageId      = "NERD-Fonts.JetBrainsMono"
    DownloadUrl    = "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/JetBrainsMono.zip"
    ArchiveFilter  = "JetBrainsMonoNerdFontMono-*.ttf"
    # Family names Nerd Fonts v3 may register the Mono variant under on Windows;
    # "JetBrainsMono NFM" is the usual one.
    FaceCandidates = @(
      "JetBrainsMono NFM",
      "JetBrainsMono Nerd Font Mono",
      "JetBrainsMono Nerd Font",
      "JetBrainsMono NF"
    )
  }

  # Cloud and Kubernetes CLIs (remove any you don't need; add Amazon.AWSCLI /
  # Google.CloudSDK if multi-cloud). Azd provisions and deploys an Aspire AppHost;
  # kubelogin is the Entra ID credential plugin kubectl shells out to — an
  # Entra-integrated AKS cluster writes `exec: kubelogin` into the kubeconfig, so
  # kubectl alone cannot log in. kubectl and helm come with Rancher Desktop; the
  # rest match the Kubernetes tools setup-ubuntu.sh installs.
  CloudCLIs = @(
    "Microsoft.AzureCLI",
    "Microsoft.Azd",
    "Microsoft.Azure.Kubelogin",
    "Derailed.k9s",              # k9s — cluster TUI
    "ahmetb.kubectx",            # kubectx — switch context
    "ahmetb.kubens",             # kubens — switch namespace
    "stern.stern"                # stern — multi-pod log tailing
  )

  # Azure CLI settings that make a per-folder AZURE_CONFIG_DIR (mise.toml [env])
  # practical. Applied only when Microsoft.AzureCLI / Microsoft.Azd are installed above.
  AzureCli = @{
    SharedExtensionDir = $true   # AZURE_EXTENSION_DIR = %USERPROFILE%\.azure\cliextensions (az's default
                                 # location): az otherwise keeps extensions inside each config dir
    AzdUseAzCliAuth    = $true   # azd signs in through az (auth.useAzCliAuth), so it follows the
                                 # folder's AZURE_CONFIG_DIR instead of keeping a login of its own
  }

  # Windows Terminal — ships with Windows 11; nothing is installed. These keys are
  # merged one by one into its settings.json (every other setting is kept), and
  # only once it has been launched and written that file. $null leaves a key as
  # it is. ADR 0026.
  WindowsTerminal = @{
    Configure         = $true
    DefaultProfileWsl = $true            # new tabs open the UbuntuDistroName profile (defaultProfile)
    PwshProfile       = "PowerShell"     # pwsh 7's generated profile, by name: pinned in the new-tab menu after
                                         # the WSL one (newTabMenu; the rest follow). $null leaves the menu alone
    StartupTabs       = $true            # a new window opens the WSL and the PwshProfile tab, WSL focused (startupActions)
    PruneStaleWslProfiles = $true        # delete WSL profiles whose distro is gone (Rancher Desktop re-registers
                                         # its distros under new IDs, and every old profile stays in the menu)
    HideOtherProfiles = $false           # hide every profile but the WSL and PwshProfile ones from the menu
                                         # ("hidden": true; they keep working, unhide one in Settings)
    # profiles.defaults, so every profile gets them:
    FontFace          = $null            # $null = the first registered NerdFont.FaceCandidates face
    FontSize          = 12
    ColorScheme       = "One Half Dark"  # one of Windows Terminal's built-in schemes
    CursorShape       = "bar"            # bar | vintage | underscore | filledBox | emptyBox | doubleUnderscore
    BellStyle         = "none"           # none | audible | visual | window | taskbar | all
    HistorySize       = 30000            # scrollback lines
  }

  # WSL / Ubuntu
  EnsureWSL              = $true
  WslDefaultVersion      = 2
  UbuntuDistroName       = "Ubuntu"   # e.g. "Ubuntu", "Ubuntu-22.04", "Ubuntu-24.04"

  # WSL VM settings, merged key by key into ~/.wslconfig on the Windows side: keys
  # not listed here, and lines you added yourself, are kept. A $null value leaves
  # that key as it is in the file, except memory/processors, which auto-detect.
  # ADR 0019.
  WslConfig = @{
    memory          = $null   # e.g. "8GB", or $null = 75% of system RAM
    processors      = $null   # e.g. 4,   or $null = every logical processor, written out
    swap            = "8GB"   # e.g. 0 (disable), "4GB"; room for a big build next to Rancher Desktop
    networkingMode  = "mirrored"  # "mirrored" requires Windows 11 22H2+ / WSL 2.0; use "nat" for older systems
    localhostForwarding = $null   # Ignored by WSL when networkingMode=mirrored; set only for NAT mode
    # [experimental] autoMemoryReclaim: hand the VM's page cache back to Windows when
    # idle. "dropcache" is the safe mode; "gradual" has broken Docker in the VM.
    autoMemoryReclaim = "dropcache"   # "dropcache", "gradual", "disabled", or $null
  }

  # Rancher Desktop engine + Kubernetes settings. No memory/CPU here: on Windows
  # Rancher Desktop runs as WSL distros inside the one WSL VM, which WslConfig
  # above sizes — its own virtualMachine.memoryInGB / numberCPUs apply only on
  # macOS and Linux (rdctl on Windows does not even offer them).
  RancherDesktopConfig = @{
    Configure         = $true
    containerEngine   = "moby"  # "moby" for Docker-compatible CLI
    # Kubernetes on a first start only: written as Rancher Desktop's "defaults"
    # deployment profile (HKCU\Software\Policies\Rancher Desktop\Defaults), which
    # it reads only while it has no settings.json yet (first run, factory reset).
    # k3s holds memory all day; turn it on when a project needs a local cluster.
    kubernetesDefault = $false
    # $null = yours to toggle (Preferences → Kubernetes, or rdctl set
    # --kubernetes.enabled=true); $true / $false = enforced on every run.
    kubernetesEnabled = $null
  }

  # Windows system settings
  EnableLongPaths        = $true   # removes 260-char path limit
  EnableOpenSSHAgent     = $true   # Windows' OpenSSH agent, for Windows-side git. It does not reach into WSL, which runs its own (ADR 0022)
  ExcludeWslFromDefender = $true   # excludes WSL vhdx from real-time scanning
  SudoMode               = "forceNewWindow"  # enable Windows sudo (24H2+) if off: forceNewWindow | disableInput |
                                             # normal (inline). An already-enabled mode is kept. $null = leave alone

  # VS Code extensions installed on Windows (not inside containers)
  VSCodeExtensions = @(
    "ms-vscode-remote.remote-wsl",
    "ms-vscode-remote.remote-containers",
    "ms-azuretools.vscode-docker"
  )

  # Relocate Windows-host package caches onto the Dev Drive (created by
  # bootstrap-windows.ps1). Keeping caches on the trusted ReFS Dev Drive is
  # Microsoft's recommended layout — faster restores, skipped from AV scanning.
  # Sets per-user environment variables; only affects host tooling (npm/nuget on
  # Windows). WSL/.NET-in-Linux caches live in the Linux filesystem, untouched.
  DevDrivePackageCaches = @{
    Configure = $true
    Root      = "D:\packages"   # must be on the Dev Drive for the perf/trust benefit
    Npm       = $true           # npm_config_cache
    NuGet     = $true           # NUGET_PACKAGES + http/plugins caches
  }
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

# wsl.exe emits UTF-16LE by default; in Windows PowerShell 5.1 that leaves embedded
# null bytes in captured output, so string matches (e.g. `-contains "Ubuntu"`) silently
# fail. Forcing UTF-8 makes wsl output parse cleanly. (WSL 0.64+; harmless if ignored.)
$env:WSL_UTF8 = 1

function Get-SystemResources {
  $cs = Get-CimInstance Win32_ComputerSystem
  return @{
    TotalRAMGB   = [Math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
    LogicalCPUs  = [int]$cs.NumberOfLogicalProcessors
  }
}

# 75% of RAM, every logical processor. WSL's own default is also all processors,
# but writing the number out keeps .wslconfig readable and lets the audit check it.
# LogicalCPUs comes from Win32_ComputerSystem, already summed across sockets
# (Win32_Processor would return one row per socket).
function Get-WslAllocation {
  param($TotalRAMGB, $LogicalCPUs)
  $memGB = [Math]::Max(2, [Math]::Floor($TotalRAMGB * 0.75))
  $cpus  = [Math]::Max(1, [int]$LogicalCPUs)
  return @{ MemoryGB = $memGB; CPUs = $cpus }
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

# A registry value, or $null when the key or the value is missing. Not
# (Get-ItemProperty ... -ErrorAction SilentlyContinue).Name: that returns $null
# for a missing value, and StrictMode Latest throws on the property access.
function Get-RegistryValue($Path, $Name) {
  $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
  if (-not $key) { return $null }
  return $key.GetValue($Name)
}

function Ensure-Winget {
  if (-not (Test-Command "winget")) {
    throw "winget is not available. Install 'App Installer' from Microsoft Store (or ensure winget is present), then rerun."
  }
}

function Install-WingetPackage {
  param(
    [Parameter(Mandatory=$true)][string]$Id
  )
  # -e: without it --id is a substring match, so "Microsoft.PowerShell" would
  # report installed on a machine that only has Microsoft.PowerShell.Preview.
  $list = winget list --id $Id -e --accept-source-agreements 2>$null | Out-String
  if ($list -match [regex]::Escape($Id)) {
    Write-Host "✓ Already installed: $Id" -ForegroundColor Green
    return
  }

  Write-Host "→ Installing: $Id" -ForegroundColor Cyan
  winget install --id $Id -e --silent --accept-package-agreements --accept-source-agreements
  # A portable (zip) package defaults to user scope, which winget refuses from an
  # elevated session — and this script always runs elevated. Machine scope puts it
  # under Program Files\WinGet with its link on the machine PATH, which the
  # elevated `winget upgrade --all` in update-windows.ps1 can then keep current.
  if ($LASTEXITCODE -eq $script:WingetUserScopeFromAdmin) {
    Write-Host "→ Retrying $Id machine-wide (user-scope install is refused when elevated)" -ForegroundColor Cyan
    winget install --id $Id -e --scope machine --silent --accept-package-agreements --accept-source-agreements
  }
  # $ErrorActionPreference = "Stop" does not reach a native command's exit code,
  # so a failed install would otherwise scroll past unnoticed. Recorded and
  # summarised at the end rather than thrown: one bad package should not stop
  # the rest of the machine being set up.
  $code = $LASTEXITCODE
  if ($code -in $script:WingetOkExitCodes) { return }
  $hex = '0x{0:X8}' -f $code
  Write-Warning "winget install $Id failed (exit $hex)"
  $script:FailedInstalls += "$Id ($hex)"
}

# 0 = installed; the others mean the package is already there, which a
# versionless `winget list` can miss (e.g. a newer version installed outside winget).
$script:WingetOkExitCodes = @(
  0,
  -1978335189,   # 0x8A15002B  no applicable update / already current
  -1978335135    # 0x8A150061  package already installed
)
$script:FailedInstalls = @()

# Lists the failed winget installs and returns the exit code the run ends with
# (1 if any failed). Every exit after the app installs goes through this, so
# no early exit (the WSL reboot pass) can hide a failure.
function Complete-FailedInstallsReport {
  if ($script:FailedInstalls.Count -eq 0) { return 0 }
  Write-Host "`n$($script:FailedInstalls.Count) install(s) failed:" -ForegroundColor Yellow
  $script:FailedInstalls | ForEach-Object { Write-Host "  ⚠ $_" -ForegroundColor Yellow }
  Write-Host "Rerun setup to retry; for a winget id, 'winget install --id <id> -e' shows the full error." -ForegroundColor Yellow
  return 1
}
# 0x8A15007D: "not permitted from an administrator context on packages installed
# within the user scope" — seen with AgileBits.1Password.CLI, a portable package
$script:WingetUserScopeFromAdmin = -1978335107

function Get-InstalledFontFamilies {
  $fontFamilies = [System.Collections.Generic.List[string]]::new()

  try {
    Add-Type -AssemblyName System.Drawing -ErrorAction Stop
    foreach ($family in (New-Object System.Drawing.Text.InstalledFontCollection).Families) {
      if ($family.Name) {
        [void]$fontFamilies.Add($family.Name)
      }
    }
  } catch {
    Write-Warning "Could not enumerate installed fonts via System.Drawing. Falling back to the Windows font registry."
  }

  foreach ($fontKeyPath in @(
    "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts",
    "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts"
  )) {
    if (-not (Test-Path $fontKeyPath)) { continue }

    try {
      $fontKey = Get-ItemProperty -Path $fontKeyPath
      foreach ($prop in $fontKey.PSObject.Properties) {
        if ($prop.Name -in @("PSPath", "PSParentPath", "PSChildName", "PSDrive", "PSProvider")) {
          continue
        }

        $familyName = ($prop.Name -replace '\s*\(.+\)$', '').Trim()
        if ($familyName) {
          [void]$fontFamilies.Add($familyName)
        }
      }
    } catch {
      Write-Warning "Could not read registered fonts from $fontKeyPath."
    }
  }

  return $fontFamilies | Select-Object -Unique
}

function Ensure-FontPackageRegistered {
  param(
    [Parameter(Mandatory=$true)][string]$PackageId,
    [Parameter(Mandatory=$true)][string[]]$FontFaces,
    [int]$MaxAttempts = 5,
    [int]$RetryDelaySeconds = 2
  )

  Install-WingetPackage -Id $PackageId

  for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    $installedFonts = Get-InstalledFontFamilies
    $matchedFace = $FontFaces | Where-Object { $installedFonts -contains $_ } | Select-Object -First 1
    if ($matchedFace) {
      Write-Host "✓ Font registered: $matchedFace" -ForegroundColor Green
      return $matchedFace
    }

    if ($attempt -lt $MaxAttempts) {
      Write-Host "→ Waiting for font registration: $PackageId (attempt $attempt/$MaxAttempts)" -ForegroundColor Cyan
      Start-Sleep -Seconds $RetryDelaySeconds
    }
  }

  Write-Warning "Installed '$PackageId', but Windows did not register any expected font family: $($FontFaces -join ', ')."
  Write-Warning "A sign out or reboot may still be required before apps can use the new font."
  return $null
}

function Wait-ForFontRegistration {
  param(
    [Parameter(Mandatory=$true)][string[]]$FontFaces,
    [int]$MaxAttempts = 10,
    [int]$RetryDelaySeconds = 2,
    [string]$StatusLabel = "fonts"
  )

  for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    $installedFonts = Get-InstalledFontFamilies
    $matchedFace = $FontFaces | Where-Object { $installedFonts -contains $_ } | Select-Object -First 1
    if ($matchedFace) {
      Write-Host "✓ Font registered: $matchedFace" -ForegroundColor Green
      return $matchedFace
    }

    if ($attempt -lt $MaxAttempts) {
      Write-Host "→ Waiting for font registration: $StatusLabel (attempt $attempt/$MaxAttempts)" -ForegroundColor Cyan
      Start-Sleep -Seconds $RetryDelaySeconds
    }
  }

  return $null
}

function Install-NerdFontArchive {
  param(
    [Parameter(Mandatory=$true)][string]$PackageId,
    [Parameter(Mandatory=$true)][string]$DownloadUrl,
    [Parameter(Mandatory=$true)][string[]]$FontFaces,
    [string]$ArchiveFilter = "*"
  )

  $matchedFace = Wait-ForFontRegistration -FontFaces $FontFaces -MaxAttempts 1 -StatusLabel $PackageId
  if ($matchedFace) {
    return $matchedFace
  }

  $tempRoot = Join-Path $env:TEMP "devbox-fonts"
  $packageDir = Join-Path $tempRoot ($PackageId -replace '[^A-Za-z0-9._-]', '_')
  $zipName = Split-Path $DownloadUrl -Leaf
  $zipPath = Join-Path $packageDir $zipName
  $extractDir = Join-Path $packageDir "expanded"
  $installDir = Join-Path $packageDir "install"

  if (-not (Test-Path $packageDir)) {
    New-Item -ItemType Directory -Path $packageDir -Force | Out-Null
  }

  Write-Host "→ Downloading font archive: $DownloadUrl" -ForegroundColor Cyan
  Invoke-WebRequest -Uri $DownloadUrl -OutFile $zipPath

  if (Test-Path $extractDir) {
    Remove-Item -Path $extractDir -Recurse -Force
  }
  if (Test-Path $installDir) {
    Remove-Item -Path $installDir -Recurse -Force
  }
  Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force

  $fontFiles = Get-ChildItem -Path $extractDir -Recurse -Include *.ttf,*.otf -File |
    Where-Object {
      $_.Name -notmatch 'Windows Compatible' -and
      $_.Name -like $ArchiveFilter
    }

  if (-not $fontFiles) {
    throw "No font files matching '$ArchiveFilter' found in downloaded archive: $DownloadUrl"
  }

  New-Item -ItemType Directory -Path $installDir -Force | Out-Null
  foreach ($fontFile in $fontFiles) {
    Copy-Item -Path $fontFile.FullName -Destination (Join-Path $installDir $fontFile.Name) -Force
  }

  $fontsFolder = (New-Object -ComObject Shell.Application).Namespace(0x14)
  if (-not $fontsFolder) {
    throw "Could not access the Windows Fonts shell folder."
  }
  $installFolder = (New-Object -ComObject Shell.Application).Namespace($installDir)
  if (-not $installFolder) {
    throw "Could not access the staged font folder: $installDir"
  }

  Write-Host "→ Installing $($fontFiles.Count) font files matching '$ArchiveFilter'" -ForegroundColor Cyan
  $fontsFolder.CopyHere($installFolder.Items(), 0x10)
  Start-Sleep -Seconds 2

  $matchedFace = Wait-ForFontRegistration -FontFaces $FontFaces -StatusLabel $PackageId
  if ($matchedFace) {
    return $matchedFace
  }

  Write-Warning "Installed font files for '$PackageId', but Windows did not register any expected font family: $($FontFaces -join ', ')."
  Write-Warning "A sign out or reboot may still be required before apps can use the new font."
  return $null
}

function Ensure-WindowsOptionalFeatureEnabled {
  param(
    [Parameter(Mandatory=$true)][string]$FeatureName
  )
  # Not Get-/Enable-WindowsOptionalFeature: under elevated pwsh 7 the Dism
  # module can fail with "Class not registered" (it loads Windows PowerShell's
  # DISM API COM classes). CIM reads the state on either PowerShell, and
  # dism.exe changes it. InstallState 1 = Enabled.
  $feature = Get-CimInstance Win32_OptionalFeature -Filter "Name='$FeatureName'"
  if ($feature -and $feature.InstallState -eq 1) {
    Write-Host "✓ Feature enabled: $FeatureName" -ForegroundColor Green
    return $false
  }
  Write-Host "→ Enabling feature: $FeatureName" -ForegroundColor Cyan
  dism.exe /Online /Enable-Feature /FeatureName:$FeatureName /All /NoRestart | Out-Null
  # 3010 = enabled, restart required.
  if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 3010) {
    throw "dism.exe /Enable-Feature $FeatureName failed (exit $LASTEXITCODE)"
  }
  return $true
}

function Ensure-WSL {
  param(
    [Parameter(Mandatory=$true)][string]$DistroName,
    [Parameter(Mandatory=$true)][int]$DefaultVersion
  )

  $restartNeeded = $false

  $restartNeeded = (Ensure-WindowsOptionalFeatureEnabled "Microsoft-Windows-Subsystem-Linux") -or $restartNeeded
  $restartNeeded = (Ensure-WindowsOptionalFeatureEnabled "VirtualMachinePlatform") -or $restartNeeded

  # Ensure WSL command is available
  if (-not (Test-Command "wsl")) {
    Write-Host "→ Installing WSL..." -ForegroundColor Cyan
    wsl --install | Out-Null
    $restartNeeded = $true
  }

  # Set default WSL version. wsl --set-default-version stores it here, and
  # wsl --status prints it in UTF-16, so read the value instead of parsing that.
  $lxss = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss" -ErrorAction SilentlyContinue
  if ($lxss -and $lxss.PSObject.Properties['DefaultVersion'] -and $lxss.DefaultVersion -eq $DefaultVersion) {
    Write-Host "✓ WSL default version is $DefaultVersion" -ForegroundColor Green
  } else {
    Write-Host "→ Setting WSL default version to $DefaultVersion" -ForegroundColor Cyan
    wsl --set-default-version $DefaultVersion | Out-Null
    if ($LASTEXITCODE -ne 0) {
      Write-Warning "wsl --set-default-version $DefaultVersion failed (exit $LASTEXITCODE) — rerun after the reboot"
    }
  }

  # Ensure distro is installed
  $distros = (wsl -l -q 2>$null) | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne "" }
  if ($distros -contains $DistroName) {
    Write-Host "✓ Distro installed: $DistroName" -ForegroundColor Green
  } else {
    Write-Host "→ Installing distro: $DistroName" -ForegroundColor Cyan
    # --no-launch: without it the distro starts at once and asks for a UNIX user
    # name, a prompt the Out-Null below hides, so a first run looked hung. The
    # user is created on first launch instead (see the pass notes below).
    # wsl --install may still require a reboot depending on state.
    wsl --install -d $DistroName --no-launch | Out-Null
    if ($LASTEXITCODE -ne 0) {
      $script:FailedInstalls += "WSL distro $DistroName (wsl --install exit $LASTEXITCODE)"
    }
    $restartNeeded = $true
  }

  if ($restartNeeded) {
    Write-Host ""
    Write-Warning "WSL features / distro install require a reboot before setup can continue."
    Write-Host @"

  This is a multi-pass setup on a fresh machine:
    PASS 1 (done)  Enabled WSL features / started distro install.
    -> REBOOT NOW, then rerun this script (PASS 2).
    PASS 2         Finishes distro install + Rancher / Defender config.
                   (App config steps warn-and-skip until each app has launched once.)
    THEN           Launch Ubuntu once to create your UNIX user, then inside WSL run:
                     bash setup-ubuntu.sh
                   Git name/email auto-detect from the Windows (Entra) user. To override:
                     export GIT_NAME="Your Name"; export GIT_EMAIL="your@email.com"
"@ -ForegroundColor Yellow
    # The app installs ran before this pass ends, so their failures must not be
    # reported as a successful first pass.
    exit (Complete-FailedInstallsReport)
  }

  Write-Host "✓ WSL looks ready." -ForegroundColor Green
}

function Ensure-WSLConfigFile {
  param(
    [Parameter(Mandatory=$true)]$WslConfig
  )

  $path = Join-Path $env:USERPROFILE ".wslconfig"
  $isMirroredNetworking = $WslConfig.networkingMode -eq "mirrored"

  # Section, key, value — only the keys setup manages. Everything else in the
  # file (keys setup doesn't know, the user's own lines, comments) is kept.
  $desired = @()
  if ($WslConfig.memory) { $desired += , @("wsl2", "memory", "$($WslConfig.memory)") }
  if ($WslConfig.processors) { $desired += , @("wsl2", "processors", "$($WslConfig.processors)") }
  if ($null -ne $WslConfig.swap) { $desired += , @("wsl2", "swap", "$($WslConfig.swap)") }
  if ($WslConfig.networkingMode) { $desired += , @("wsl2", "networkingMode", "$($WslConfig.networkingMode)") }
  if ($isMirroredNetworking -and $null -ne $WslConfig.localhostForwarding) {
    Write-Warning "Skipping localhostForwarding because WSL ignores it when networkingMode=mirrored."
  } elseif ($null -ne $WslConfig.localhostForwarding) {
    $val = if ($WslConfig.localhostForwarding) { "true" } else { "false" }
    $desired += , @("wsl2", "localhostForwarding", $val)
  }
  if ($WslConfig.autoMemoryReclaim) {
    $desired += , @("experimental", "autoMemoryReclaim", "$($WslConfig.autoMemoryReclaim)")
  }

  $current = ""
  if (Test-Path $path) { $current = [IO.File]::ReadAllText($path) }
  $lines = [System.Collections.Generic.List[string]]::new()
  if ($current) {
    $split = $current -split "\r?\n"
    # A trailing line break leaves one empty element behind; it is not a line.
    $count = if ($split[-1] -eq "") { $split.Count - 1 } else { $split.Count }
    for ($i = 0; $i -lt $count; $i++) { $lines.Add($split[$i]) }
  }
  foreach ($d in $desired) { Set-IniValue -Lines $lines -Section $d[0] -Key $d[1] -Value $d[2] }
  $desiredText = ($lines -join "`r`n") + "`r`n"

  if ($current -ne $desiredText) {
    Write-Host "→ Writing $path" -ForegroundColor Cyan
    # Exactly $desiredText: Set-Content would append another line break, so the file
    # never compared equal and was rewritten on every run, and 5.1 adds a BOM.
    [IO.File]::WriteAllText($path, $desiredText, [Text.UTF8Encoding]::new($false))
    Write-Host "✓ Updated .wslconfig (run: wsl --shutdown to apply without reboot)." -ForegroundColor Green
  } else {
    Write-Host "✓ .wslconfig already matches desired settings." -ForegroundColor Green
  }
}

# Sets Key=Value in [Section] of INI-style lines, in place, keeping every other
# line — the Windows counterpart of setup-ubuntu.sh's ini_set. Keys match
# case-insensitively (WSL reads them that way); a missing key goes after the last
# non-blank line of its section, a missing section at the end of the file.
function Set-IniValue {
  param(
    # Not Mandatory: that rejects an empty list, which is what a missing file gives.
    [AllowEmptyCollection()][System.Collections.Generic.List[string]]$Lines,
    [Parameter(Mandatory=$true)][string]$Section,
    [Parameter(Mandatory=$true)][string]$Key,
    [Parameter(Mandatory=$true)][string]$Value
  )
  $headerRe = '^\s*\[\s*' + [regex]::Escape($Section) + '\s*\]\s*$'
  $header = -1
  for ($i = 0; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i] -match $headerRe) { $header = $i; break }
  }
  if ($header -lt 0) {
    if ($Lines.Count -gt 0 -and $Lines[$Lines.Count - 1].Trim()) { $Lines.Add("") }
    $Lines.Add("[$Section]")
    $Lines.Add("$Key=$Value")
    return
  }
  $end = $Lines.Count
  for ($i = $header + 1; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i] -match '^\s*\[') { $end = $i; break }
  }
  $keyRe = '^\s*' + [regex]::Escape($Key) + '\s*='
  for ($i = $header + 1; $i -lt $end; $i++) {
    if ($Lines[$i] -match $keyRe) { $Lines[$i] = "$Key=$Value"; return }
  }
  $at = $end
  while ($at -gt $header + 1 -and -not $Lines[$at - 1].Trim()) { $at-- }
  $Lines.Insert($at, "$Key=$Value")
}

function Ensure-StarshipPowerShell {
  param([string]$Preset)

  Install-WingetPackage -Id "Starship.Starship"

  # Refresh PATH so `starship` is callable in this session after a fresh install
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")

  # Apply a preset once — never clobber an existing starship.toml the user may have edited
  if ($Preset) {
    $cfgDir  = Join-Path $env:USERPROFILE ".config"
    $cfgPath = Join-Path $cfgDir "starship.toml"
    if (Test-Path $cfgPath) {
      Write-Host "✓ starship.toml already present: $cfgPath" -ForegroundColor Green
    } elseif (Test-Command "starship") {
      if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null }
      Write-Host "→ Applying starship preset '$Preset': $cfgPath" -ForegroundColor Cyan
      starship preset $Preset -o $cfgPath
      Write-Host "✓ starship preset applied." -ForegroundColor Green
    } else {
      Write-Warning "starship not on PATH yet — open a new terminal and run: starship preset $Preset -o `"$cfgPath`""
    }
  }

  # A guarded managed block: the bare init line that earlier runs appended broke
  # every new shell once starship was missing (stack review B13). That line is
  # swapped for the block where it stands, because the mise block has to stay
  # below it: mise wraps the prompt function Starship defines.
  $snippet = @'
# --- devbox: starship ---
if (Get-Command starship -ErrorAction SilentlyContinue) {
  Invoke-Expression (&starship init powershell)
}
# --- end devbox block ---
'@
  $legacyLine = [regex]'(?m)^[ \t]*Invoke-Expression \(&starship init powershell\)[ \t]*\r?$'

  foreach ($t in Get-PowerShellProfileTargets) {
    $content = if (Test-Path $t.Profile) { Get-Content $t.Profile -Raw } else { "" }
    $managed = $content -match '(?m)^# --- devbox: starship'
    if (-not $managed -and $legacyLine.IsMatch($content)) {
      Write-Host "→ Replacing the unguarded Starship line with a managed block in: $($t.Profile)" -ForegroundColor Cyan
      $updated = $legacyLine.Replace($content, { param($m) $snippet.Trim() }, 1)
      Set-Content -Path $t.Profile -Value $updated.TrimEnd() -Encoding UTF8
      Write-Host "✓ starship configured in: $($t.Profile)" -ForegroundColor Green
      continue
    }
    if (-not $managed -and $content -match 'starship(\.exe)?[''"]?\s+init') {
      Write-Host "✓ starship initialised by your own line in: $($t.Profile)" -ForegroundColor Green
      continue
    }
    Set-ManagedProfileBlock -Path $t.Profile -Marker "starship" -Snippet $snippet -Label "starship"
  }
}

function Ensure-PSGalleryModule {
  param(
    [Parameter(Mandatory=$true)][string]$Name,
    [string]$MinimumVersion
  )
  $present = Get-Module -ListAvailable -Name $Name |
    Where-Object { -not $MinimumVersion -or $_.Version -ge [version]$MinimumVersion }
  if ($present) {
    Write-Host "✓ PowerShell module present: $Name" -ForegroundColor Green
    return
  }
  Write-Host "→ Installing PowerShell module: $Name" -ForegroundColor Cyan
  # A fresh profile may lack the NuGet provider Install-Module needs.
  if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
    Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser | Out-Null
  }
  $params = @{ Name = $Name; Force = $true; Scope = "CurrentUser"; AllowClobber = $true; Confirm = $false }
  if ($MinimumVersion) { $params.MinimumVersion = $MinimumVersion }
  Install-Module @params
}

function Set-ManagedProfileBlock {
  param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string]$Marker,   # text after "devbox: " in the opening comment
    [Parameter(Mandatory=$true)][string]$Snippet,
    [Parameter(Mandatory=$true)][string]$Label
  )
  # Rewrites the block in place rather than only appending when absent: profiles
  # written by an earlier run already carry the marker, so an append-only check
  # silently strands them on the old block whenever this snippet changes.
  $dir = Split-Path $Path
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

  $block = $Snippet.Trim()
  $content = if (Test-Path $Path) { Get-Content $Path -Raw } else { "" }
  $pattern = "(?ms)^# --- devbox: $([regex]::Escape($Marker)).*?^# --- end devbox block ---"

  if ($content -match $pattern) {
    if ($Matches[0].Trim() -eq $block) {
      Write-Host "✓ $Label block already current in: $Path" -ForegroundColor Green
      return
    }
    Write-Host "→ Updating $Label block in: $Path" -ForegroundColor Cyan
    # MatchEvaluator, not a replacement string — the snippet contains $ and \ that
    # -replace would treat as capture-group references.
    $updated = [regex]::Replace($content, $pattern, { param($m) $block })
    Set-Content -Path $Path -Value $updated.TrimEnd() -Encoding UTF8
  } else {
    Write-Host "→ Adding $Label block to: $Path" -ForegroundColor Cyan
    Add-Content -Path $Path -Value "`r`n$block" -Encoding UTF8
  }
  Write-Host "✓ $Label configured in: $Path" -ForegroundColor Green
}

# pwsh 7's profile only (ADR 0027). Blocks an earlier run wrote into the Windows
# PowerShell 5.1 profile stay where they are; setup no longer maintains them.
function Get-PowerShellProfileTargets {
  $docs = [Environment]::GetFolderPath("MyDocuments")
  @(
    @{ Profile = Join-Path $docs "PowerShell\Microsoft.PowerShell_profile.ps1"; Exe = "pwsh" }
  )
}

function Ensure-PowerShellExperience {
  Install-WingetPackage -Id "junegunn.fzf"
  # ListView prediction needs PSReadLine 2.2+ (pwsh 7.4 ships 2.3); PSFzf needs fzf.
  Ensure-PSGalleryModule -Name "PSReadLine" -MinimumVersion "2.3.4"
  Ensure-PSGalleryModule -Name "PSFzf"

  $snippet = @'

# --- devbox: PSReadLine predictions + PSFzf (managed block) ---
Set-PSReadLineOption -PredictionSource HistoryAndPlugin -PredictionViewStyle ListView
# PSReadLine's defaults lean on DarkGray and dim ANSI, which all but vanish on
# the OneHalfDark background — script parameters and their arguments worst of
# all. Re-map the syntax tokens onto the OneHalfDark palette. Scoped in & { }
# so $e stays out of the session.
& {
  $e = "`e"
  $colors = @{
    Command   = "$e[38;2;97;175;239m"    # #61afef blue   — cmdlets, scripts, .\foo.ps1
    Parameter = "$e[38;2;86;182;194m"    # #56b6c2 cyan   — -Switch names
    Variable  = "$e[38;2;224;108;117m"   # #e06c75 red
    String    = "$e[38;2;152;195;121m"   # #98c379 green
    Number    = "$e[38;2;209;154;102m"   # #d19a66 orange
    Type      = "$e[38;2;229;192;123m"   # #e5c07b yellow
    Keyword   = "$e[38;2;198;120;221m"   # #c678dd magenta
    Operator  = "$e[38;2;171;178;191m"   # #abb2bf foreground
    Member    = "$e[38;2;220;223;228m"   # #dcdfe4 bright foreground
    Default   = "$e[38;2;220;223;228m"   # bare arguments, paths
    Comment   = "$e[38;2;127;132;142m"   # #7f848e — deliberately quiet
    InlinePrediction = "$e[38;2;92;99;112m"   # #5c6370 — dimmer than any real token
  }
  Set-PSReadLineOption -Colors $colors
}
# PSFzf takes 1-2 s to import (far more cold, when Documents is OneDrive-backed),
# so Ctrl+T / Ctrl+R import it on first press; Set-PsFzfOption then rebinds both
# chords to PSFzf's own handlers. The presence check is a folder test, not
# Get-Module -ListAvailable, which reads every module manifest on PSModulePath.
if ($env:PSModulePath -split [IO.Path]::PathSeparator |
    Where-Object { $_ -and (Test-Path (Join-Path $_ 'PSFzf')) }) {
  Set-PSReadLineKeyHandler -Chord 'Ctrl+t' -BriefDescription 'PSFzf provider (loads PSFzf)' -ScriptBlock {
    Import-Module PSFzf -Global
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
    Invoke-FzfPsReadlineHandlerProvider
  }
  Set-PSReadLineKeyHandler -Chord 'Ctrl+r' -BriefDescription 'PSFzf history (loads PSFzf)' -ScriptBlock {
    Import-Module PSFzf -Global
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
    Invoke-FzfPsReadlineHandlerHistory
  }
}
# --- end devbox block ---
'@

  foreach ($t in Get-PowerShellProfileTargets) {
    Set-ManagedProfileBlock -Path $t.Profile -Marker "PSReadLine predictions" `
      -Snippet $snippet -Label "PSReadLine/PSFzf"
  }
}

# settings.json of every Windows Terminal install that has written one: the Store
# package, Preview, and the unpackaged (winget/zip) build. Shared with the audit,
# which copies it.
function Get-WindowsTerminalSettingsPaths {
  @(
    (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"),
    (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"),
    (Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\settings.json")
  ) | Where-Object { Test-Path $_ }
}

# Sets $Obj.<a>.<b>... = $Value, creating the objects on the way. Returns $true
# when it changed something. Strict mode throws on reading a missing property of
# a PSCustomObject, hence PSObject.Properties throughout.
function Set-JsonPathValue {
  param($Obj, [string[]]$Path, $Value)
  $node = $Obj
  for ($i = 0; $i -lt $Path.Count - 1; $i++) {
    $p = $node.PSObject.Properties[$Path[$i]]
    if (-not $p -or $null -eq $p.Value) {
      $node | Add-Member -NotePropertyName $Path[$i] -NotePropertyValue ([PSCustomObject]@{}) -Force
      $p = $node.PSObject.Properties[$Path[$i]]
    }
    $node = $p.Value
  }
  $leaf = $node.PSObject.Properties[$Path[-1]]
  if ($leaf -and "$($leaf.Value)" -ceq "$Value") { return $false }
  # In place when the key exists: Add-Member -Force would move it to the end.
  if ($leaf) { $leaf.Value = $Value }
  else { $node | Add-Member -NotePropertyName $Path[-1] -NotePropertyValue $Value }
  return $true
}

# The WSL profiles in a Windows Terminal profiles.list whose distro is no longer
# registered. Two generators write them:
#   - WSL itself ("source": "Microsoft.WSL") writes a fragment per distro, named
#     by the profile GUID and derived from the distro's registration ID, so a
#     re-registered distro (Rancher Desktop on upgrade or reset) gets a new GUID
#     under the same name. Stale = no fragment file with that GUID any more.
#   - Windows Terminal's own ("Windows.Terminal.Wsl") derives the GUID from the
#     name. Stale = no registered distro with that name.
# Without the evidence for a generator (no fragment folder, no Lxss key) nothing
# of that generator counts as stale. Shared with the audit, which copies it.
function Get-StaleWslTerminalProfiles {
  param($List)
  $fragmentDirs = @(
    (Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\Fragments\Microsoft.WSL"),
    (Join-Path $env:ProgramData "Microsoft\Windows Terminal\Fragments\Microsoft.WSL")
  ) | Where-Object { Test-Path $_ }
  $fragmentGuids = @($fragmentDirs | ForEach-Object { Get-ChildItem $_ -Filter *.json } | ForEach-Object BaseName)
  $lxss = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss"
  $distros = if (Test-Path $lxss) {
    @(Get-ChildItem $lxss | ForEach-Object { $_.GetValue("DistributionName") } | Where-Object { $_ })
  } else { $null }

  @($List) | Where-Object {
    $_ -and $_.PSObject.Properties["source"] -and $_.PSObject.Properties["guid"] -and $_.PSObject.Properties["name"]
  } | Where-Object {
    ($_.source -eq "Microsoft.WSL" -and $fragmentDirs -and $fragmentGuids -notcontains $_.guid) -or
    ($_.source -eq "Windows.Terminal.Wsl" -and $null -ne $distros -and $distros -notcontains $_.name)
  }
}

# Windows Terminal ships with Windows 11, so this installs nothing: it merges the
# keys in $Config.WindowsTerminal into settings.json the way the Rancher Desktop
# settings are merged, keeping everything else. ADR 0026.
function Ensure-WindowsTerminalSettings {
  param(
    [Parameter(Mandatory=$true)]$WtConfig,
    [Parameter(Mandatory=$true)][string]$WslDistro,
    $NerdFont
  )

  $paths = @(Get-WindowsTerminalSettingsPaths)
  if (-not $paths) {
    Write-Warning "Windows Terminal settings.json not found. Launch Windows Terminal once to create it, then rerun."
    return
  }

  $fontFace = $WtConfig.FontFace
  if (-not $fontFace -and $NerdFont) {
    $installed = @(Get-InstalledFontFamilies)
    $fontFace = $NerdFont.FaceCandidates | Where-Object { $installed -contains $_ } | Select-Object -First 1
    if (-not $fontFace) { Write-Warning "No Nerd Font face registered ($($NerdFont.FaceCandidates -join ', ')); leaving the Windows Terminal font alone." }
  }

  $defaults = @(
    @{ Path = @("font", "face"); Value = $fontFace }
    @{ Path = @("font", "size"); Value = $WtConfig.FontSize }
    @{ Path = @("colorScheme");  Value = $WtConfig.ColorScheme }
    @{ Path = @("cursorShape");  Value = $WtConfig.CursorShape }
    @{ Path = @("bellStyle");    Value = $WtConfig.BellStyle }
    @{ Path = @("historySize");  Value = $WtConfig.HistorySize }
  ) | Where-Object { $null -ne $_.Value }

  foreach ($path in $paths) {
    $raw = [IO.File]::ReadAllText($path)
    try {
      $settings = $raw | ConvertFrom-Json
    } catch {
      # pwsh reads the // comments Windows Terminal's file can carry, so this is
      # a genuinely broken file; leave it to the user rather than guess.
      Write-Warning "Could not parse $path ($($_.Exception.Message)); left as it is."
      continue
    }

    $changed = @()
    $profilesProp = $settings.PSObject.Properties["profiles"]
    if ($profilesProp -and $profilesProp.Value -is [array]) {
      Write-Warning "$path uses the old profiles-array format; skipping its profile defaults."
    } else {
      foreach ($d in $defaults) {
        if (Set-JsonPathValue -Obj $settings -Path (@("profiles", "defaults") + $d.Path) -Value $d.Value) {
          $changed += "$($d.Path -join '.')=$($d.Value)"
        }
      }
    }

    # Windows Terminal generates a profile per WSL distro and per pwsh install and
    # writes it into profiles.list; match them by name, as their GUIDs are derived.
    $list = @()
    $profilesNow = $settings.PSObject.Properties["profiles"]
    if ($profilesNow -and $profilesNow.Value.PSObject.Properties["list"]) { $list = @($profilesNow.Value.list) }

    # Before the name lookups below: a stale profile can share its name with the
    # live one. Deleting is enough here, as nothing generates these any more.
    if ($WtConfig.PruneStaleWslProfiles -and $list) {
      $stale = @(Get-StaleWslTerminalProfiles -List $list)
      if ($stale) {
        $staleGuids = @($stale | ForEach-Object guid)
        $list = @($list | Where-Object { -not ($_.PSObject.Properties["guid"] -and $staleGuids -contains $_.guid) })
        $profilesNow.Value.list = [object[]]$list
        $changed += "removed $($stale.Count) stale WSL profile(s): $((@($stale | ForEach-Object name) | Sort-Object -Unique) -join ', ')"
      }
    }

    $findProfile = {
      param([string]$Name)
      $list | Where-Object {
        $_.PSObject.Properties["name"] -and $_.name -eq $Name -and $_.PSObject.Properties["guid"] -and
        -not ($_.PSObject.Properties["hidden"] -and $_.hidden)
      } | Select-Object -First 1
    }

    # Pinned in this order at the top of the new-tab menu, and opened as the startup tabs.
    $pinned = @()
    if ($WtConfig.DefaultProfileWsl) {
      $wslProfile = & $findProfile $WslDistro
      if (-not $wslProfile) {
        Write-Warning "No visible '$WslDistro' profile in $path yet (Windows Terminal adds it once the distro exists). Rerun to make it the default."
      } else {
        $pinned += $wslProfile
        if (Set-JsonPathValue -Obj $settings -Path @("defaultProfile") -Value $wslProfile.guid) {
          $changed += "defaultProfile=$WslDistro"
        }
      }
    }
    if ($WtConfig.PwshProfile) {
      $pwshProfile = & $findProfile $WtConfig.PwshProfile
      if ($pwshProfile) { $pinned += $pwshProfile }
      else { Write-Warning "No visible '$($WtConfig.PwshProfile)' profile in $path (Windows Terminal adds it once PowerShell 7 is installed). Rerun to pin it." }
    }

    if ($WtConfig.HideOtherProfiles) {
      # Only once every profile to keep was found: otherwise this would hide the
      # whole menu on a machine where the distro or pwsh has no profile yet.
      $keepCount = @($WtConfig.DefaultProfileWsl, $WtConfig.PwshProfile | Where-Object { $_ }).Count
      if ($pinned.Count -lt $keepCount -or $pinned.Count -eq 0) {
        Write-Warning "Not hiding other Windows Terminal profiles in ${path}: the profiles to keep are not all there yet. Rerun later."
      } else {
        # "hidden", not deleted: Windows Terminal re-adds a generated profile whose entry is gone.
        $keepGuids = @($pinned | ForEach-Object guid)
        $hid = @()
        foreach ($p in $list) {
          if (-not $p.PSObject.Properties["guid"] -or $keepGuids -contains $p.guid) { continue }
          if ($p.PSObject.Properties["hidden"] -and $p.hidden -eq $true) { continue }
          if ($p.PSObject.Properties["hidden"]) { $p.hidden = $true } else { $p | Add-Member -NotePropertyName hidden -NotePropertyValue $true }
          $hid += $p.PSObject.Properties["name"]?.Value ?? $p.guid
        }
        if ($hid) { $changed += "hid $($hid.Count) profile(s): $($hid -join ', ')" }
      }
    }

    if ($WtConfig.PwshProfile -and $pinned) {
      # Merge, not replace: drop entries for the pinned profiles wherever they sit
      # (by GUID or name), put them first, keep the user's other entries after.
      # No newTabMenu means Windows Terminal's default, a lone remainingProfiles.
      $ids = @($pinned | ForEach-Object { $_.guid; $_.name })
      $menuProp = $settings.PSObject.Properties["newTabMenu"]
      $current = if ($menuProp -and $menuProp.Value) { @($menuProp.Value) } else { @([PSCustomObject]@{ type = "remainingProfiles" }) }
      $rest = @($current | Where-Object {
        -not ($_.PSObject.Properties["type"] -and $_.type -eq "profile" -and
              $_.PSObject.Properties["profile"] -and $ids -contains $_.profile)
      })
      $menu = [object[]](@($pinned | ForEach-Object { [PSCustomObject]@{ type = "profile"; profile = $_.guid } }) + $rest)
      $before = if ($menuProp) { ConvertTo-Json -InputObject @($menuProp.Value) -Depth 16 -Compress } else { "" }
      if ((ConvertTo-Json -InputObject $menu -Depth 16 -Compress) -cne $before) {
        $settings | Add-Member -NotePropertyName newTabMenu -NotePropertyValue $menu -Force
        $changed += "newTabMenu=$(($pinned | ForEach-Object name) -join ',')"
      }
    }

    if ($WtConfig.StartupTabs -and $pinned.Count -ge 2) {
      # The first tab gets focus back: Windows Terminal focuses the last one opened.
      $actions = (@($pinned | ForEach-Object { "new-tab -p `"$($_.guid)`"" }) + "focus-tab -t 0") -join " ; "
      if (Set-JsonPathValue -Obj $settings -Path @("startupActions") -Value $actions) {
        $changed += "startupActions=$(($pinned | ForEach-Object name) -join '+')"
      }
    }

    if ($changed) {
      Write-Host "→ Updating Windows Terminal settings ($($changed -join ', ')): $path" -ForegroundColor Cyan
      # Rewriting the file drops any comments in it, so keep the previous copy.
      [IO.File]::WriteAllText("$path.devbox.bak", $raw, [Text.UTF8Encoding]::new($false))
      [IO.File]::WriteAllText($path, ($settings | ConvertTo-Json -Depth 64), [Text.UTF8Encoding]::new($false))
      Write-Host "✓ Windows Terminal configured (it reloads settings.json by itself)." -ForegroundColor Green
    } else {
      Write-Host "✓ Windows Terminal settings already match: $path" -ForegroundColor Green
    }
  }
}

function Ensure-ShellTabTitle {
  # Windows Terminal and the VS Code terminal label a tab with whatever title the
  # shell reports, and PowerShell reports none — hence tabs that read "PowerShell".
  # Invoke-Starship-PreCommand is Starship's supported per-prompt hook, so this
  # needs no prompt wrapping and survives Starship regenerating its init.
  $snippet = @'

# --- devbox: tab title = current directory (managed block) ---
function Invoke-Starship-PreCommand {
  $loc = $null
  try { $loc = Get-Location } catch { return }
  try {
    $leaf = Split-Path -Leaf $loc.Path
    if ($leaf) { $Host.UI.RawUI.WindowTitle = $leaf }
  } catch { }   # hosts with no console (ISE, redirected output) can't set a title
  # OSC 7 reports the cwd itself, for terminals that open a new tab or pane in
  # the current pane's directory; they cannot reliably read it from a pwsh process.
  # The bash/zsh counterpart is __devbox_term_cwd in setup-ubuntu.sh.
  try {
    if ($loc.Provider.Name -eq 'FileSystem') {
      $url = ([uri]::new($loc.ProviderPath).AbsoluteUri) -replace '^file:///', "file://$env:COMPUTERNAME/"
      $esc = [char]27
      Write-Host -NoNewline "$esc]7;$url$esc\"
    }
  } catch { }   # non-filesystem providers (Cert:, HKLM:) have no meaningful URL
}
# --- end devbox block ---
'@

  foreach ($t in Get-PowerShellProfileTargets) {
    Set-ManagedProfileBlock -Path $t.Profile -Marker "tab title" `
      -Snippet $snippet -Label "Tab-title"
  }
}

# mise, for its per-folder environment: a trusted mise.toml's [env] applies inside
# its directory tree and is dropped on leaving it. mise's pwsh activation wraps
# whatever `prompt` function exists when it runs, so this block has to come after
# the Starship line, which defines that function. A Starship line placed after it
# replaces the wrapper and the [env] quietly stops applying; that is warned about here
# and reported by the audit. The bash/zsh counterpart is the mise section of
# ~/.config/devbox/<shell>rc (setup-ubuntu.sh).
function Ensure-Mise {
  Install-WingetPackage -Id "jdx.mise"
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")

  $snippet = @'

# --- devbox: mise (managed block) ---
# Per-folder environment: a trusted mise.toml's [env] (a client's KUBECONFIG,
# AZURE_CONFIG_DIR) applies inside its folder tree and is dropped on leaving it.
# mise wraps the prompt function, so this stays below the Starship line.
# MISE_STATUS_SHOW_ENV names the variables a folder changes ("mise +KUBECONFIG").
if (Get-Command mise -ErrorAction SilentlyContinue) {
  $env:MISE_PWSH_CHPWD_WARNING = '0'
  $env:MISE_STATUS_SHOW_ENV = '1'
  (& mise activate pwsh) | Out-String | Invoke-Expression

  # New-Client [name]: a trusted mise.toml in the current directory (or in .\<name>,
  # created if missing) that gives the folder tree its own KUBECONFIG and
  # AZURE_CONFIG_DIR, both named after the folder. Never in ~, ~\code or D:\code
  # itself, where it would cover every client, and an existing mise.toml is never
  # overwritten. The bash/zsh counterpart is new-client (setup-ubuntu.sh).
  function global:New-Client {
    param([string]$Name)
    $here = (Get-Location -PSProvider FileSystem).ProviderPath
    $dir = if ($Name) { Join-Path $here $Name.TrimEnd('\', '/') } else { $here }
    $dir = [System.IO.Path]::GetFullPath($dir).TrimEnd('\', '/')
    $Name = Split-Path $dir -Leaf
    if ($Name -notmatch '^[A-Za-z0-9_-][A-Za-z0-9._-]*$') {
      Write-Warning "usage: New-Client [name] - the folder name must be letters, digits, . _ - (got '$Name')"; return
    }
    if (@($HOME, (Join-Path $HOME 'code'), 'D:\code') -contains $dir) {
      Write-Warning "not in $dir itself: its mise.toml would cover every client - cd into the client's folder first"; return
    }
    $toml = Join-Path $dir 'mise.toml'
    if (Test-Path $toml) { Write-Warning "$toml already exists - left as it is"; return }
    New-Item -ItemType Directory -Force -Path $dir, (Join-Path $HOME '.kube\clients') | Out-Null
    @('[env]',
      "KUBECONFIG       = `"{{env.USERPROFILE}}/.kube/clients/$($Name).yaml`"",
      "AZURE_CONFIG_DIR = `"{{env.USERPROFILE}}/.azure-clients/$($Name)`"") |
      Set-Content -Path $toml -Encoding ascii
    & mise trust $dir
    if ($LASTEXITCODE -eq 0) {
      Write-Host "$toml (KUBECONFIG ~\.kube\clients\$($Name).yaml, AZURE_CONFIG_DIR ~\.azure-clients\$($Name))"
    }
  }
}
# --- end devbox block ---
'@
  foreach ($t in Get-PowerShellProfileTargets) {
    Set-ManagedProfileBlock -Path $t.Profile -Marker "mise" -Snippet $snippet -Label "mise"
    $content = Get-Content $t.Profile -Raw
    $starship = $content.LastIndexOf("starship init")
    if ($starship -gt $content.IndexOf("# --- devbox: mise")) {
      Write-Host "⚠ The Starship line in $($t.Profile) comes after the mise block, so mise's per-folder env never applies. Move the Starship line above the block." -ForegroundColor Yellow
    }
  }
}

# Settings that make a per-folder AZURE_CONFIG_DIR practical: one extension
# directory shared by every config dir, and azd signing in through az.
function Ensure-AzureCliSettings {
  param([Parameter(Mandatory=$true)]$Spec, [string[]]$CloudCLIs)
  if ($Spec.SharedExtensionDir -and ($CloudCLIs -contains "Microsoft.AzureCLI")) {
    Set-UserEnvVar -Name "AZURE_EXTENSION_DIR" -Value (Join-Path $env:USERPROFILE ".azure\cliextensions")
  }
  if ($Spec.AzdUseAzCliAuth -and ($CloudCLIs -contains "Microsoft.Azd")) {
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                [System.Environment]::GetEnvironmentVariable("Path", "User")
    if (-not (Test-Command "azd")) {
      Write-Warning "azd not on PATH yet — open a new terminal and rerun setup to point it at az's login."
      return
    }
    # `azd config get` prints the value JSON-quoted, and fails when the key is unset.
    $current = (& azd config get auth.useAzCliAuth 2>$null | Out-String).Trim().Trim('"')
    if ($current -eq "true") {
      Write-Host "✓ azd signs in through az (auth.useAzCliAuth)" -ForegroundColor Green
    } else {
      Write-Host "→ Pointing azd at az's login: azd config set auth.useAzCliAuth true" -ForegroundColor Cyan
      & azd config set auth.useAzCliAuth true | Out-Null
    }
  }
}

function Ensure-VSCodeExtensions {
  param([string[]]$Extensions)

  # VS Code may have been installed earlier in this run; its `code` shim is on the
  # PATH that installer wrote, not on this session's copy.
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")
  if (-not (Test-Command "code")) {
    Write-Warning "VS Code 'code' command not found in PATH. Launch VS Code once and enable 'Shell Command: Install 'code' command', or rerun later."
    return
  }

  $installed = (code --list-extensions) 2>$null
  foreach ($ext in $Extensions) {
    if ($installed -contains $ext) {
      Write-Host "✓ VS Code extension installed: $ext" -ForegroundColor Green
    } else {
      Write-Host "→ Installing VS Code extension: $ext" -ForegroundColor Cyan
      code --install-extension $ext | Out-Null
    }
  }
}

# Rancher Desktop's "defaults" deployment profile: the settings it starts from
# when it has no settings.json (first run, factory reset), and ignores afterwards,
# so it sets a fresh install's defaults without overriding a later choice.
# Only the values setup manages are written; others under the key are kept. An
# admin-context (HKLM) profile makes Rancher Desktop ignore this one entirely.
function Ensure-RancherDesktopDefaults {
  param($RdConfig)

  $root = "HKCU:\Software\Policies\Rancher Desktop\Defaults"
  $want = @(
    # Profile format version (Rancher Desktop 1.12+); one already set is kept.
    @{ Label = "version";              Key = $root;                   Name = "version"; Type = "DWord";  Value = 0x12; OnlyIfMissing = $true }
    @{ Label = "containerEngine.name"; Key = "$root\containerEngine"; Name = "name";    Type = "String"; Value = $RdConfig.containerEngine }
  )
  if ($null -ne $RdConfig.kubernetesDefault) {
    $want += @{ Label = "kubernetes.enabled"; Key = "$root\kubernetes"; Name = "enabled"; Type = "DWord"; Value = [int][bool]$RdConfig.kubernetesDefault }
  }

  $changed = @()
  foreach ($w in $want) {
    $cur = Get-RegistryValue $w.Key $w.Name
    # ContainsKey, not $w.OnlyIfMissing: strict mode throws on a missing key read
    # as a property, and only the first entry carries it.
    $onlyIfMissing = $w.ContainsKey('OnlyIfMissing') -and $w.OnlyIfMissing
    if ($null -ne $cur -and ($onlyIfMissing -or "$cur" -eq "$($w.Value)")) { continue }
    if (-not (Test-Path $w.Key)) { New-Item -Path $w.Key -Force | Out-Null }
    New-ItemProperty -Path $w.Key -Name $w.Name -PropertyType $w.Type -Value $w.Value -Force | Out-Null
    $changed += "$($w.Label)=$($w.Value)"
  }
  if ($changed) {
    Write-Host "→ Wrote Rancher Desktop defaults profile ($($changed -join ', '))." -ForegroundColor Cyan
  } else {
    Write-Host "✓ Rancher Desktop defaults profile already set (used on a first start only)." -ForegroundColor Green
  }
  $hklm = "HKLM:\Software\Policies\Rancher Desktop"
  if ((Test-Path "$hklm\Defaults") -or (Test-Path "$hklm\Locked")) {
    Write-Warning "An admin Rancher Desktop deployment profile exists under $hklm; it overrides this user profile."
  }
}

function Ensure-RancherDesktopConfig {
  param($RdConfig)

  # Before the settings.json check: the profile matters most before the first start.
  Ensure-RancherDesktopDefaults -RdConfig $RdConfig

  # Current releases keep settings.json under %LOCALAPPDATA%; older ones used %APPDATA%.
  $settingsPath = @(
    (Join-Path $env:LOCALAPPDATA "rancher-desktop\settings.json"),
    (Join-Path $env:APPDATA "rancher-desktop\settings.json")
  ) | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $settingsPath) {
    Write-Warning "Rancher Desktop settings.json not found under $env:LOCALAPPDATA\rancher-desktop. Launch Rancher Desktop once to initialise it, then rerun."
    return
  }

  # A running Rancher Desktop rewrites settings.json from memory, so a file edit
  # would be lost; set it through its own CLI instead, which applies the change
  # live (restarting the backend if it has to).
  $rdRunning = Get-Process | Where-Object { $_.Name -like "*rancher*desktop*" }
  if ($rdRunning) {
    # rdctl reports progress on stderr, which 5.1 turns into a terminating error
    # under "Stop"; failures are caught through $LASTEXITCODE below instead.
    $ErrorActionPreference = "Continue"
    # Not (Get-Command ...).Source: StrictMode throws on the property of a $null.
    $rdctlCmd = Get-Command rdctl -ErrorAction SilentlyContinue
    $rdctl = if ($rdctlCmd) { $rdctlCmd.Source } else { $null }
    if (-not $rdctl) { $rdctl = Join-Path $env:ProgramFiles "Rancher Desktop\resources\resources\win32\bin\rdctl.exe" }
    if (-not (Test-Path $rdctl)) {
      Write-Warning "Rancher Desktop is running and rdctl was not found. Close Rancher Desktop and rerun to apply its settings."
      return
    }
    $live = & $rdctl list-settings 2>$null | Out-String
    if ($LASTEXITCODE -ne 0 -or -not $live.Trim()) {
      Write-Warning "Rancher Desktop is still starting (rdctl list-settings failed). Rerun once it is up, or close it and rerun."
      return
    }
    $live = $live | ConvertFrom-Json
    $rdArgs = @()
    if ($live.containerEngine.name -ne $RdConfig.containerEngine) { $rdArgs += "--container-engine.name=$($RdConfig.containerEngine)" }
    if ($null -ne $RdConfig.kubernetesEnabled -and $live.kubernetes.enabled -ne $RdConfig.kubernetesEnabled) { $rdArgs += "--kubernetes.enabled=$("$($RdConfig.kubernetesEnabled)".ToLower())" }
    if (-not $rdArgs) {
      Write-Host "✓ Rancher Desktop settings already match desired configuration." -ForegroundColor Green
      return
    }
    Write-Host "→ Applying Rancher Desktop settings: rdctl set $($rdArgs -join ' ')" -ForegroundColor Cyan
    & $rdctl set @rdArgs
    if ($LASTEXITCODE -ne 0) { throw "rdctl set failed (exit $LASTEXITCODE)" }
    Write-Host "✓ Rancher Desktop configured." -ForegroundColor Green
    return
  }

  $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json
  $changed = $false

  # Container engine (moby = Docker-compatible)
  if ($null -eq $settings.containerEngine) {
    $settings | Add-Member -NotePropertyName "containerEngine" -NotePropertyValue ([PSCustomObject]@{}) -Force
  }
  if ($settings.containerEngine.name -ne $RdConfig.containerEngine) {
    $settings.containerEngine.name = $RdConfig.containerEngine
    $changed = $true
  }

  # Kubernetes, only when enforced ($null leaves it to you)
  if ($null -ne $RdConfig.kubernetesEnabled) {
    if ($null -eq $settings.kubernetes) {
      $settings | Add-Member -NotePropertyName "kubernetes" -NotePropertyValue ([PSCustomObject]@{}) -Force
    }
    if ($settings.kubernetes.enabled -ne $RdConfig.kubernetesEnabled) {
      $settings.kubernetes.enabled = $RdConfig.kubernetesEnabled
      $changed = $true
    }
  }

  if ($changed) {
    Write-Host "→ Writing Rancher Desktop settings: $settingsPath" -ForegroundColor Cyan
    # No BOM: Windows PowerShell 5.1's Set-Content -Encoding UTF8 writes one.
    [IO.File]::WriteAllText($settingsPath, ($settings | ConvertTo-Json -Depth 20), [Text.UTF8Encoding]::new($false))
    Write-Host "✓ Rancher Desktop configured (applies when it next starts)." -ForegroundColor Green
  } else {
    Write-Host "✓ Rancher Desktop settings already match desired configuration." -ForegroundColor Green
  }
}

# Claude Code, from Anthropic's own installer rather than winget — the one app in
# this script that lives outside the winget inventory. The native install lands in
# ~/.local/bin and updates itself in the background, which is upstream's
# recommended path and the one setup-ubuntu.sh already takes. The winget package
# does not auto-update, and the CLAUDE_CODE_PACKAGE_MANAGER_AUTO_UPDATE opt-in
# that made it try cannot replace a running claude.exe (Windows locks it) — which
# is exactly when a new release lands, mid-session.
#
# Unlike everything else here this install is per-user, not machine-wide: it
# follows the profile of whoever this elevated script runs as, the same as the
# profile blocks written further down.
function Ensure-ClaudeCode {
  # Migrate machines set up before this switch. Two claude.exe on one PATH means
  # the winner is whichever directory comes first, and only the native one can
  # update itself — the same reason ensure_claude_code drops the superseded npm
  # global on the Ubuntu side.
  # Held in a variable rather than passed as a quoted literal: audit-windows.ps1
  # scrapes quoted package ids out of this script as the set setup *installs*, and
  # this is the one place that names a package in order to remove it instead.
  $staleWingetId = "Anthropic.ClaudeCode"
  $wingetList = winget list --id $staleWingetId --exact --accept-source-agreements 2>$null | Out-String
  if ($wingetList -match [regex]::Escape($staleWingetId)) {
    Write-Host "→ Removing the winget Claude Code (superseded by the native install)" -ForegroundColor Cyan
    winget uninstall --id $staleWingetId --exact --silent --disable-interactivity 2>&1 | Out-Null
  }

  # Refresh PATH before the check: the winget uninstall above may have just
  # removed the claude.exe this session still has cached on its PATH.
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")

  if (Test-Command "claude") {
    $ver = (claude --version 2>$null | Select-Object -First 1)
    Write-Host "✓ Claude Code already installed ($ver) — it self-updates" -ForegroundColor Green
    return
  }

  Write-Host "→ Installing Claude Code (native installer)" -ForegroundColor Cyan
  # Run the installer in a child process rather than `irm … | iex`: this script
  # sets Set-StrictMode -Version Latest and $ErrorActionPreference = "Stop" for
  # the whole session, and an upstream script written without those assumptions
  # aborts on the first error it would otherwise shrug off.
  $installer = Join-Path $env:TEMP "claude-install.ps1"
  Invoke-WebRequest -Uri "https://claude.ai/install.ps1" -OutFile $installer -UseBasicParsing
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer
  Remove-Item $installer -ErrorAction SilentlyContinue

  # The installer appends ~/.local/bin to the *user* PATH; pick that up so the
  # rest of this run (and the audit hint below) sees `claude`.
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")
  if (Test-Command "claude") {
    Write-Host "✓ Claude Code installed — run 'claude' to sign in" -ForegroundColor Green
  } else {
    Write-Warning "Claude Code installed, but 'claude' is not on PATH in this session. Open a new terminal and run: claude"
  }
}

# OpenCode (opencode.ai), from the same native build its installer script fetches:
# the npm registry's @opencode/cli-windows-<arch> tarball, holding one opencode.exe.
# That script needs Git Bash on Windows, so the few steps it takes are done here,
# plus a check of the tarball against the registry's sha512 integrity, which the
# script skips. The target follows its rules: arm64 on ARM, else x64, and the
# "baseline" x64 build on a CPU without AVX2. Per-user like Claude Code.
# Install-OpenCodeRelease is repeated in update-windows.ps1 — keep the two in step.
function Install-OpenCodeRelease {
  param([Parameter(Mandatory)][string]$BinDir)
  $meta = Invoke-RestMethod -Uri "https://opencode.ai/update/api/latest/cli/npm" -UseBasicParsing
  $version = $meta.version
  $scope = "$($meta.metadata.package)" -replace '/cli$', ''
  if (-not $version -or -not $scope) { throw "Could not read the latest OpenCode version from opencode.ai" }

  $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
  $target = if ($arch -eq "Arm64") { "windows-arm64" } else { "windows-x64" }
  if ($target -eq "windows-x64") {
    if (-not ("Devbox.CpuFeatures" -as [type])) {
      Add-Type -Namespace Devbox -Name CpuFeatures -MemberDefinition `
        '[DllImport("kernel32.dll")] public static extern bool IsProcessorFeaturePresent(int feature);'
    }
    if (-not [Devbox.CpuFeatures]::IsProcessorFeaturePresent(40)) { $target = "$target-baseline" }   # 40 = AVX2
  }

  $pkg = Invoke-RestMethod -Uri "https://registry.npmjs.org/$scope%2fcli-$target/$version" -UseBasicParsing
  $integrity = "$($pkg.dist.integrity)"
  if ($integrity -notmatch '^sha512-(.+)$') { throw "No sha512 integrity for $scope/cli-$target@$version" }
  $expected = ([System.Convert]::FromBase64String($Matches[1]) | ForEach-Object { $_.ToString("x2") }) -join ''

  $tmp = Join-Path $env:TEMP "opencode-$version-$PID"
  New-Item -ItemType Directory -Path $tmp -Force | Out-Null
  try {
    $tgz = Join-Path $tmp "cli.tgz"
    Invoke-WebRequest -Uri $pkg.dist.tarball -OutFile $tgz -UseBasicParsing
    $actual = (Get-FileHash -Path $tgz -Algorithm SHA512).Hash.ToLowerInvariant()
    if ($actual -ne $expected) { throw "OpenCode $version download failed its sha512 check" }
    # tar.exe (bsdtar) ships with Windows 10 1803+; System32 so Git's GNU tar,
    # which reads C: as a remote host, cannot win the PATH lookup.
    & "$env:SystemRoot\System32\tar.exe" -xzf $tgz -C $tmp
    if ($LASTEXITCODE -ne 0) { throw "Extracting OpenCode $version failed (tar exit $LASTEXITCODE)" }
    New-Item -ItemType Directory -Path $BinDir -Force | Out-Null
    # Fails while opencode.exe runs (Windows locks it) — the error says so.
    Move-Item -Path (Join-Path $tmp "package\bin\opencode.exe") -Destination (Join-Path $BinDir "opencode.exe") -Force
  } finally {
    Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue
  }
  return $version
}

function Ensure-OpenCode {
  $binDir = Join-Path $env:USERPROFILE ".opencode\bin"
  $exe = Join-Path $binDir "opencode.exe"
  if (Test-Path $exe) {
    $ver = (& $exe --version 2>$null | Select-Object -First 1)
    Write-Host "✓ OpenCode already installed ($ver)" -ForegroundColor Green
  } else {
    Write-Host "→ Installing OpenCode (native build)" -ForegroundColor Cyan
    $ver = Install-OpenCodeRelease -BinDir $binDir
    Write-Host "✓ OpenCode $ver installed — run 'opencode', then /connect to sign in" -ForegroundColor Green
  }

  $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
  if (@("$userPath" -split ';') -contains $binDir) {
    Write-Host "✓ $binDir already on user PATH" -ForegroundColor Green
  } else {
    Write-Host "→ Adding $binDir to user PATH" -ForegroundColor Cyan
    [System.Environment]::SetEnvironmentVariable("Path", ("$userPath".TrimEnd(';') + ";$binDir"), "User")
    $env:Path += ";$binDir"
  }
}

# The T3 Code CLI's background service (`t3 up` / `t3 service install`) as found
# on this machine: a per-user scheduled task running
# <home>\runtime\versions\<v>\t3.exe __service-launcher --base-dir <home>.
# Returns the task and that t3.exe, or $null. audit-windows.ps1 repeats the same
# match, since it does not load this script.
function Get-T3CliService {
  $t3Home = if ($env:T3CODE_HOME) { $env:T3CODE_HOME } else { Join-Path $env:USERPROFILE ".t3" }
  $versions = Join-Path $t3Home "runtime\versions\"
  foreach ($task in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) {
    # Only exec actions carry Execute/Arguments; COM-handler actions have neither,
    # and StrictMode throws on the missing property.
    foreach ($action in @($task.Actions | Where-Object { $_.PSObject.Properties['Execute'] })) {
      $line = "$($action.Execute) $($action.Arguments)"
      if ($line -notmatch '__service-launcher') { continue }
      $m = [regex]::Match($line, '"?(' + [regex]::Escape($versions) + '[^"]+?\\t3\.exe)"?')
      if ($m.Success) {
        return [pscustomobject]@{ Task = $task; Exe = $m.Groups[1].Value; Home = $t3Home }
      }
    }
  }
  return $null
}

# T3 Code on Windows is the desktop app. The app refuses to start while the CLI's
# background service holds the same T3 home ("This T3 home is unavailable"), and
# both default to ~/.t3. So a CLI service found there is removed: `t3 uninstall`
# stops it and deletes its task, launcher and runtime versions, and keeps projects,
# threads and settings under userdata, which the app then reads. For code in WSL
# the app runs its own server in the distro, once selected under Settings →
# Sharing & access — T3's documented WSL setup.
function Remove-T3CliService {
  $svc = Get-T3CliService
  if (-not $svc) {
    Write-Host "✓ No T3 Code CLI service competing with the desktop app" -ForegroundColor Green
    return
  }
  Write-Host "→ Removing the T3 Code CLI service ($($svc.Task.TaskName)) — it locks $($svc.Home) against the desktop app" -ForegroundColor Cyan
  # Runs from its own version folder: t3.exe loads node_modules next to it, and
  # defers deleting that folder until it exits.
  & $svc.Exe uninstall --base-dir $svc.Home --yes
  if ($LASTEXITCODE -ne 0 -or (Get-T3CliService)) {
    Write-Warning "T3 Code CLI service still present. Remove it by hand: & '$($svc.Exe)' uninstall --base-dir '$($svc.Home)'"
  } else {
    Write-Host "✓ T3 Code CLI service removed; threads and settings kept in $($svc.Home)\userdata" -ForegroundColor Green
  }
}

# Node comes from fnm, as on the WSL side (ensure_node): client repos pin their own
# Node (.nvmrc / .node-version / package.json engines) and fnm switches on `cd`.
# NodeMajorVersion is only the default. Versions install side by side, so bumping
# the pin and rerunning adds the new major; moving the default onto it is reported,
# not done, since every shell outside a pinned project would change underneath you.
#
# npm globals go to one prefix shared by every version. fnm gives each version its
# own, so globals would otherwise vanish on every patch update and inside any
# project that selects another Node. %APPDATA%\npm is where the Node MSI put them,
# so globals from an MSI-era install carry straight over.
function Ensure-Node {
  param(
    [Parameter(Mandatory=$true)][int]$MajorVersion,
    [string]$NpmGlobalPrefix,
    [ValidateSet("ask", "yes", "no")][string]$MigrateLegacy = "ask"
  )
  if (-not $NpmGlobalPrefix) { $NpmGlobalPrefix = Join-Path $env:APPDATA "npm" }

  Install-WingetPackage -Id "Schniz.fnm"
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")
  if (-not (Test-Command "fnm")) {
    Write-Warning "fnm not on PATH after install. Open a new terminal and rerun setup."
    return
  }

  $snippet = @'

# --- devbox: fnm (managed block) ---
# Node version manager. --use-on-cd switches Node on entering a directory that
# carries .nvmrc / .node-version / package.json engines; elsewhere the fnm default
# applies. The bash/zsh counterpart is the "devbox: fnm" block in setup-ubuntu.sh.
if (Get-Command fnm -ErrorAction SilentlyContinue) {
  fnm env --use-on-cd --shell powershell | Out-String | Invoke-Expression
}
# --- end devbox block ---
'@
  foreach ($t in Get-PowerShellProfileTargets) {
    Set-ManagedProfileBlock -Path $t.Profile -Marker "fnm" -Snippet $snippet -Label "fnm"
  }

  # This session is not a profile-loaded shell, so activate fnm here too.
  fnm env --shell powershell | Out-String | Invoke-Expression

  if (@(fnm list) -match "^\* v$MajorVersion\.") {
    Write-Host "✓ node $MajorVersion.x already installed (fnm)" -ForegroundColor Green
  } else {
    Write-Host "→ Installing Node.js $MajorVersion.x (fnm)" -ForegroundColor Cyan
    fnm install $MajorVersion
    if ($LASTEXITCODE -ne 0) { throw "fnm install $MajorVersion failed (exit $LASTEXITCODE)" }
  }

  # `fnm install` makes the first version it installs the default; after that the
  # default only moves when asked.
  $default = @(fnm list) | ForEach-Object { if ($_ -match '(v\d+\.\d+\.\d+).*\bdefault\b') { $Matches[1] } } | Select-Object -First 1
  if (-not $default) {
    Write-Host "→ Setting fnm default to $MajorVersion.x" -ForegroundColor Cyan
    fnm default $MajorVersion
  } elseif ($default -like "v$MajorVersion.*") {
    Write-Host "✓ fnm default is $default" -ForegroundColor Green
  } else {
    Write-Warning "fnm default is $default, pin is $MajorVersion.x — move it with: fnm default $MajorVersion"
  }
  # Re-evaluate: the multishell link made above predates any default.
  fnm env --shell powershell | Out-String | Invoke-Expression

  # Read from ~/.npmrc: npm refuses `npm config get prefix` ("protected").
  $npmrc = Join-Path $env:USERPROFILE ".npmrc"
  $prefixLine = "prefix=$NpmGlobalPrefix"
  if ((Test-Path $npmrc) -and (@(Get-Content $npmrc) -contains $prefixLine)) {
    Write-Host "✓ npm global prefix is $NpmGlobalPrefix" -ForegroundColor Green
  } else {
    Write-Host "→ Setting npm global prefix to $NpmGlobalPrefix (~/.npmrc)" -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $NpmGlobalPrefix -Force | Out-Null
    npm config set prefix $NpmGlobalPrefix
  }
  # On Windows the global bin directory IS the prefix. The MSI put it on the user
  # PATH; a machine that never had the MSI needs it added.
  $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
  if (@($userPath -split ';') -contains $NpmGlobalPrefix) {
    Write-Host "✓ $NpmGlobalPrefix already on user PATH" -ForegroundColor Green
  } else {
    Write-Host "→ Adding $NpmGlobalPrefix to user PATH" -ForegroundColor Cyan
    [System.Environment]::SetEnvironmentVariable("Path", ($userPath.TrimEnd(';') + ";$NpmGlobalPrefix"), "User")
    $env:Path += ";$NpmGlobalPrefix"
  }

  # Earlier Node installs fnm supersedes. Both put node.exe on the machine PATH,
  # which WSL inherits through interop, so a leftover one also leaks into every
  # Linux shell. Each removal asks first (MigrateLegacy); the audit reports
  # whatever is left. MSI-era globals need no moving — %APPDATA%\npm is already
  # the shared prefix — but nvm-windows keeps its globals inside each version.
  $confirm = {
    param([string]$Question)
    switch ($MigrateLegacy) {
      "yes" { return $true }
      "no"  { Write-Host "  skipped (MigrateLegacyNode = no)"; return $false }
    }
    if ([Console]::IsInputRedirected) {
      Write-Warning "No terminal to prompt on — skipped (set MigrateLegacyNode = 'yes' to run unattended)"
      return $false
    }
    $reply = Read-Host "  $Question [y/N]"
    if ($reply -match '^[yY]$') { return $true }
    Write-Host "  skipped"
    return $false
  }

  if ($env:NVM_HOME) {
    $nvmModules = if ($env:NVM_SYMLINK) { Join-Path $env:NVM_SYMLINK "node_modules" } else { $null }
    $nvmGlobals = @()
    if ($nvmModules -and (Test-Path $nvmModules)) {
      foreach ($d in Get-ChildItem $nvmModules -Directory) {
        if ($d.Name -in @("npm", "corepack")) { continue }
        if ($d.Name.StartsWith("@")) {
          $nvmGlobals += Get-ChildItem $d.FullName -Directory | ForEach-Object { "$($d.Name)/$($_.Name)" }
        } else { $nvmGlobals += $d.Name }
      }
    }
    Write-Host "→ nvm-windows still installed ($env:NVM_HOME)$(if ($nvmGlobals) { "; its globals: $($nvmGlobals -join ' ')" })" -ForegroundColor Cyan
    if (& $confirm "Reinstall its globals under fnm and uninstall nvm-windows?") {
      # Uninstall only once every global made it across: nvm-windows takes its
      # node_modules with it, so a failed reinstall would lose the package.
      $notMoved = @()
      foreach ($g in $nvmGlobals) {
        if (-not (Test-Path (Join-Path $NpmGlobalPrefix "node_modules\$g"))) {
          npm install -g $g
          if ($LASTEXITCODE -ne 0) { $notMoved += $g }
        }
      }
      if ($notMoved) {
        Write-Warning "Could not reinstall under fnm: $($notMoved -join ' '). nvm-windows is kept; fix that and rerun setup."
        $script:FailedInstalls += "nvm-windows globals ($($notMoved -join ' '))"
      } else {
        winget uninstall --id CoreyButler.NVMforWindows -e --silent --disable-interactivity
        if ($LASTEXITCODE -eq 0) {
          Write-Host "✓ nvm-windows removed — open a new terminal to drop it from PATH" -ForegroundColor Green
        } else {
          Write-Warning "winget could not uninstall nvm-windows (exit $LASTEXITCODE) — remove it from Settings → Apps"
        }
      }
    }
  }

  if (Test-Path (Join-Path $env:ProgramFiles "nodejs\node.exe")) {
    $msiIds = @("OpenJS.NodeJS.LTS", "OpenJS.NodeJS") | Where-Object {
      (winget list --id $_ -e --accept-source-agreements 2>$null | Out-String) -match [regex]::Escape($_)
    }
    Write-Host "→ The Node.js MSI is still installed alongside fnm ($env:ProgramFiles\nodejs)" -ForegroundColor Cyan
    if (-not $msiIds) {
      Write-Warning "winget does not track it — remove it from Settings → Apps → Installed apps"
    } elseif (& $confirm "Uninstall it ($($msiIds -join ', '))? Globals in $NpmGlobalPrefix stay.") {
      $left = @()
      foreach ($id in $msiIds) {
        winget uninstall --id $id -e --silent --disable-interactivity
        if ($LASTEXITCODE -ne 0) { $left += $id }
      }
      if ($left) {
        Write-Warning "winget could not uninstall $($left -join ', ') — remove it from Settings → Apps"
      } else {
        Write-Host "✓ Node.js MSI removed" -ForegroundColor Green
      }
    }
  }

  # Keep the `npm install -g` call below literal, not built from a variable —
  # audit-windows.ps1 regexes it out as the expected set of npm globals.
  if (Test-Path (Join-Path $NpmGlobalPrefix "node_modules\npm-check-updates")) {
    Write-Host "✓ ncu already installed" -ForegroundColor Green
  } else {
    Write-Host "→ Installing ncu (npm-check-updates)" -ForegroundColor Cyan
    npm install -g npm-check-updates
    if ($LASTEXITCODE -eq 0) {
      Write-Host "✓ ncu installed" -ForegroundColor Green
    } else {
      $script:FailedInstalls += "npm-check-updates (npm exit $LASTEXITCODE)"
    }
  }

  # Node stopped bundling corepack in 25; repos that pin pnpm/yarn through
  # packageManager still expect it. Installed, not enabled — as setup-ubuntu.sh.
  if (Test-Path (Join-Path $NpmGlobalPrefix "node_modules\corepack")) {
    Write-Host "✓ corepack already installed" -ForegroundColor Green
  } else {
    Write-Host "→ Installing corepack (no longer bundled with Node 25+)" -ForegroundColor Cyan
    npm install -g corepack
    if ($LASTEXITCODE -eq 0) {
      Write-Host "✓ corepack installed" -ForegroundColor Green
    } else {
      $script:FailedInstalls += "corepack (npm exit $LASTEXITCODE)"
    }
  }
}

function Ensure-GitSetting {
  param(
    [Parameter(Mandatory=$true)][string]$Key,
    [Parameter(Mandatory=$true)][string]$Value
  )
  $current = git config --global --get $Key 2>$null
  if ($current -eq $Value) {
    Write-Host "✓ git config $Key = $Value" -ForegroundColor Green
    return
  }
  Write-Host "→ Setting git config $Key = $Value" -ForegroundColor Cyan
  git config --global $Key $Value
}

# user.name / user.email for Git for Windows. Without them the first commit from
# pwsh fails with "Please tell me who you are". Precedence: an explicit $Config
# value, then whatever git already has, then detection — so a rerun never
# overwrites an identity set by hand.
function Ensure-GitIdentity {
  param($GitConfig)
  $email = $GitConfig.UserEmail
  if (-not $email) { $email = git config --global --get user.email }
  if (-not $email) {
    # try/catch: on a non-domain account whoami writes an error to stderr, which
    # Windows PowerShell 5.1 turns into a terminating error under "Stop".
    try {
      $upn = "$(whoami.exe /upn 2>$null | Select-Object -First 1)".Trim()
      if ($upn -match '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
        $email = $upn
        Write-Host "→ Detected Git email from Windows UPN: $email" -ForegroundColor Cyan
      }
    } catch { }
  }

  $name = $GitConfig.UserName
  if (-not $name) { $name = git config --global --get user.name }
  if (-not $name) {
    $name = Get-RegistryValue "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI" "LastLoggedOnDisplayName"
    if ($name) { Write-Host "→ Detected Git name from Windows logon display name: $name" -ForegroundColor Cyan }
  }
  if (-not $name -and $email) {
    # thomas.solbjor@… → Thomas Solbjor, the same fallback setup-ubuntu.sh uses.
    $local = ($email -split '@')[0] -replace '[._-]+', ' '
    $name = (Get-Culture).TextInfo.ToTitleCase($local.ToLower()).Trim()
    Write-Host "→ Derived Git name from email local-part: $name" -ForegroundColor Cyan
  }

  if ($email) { Ensure-GitSetting "user.email" $email }
  else { Write-Warning "Could not detect a Git email — set GitConfig.UserEmail, or run: git config --global user.email you@example.com" }
  if ($name) { Ensure-GitSetting "user.name" $name }
  else { Write-Warning "Could not detect a Git name — set GitConfig.UserName, or run: git config --global user.name 'Your Name'" }
}

function Ensure-WindowsGitConfig {
  param($GitConfig)
  # winget has just put git (and delta) on the machine PATH, but this session's
  # copy predates that — refresh before probing for either.
  $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
              [System.Environment]::GetEnvironmentVariable("Path", "User")
  if (-not (Test-Command "git")) {
    Write-Warning "git not in PATH yet — open a new terminal after installation and rerun to apply git config."
    return
  }
  Ensure-GitIdentity -GitConfig $GitConfig
  Ensure-GitSetting "core.autocrlf"        $GitConfig.AutoCRLF
  Ensure-GitSetting "init.defaultBranch"   $GitConfig.DefaultBranch
  Ensure-GitSetting "pull.rebase"          $GitConfig.PullRebase
  Ensure-GitSetting "push.autoSetupRemote" $GitConfig.AutoSetupRemote
  # Same three keys ensure_delta sets on the Ubuntu side, so `git diff` reads the
  # same in either shell. Skipped unless delta is actually on PATH — setting
  # core.pager to a missing binary breaks every paged git command.
  if ($GitConfig.UseDelta) {
    if (Test-Command "delta") {
      Ensure-GitSetting "core.pager"            "delta"
      Ensure-GitSetting "interactive.diffFilter" "delta --color-only"
      Ensure-GitSetting "delta.navigate"         "true"
    } else {
      Write-Warning "delta not in PATH yet — rerun after installation to wire it into git."
    }
  }
}

# Set a per-user (persistent) environment variable, idempotently, and mirror it
# into the current session so the change takes effect without a new terminal.
function Set-UserEnvVar {
  param(
    [Parameter(Mandatory=$true)][string]$Name,
    [Parameter(Mandatory=$true)][string]$Value
  )
  $current = [System.Environment]::GetEnvironmentVariable($Name, "User")
  if ($current -eq $Value) {
    Write-Host "✓ $Name already set to $Value" -ForegroundColor Green
  } else {
    Write-Host "→ Setting $Name = $Value (User)" -ForegroundColor Cyan
    [System.Environment]::SetEnvironmentVariable($Name, $Value, "User")
  }
  Set-Item -Path "Env:$Name" -Value $Value   # current session
}

# yazi detects mime types with file(1), which Windows lacks; upstream's only
# recommended source is the one Git for Windows bundles, named via YAZI_FILE_ONE.
# Runs after the Git install, whose PATH entry this session may not see yet —
# hence the Program Files fallback.
function Ensure-YaziFileOne {
  $roots = @()
  $git = Get-Command git -ErrorAction SilentlyContinue
  if ($git) { $roots += Split-Path (Split-Path $git.Source) }   # <root>\cmd\git.exe
  $roots += Join-Path $env:ProgramFiles "Git"
  $file = $roots | ForEach-Object { Join-Path $_ "usr\bin\file.exe" } | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $file) {
    Write-Host "⚠ Git's file.exe not found — yazi cannot detect mime types until YAZI_FILE_ONE is set" -ForegroundColor Yellow
    return
  }
  Set-UserEnvVar -Name "YAZI_FILE_ONE" -Value $file
}

# EDITOR/VISUAL for everything that honours them, plus git's own key.
function Ensure-DefaultEditor {
  param([Parameter(Mandatory=$true)][string]$Editor)
  Set-UserEnvVar -Name "EDITOR" -Value $Editor
  Set-UserEnvVar -Name "VISUAL" -Value $Editor
  if (Test-Command "git") { Ensure-GitSetting "core.editor" $Editor }
}

# Point npm/NuGet caches at the Dev Drive so package restores land on the trusted
# ReFS volume. See the DevDrivePackageCaches block in PARAMETERS.
function Ensure-DevDrivePackageCaches {
  param([Parameter(Mandatory=$true)]$Spec)

  if (-not $Spec.Configure) { return }

  $driveLetter = ($Spec.Root -split ":")[0]
  if (-not (Test-Path "$driveLetter`:\")) {
    Write-Warning "Drive $driveLetter`: not found — run bootstrap-windows.ps1 first. Skipping package-cache relocation."
    return
  }

  if ($Spec.Npm) {
    $npmCache = Join-Path $Spec.Root "npm"
    New-Item -ItemType Directory -Path $npmCache -Force | Out-Null
    Set-UserEnvVar -Name "npm_config_cache" -Value $npmCache
  }

  if ($Spec.NuGet) {
    $nugetPackages = Join-Path $Spec.Root "nuget\packages"
    $nugetHttp     = Join-Path $Spec.Root "nuget\http"
    $nugetPlugins  = Join-Path $Spec.Root "nuget\plugins"
    foreach ($d in @($nugetPackages, $nugetHttp, $nugetPlugins)) {
      New-Item -ItemType Directory -Path $d -Force | Out-Null
    }
    Set-UserEnvVar -Name "NUGET_PACKAGES"            -Value $nugetPackages
    Set-UserEnvVar -Name "NUGET_HTTP_CACHE_PATH"     -Value $nugetHttp
    Set-UserEnvVar -Name "NUGET_PLUGINS_CACHE_PATH"  -Value $nugetPlugins
  }

  Write-Host "✓ Package caches point to $($Spec.Root)" -ForegroundColor Green
}

function Enable-LongPaths {
  $key = "HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem"
  $current = Get-RegistryValue $key "LongPathsEnabled"
  if ($current -eq 1) {
    Write-Host "✓ Long path support already enabled." -ForegroundColor Green
    return
  }
  Write-Host "→ Enabling long path support." -ForegroundColor Cyan
  Set-ItemProperty -Path $key -Name "LongPathsEnabled" -Value 1 -Type DWord
  Write-Host "✓ Long path support enabled." -ForegroundColor Green
}

function Enable-OpenSSHAgent {
  $svc = Get-Service -Name "ssh-agent" -ErrorAction SilentlyContinue
  if (-not $svc) {
    Write-Warning "OpenSSH Authentication Agent service not found. Enable OpenSSH Client in Settings → Optional Features, then rerun."
    return
  }
  if ($svc.StartType -eq "Automatic" -and $svc.Status -eq "Running") {
    Write-Host "✓ OpenSSH Authentication Agent already running (Automatic)." -ForegroundColor Green
    return
  }
  Write-Host "→ Setting OpenSSH Authentication Agent to Automatic and starting it." -ForegroundColor Cyan
  Set-Service -Name "ssh-agent" -StartupType Automatic
  Start-Service -Name "ssh-agent"
  Write-Host "✓ OpenSSH Authentication Agent enabled." -ForegroundColor Green
}

# Windows' own sudo (11 24H2+), so a normal terminal can run the devbox scripts
# elevated. Only switched on when off: a mode the user picked stays. Called by its
# full path — a scoop/gsudo `sudo` earlier on PATH takes other arguments.
function Ensure-Sudo {
  param([Parameter(Mandatory=$true)][string]$Mode)
  $sudoExe = Join-Path $env:SystemRoot "System32\sudo.exe"
  if (-not (Test-Path $sudoExe)) {
    Write-Host "⚠ Windows sudo not available on this build (needs Windows 11 24H2) — skipping." -ForegroundColor Yellow
    return
  }
  $key = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo"
  $modes = @{ 1 = "forceNewWindow"; 2 = "disableInput"; 3 = "normal" }
  $current = [int](Get-RegistryValue $key "Enabled")
  if ($current -gt 0) {
    Write-Host "✓ sudo already enabled ($($modes[$current]))." -ForegroundColor Green
    return
  }
  Write-Host "→ Enabling sudo ($Mode)." -ForegroundColor Cyan
  & $sudoExe config --enable $Mode | Out-Null
  $current = [int](Get-RegistryValue $key "Enabled")
  if ($current -gt 0) {
    Write-Host "✓ sudo enabled ($($modes[$current]))." -ForegroundColor Green
  } else {
    # Not fatal: sudo is a convenience, and an organisation policy can switch it off.
    Write-Host "⚠ sudo could not be enabled (an organisation policy may block it)." -ForegroundColor Yellow
  }
}

$script:currentStep = 0
$script:totalSteps  = 0

# No Write-Progress: its bar stays up while winget/npm write, and when their
# output scrolls the window the bar puts back the stale text it drew over.
function Show-Progress {
  param([Parameter(Mandatory=$true)][string]$Status)
  $script:currentStep++
  Write-Host "`n[$($script:currentStep)/$($script:totalSteps)] $Status" -ForegroundColor White
}

function Add-WslDefenderExclusion {
  $existing = @((Get-MpPreference).ExclusionPath)

  $targets = [System.Collections.Generic.List[string]]::new()

  # Rancher Desktop's WSL data disk (rancher-desktop / rancher-desktop-data vhdx).
  $rdData = Join-Path $env:LOCALAPPDATA "rancher-desktop"
  if (Test-Path $rdData) { [void]$targets.Add($rdData) }

  # Every registered distro's vhdx folder, from WSL's own registry (BasePath). A
  # Store distro keeps it under Packages\<publisher>\LocalState, but one from
  # `wsl --install` on current WSL sits in %LOCALAPPDATA%\wsl\{guid}.
  $lxss = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss"
  $distros = @(Get-ChildItem $lxss -ErrorAction SilentlyContinue | ForEach-Object { Get-ItemProperty $_.PSPath } |
    Where-Object { $_.PSObject.Properties['BasePath'] -and $_.BasePath })
  if (-not $distros) {
    Write-Warning "No WSL distros registered yet. Rerun after WSL is installed."
  }
  foreach ($d in $distros) {
    $base = $d.BasePath -replace '^\\\\\?\\', ''
    if (-not (Test-Path $base)) { continue }
    # Already covered by the Rancher Desktop folder.
    if ($base.StartsWith($rdData + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
    if (-not $targets.Contains($base)) { [void]$targets.Add($base) }
  }

  if ($targets.Count -eq 0) {
    Write-Warning "No WSL/Rancher data directories found to exclude yet. Rerun after WSL and Rancher Desktop are installed."
    return
  }

  $added = $false
  foreach ($t in $targets) {
    if ($existing -contains $t) {
      Write-Host "✓ Defender exclusion already set: $t" -ForegroundColor Green
      continue
    }
    Write-Host "→ Adding Defender exclusion: $t" -ForegroundColor Cyan
    Add-MpPreference -ExclusionPath $t
    $added = $true
  }
  if ($added) { Write-Host "✓ WSL/Rancher directories excluded from Windows Defender." -ForegroundColor Green }
}

# =========================
# RUN
# =========================

Assert-Admin
Ensure-Winget

# Pre-compute total step count for progress display
$totalSteps = 4  # always: detect resources, install apps, configure WSL, apply system settings
if ($Config.Fonts.Count -gt 0)    { $totalSteps++ }
if ($Config.CloudCLIs.Count -gt 0) { $totalSteps++ }
if ($Config.WindowsTerminal.Configure) { $totalSteps++ }
if ($Config.Starship.Configure)   { $totalSteps++ }
if ($Config.ConfigurePwshExtras)  { $totalSteps++ }
if ($Config.ShowCwdInTabTitle)    { $totalSteps++ }
if ($Config.InstallMise)          { $totalSteps++ }
if ($Config.InstallVSCode -and $Config.VSCodeExtensions.Count -gt 0) { $totalSteps++ }
if ($Config.RancherDesktopConfig.Configure) { $totalSteps++ }
$script:totalSteps = $totalSteps

Show-Progress "Detecting system resources"
$sys   = Get-SystemResources
$alloc = Get-WslAllocation -TotalRAMGB $sys.TotalRAMGB -LogicalCPUs $sys.LogicalCPUs
Write-Host "System: $($sys.TotalRAMGB) GB RAM, $($sys.LogicalCPUs) logical CPUs" -ForegroundColor Cyan
Write-Host "WSL allocation: $($alloc.MemoryGB) GB RAM (75%), $($alloc.CPUs) CPUs (all)" -ForegroundColor Cyan

if (-not $Config.WslConfig.memory)     { $Config.WslConfig.memory     = "$($alloc.MemoryGB)GB" }
if (-not $Config.WslConfig.processors) { $Config.WslConfig.processors = $alloc.CPUs }

Show-Progress "Installing apps"
# Before any installs: Ensure-Node's `npm install -g` would otherwise fill an npm
# cache on C:, and the first pass on a fresh machine exits for the WSL reboot
# before it reaches the system settings at the end.
if ($Config.DevDrivePackageCaches.Configure) { Ensure-DevDrivePackageCaches -Spec $Config.DevDrivePackageCaches }
if ($Config.InstallPowerShell7)     { Install-WingetPackage -Id "Microsoft.PowerShell" }
if ($Config.InstallVSCode)          { Install-WingetPackage -Id "Microsoft.VisualStudioCode" }
if ($Config.InstallRancherDesktop)  { Install-WingetPackage -Id "SUSE.RancherDesktop" }
if ($Config.InstallPowerToys)       { Install-WingetPackage -Id "Microsoft.PowerToys" }
if ($Config.Install1Password)       { Install-WingetPackage -Id "AgileBits.1Password" }
if ($Config.Install7Zip)            { Install-WingetPackage -Id "7zip.7zip" }
foreach ($tool in $Config.CliTools) { Install-WingetPackage -Id $tool }
# After the CLI tools: Ensure-WindowsGitConfig wires delta into git, so delta has
# to be installed by the time it runs.
if ($Config.InstallGit) {
  Install-WingetPackage -Id "Git.Git"
  if ($Config.GitConfig.Configure) { Ensure-WindowsGitConfig -GitConfig $Config.GitConfig }
}
if ($Config.CliTools -contains "sxyazi.yazi") { Ensure-YaziFileOne }
if ($Config.Editor)                 { Ensure-DefaultEditor -Editor $Config.Editor }
if ($Config.InstallNode)            { Ensure-Node -MajorVersion $Config.NodeMajorVersion -NpmGlobalPrefix $Config.NpmGlobalPrefix -MigrateLegacy $Config.MigrateLegacyNode }
if ($Config.InstallAzureFunctionsCoreTools) { Install-WingetPackage -Id "Microsoft.Azure.FunctionsCoreTools" }
if ($Config.InstallAspire)           { Install-WingetPackage -Id "Microsoft.Aspire" }
if ($Config.InstallClaudeCode)      { Ensure-ClaudeCode }
if ($Config.InstallCodex)           { Install-WingetPackage -Id "OpenAI.Codex" }
if ($Config.InstallOpenCode)        { Ensure-OpenCode }
if ($Config.InstallT3Code)          { Install-WingetPackage -Id "T3Tools.T3Code"; Remove-T3CliService }

if ($Config.Fonts.Count -gt 0) {
  Show-Progress "Installing fonts"
  foreach ($font in $Config.Fonts) {
    $nf = $Config.NerdFont
    if ($nf -and $font -eq $nf.PackageId -and $nf.DownloadUrl -and $nf.FaceCandidates.Count -gt 0) {
      Install-NerdFontArchive `
        -PackageId $font `
        -DownloadUrl $nf.DownloadUrl `
        -FontFaces $nf.FaceCandidates `
        -ArchiveFilter $nf.ArchiveFilter | Out-Null
      continue
    }

    Install-WingetPackage -Id $font
  }
}

if ($Config.CloudCLIs.Count -gt 0) {
  Show-Progress "Installing cloud CLIs"
  foreach ($cli in $Config.CloudCLIs) { Install-WingetPackage -Id $cli }
  Ensure-AzureCliSettings -Spec $Config.AzureCli -CloudCLIs $Config.CloudCLIs
}

Show-Progress "Configuring WSL"
if ($Config.EnsureWSL) {
  Ensure-WSL -DistroName $Config.UbuntuDistroName -DefaultVersion $Config.WslDefaultVersion
}
Ensure-WSLConfigFile -WslConfig $Config.WslConfig

# After WSL: the default profile is the distro's, which exists only once it is installed.
if ($Config.WindowsTerminal.Configure) {
  Show-Progress "Configuring Windows Terminal"
  Ensure-WindowsTerminalSettings -WtConfig $Config.WindowsTerminal `
    -WslDistro $Config.UbuntuDistroName -NerdFont $Config.NerdFont
}

if ($Config.Starship.Configure) {
  Show-Progress "Configuring Starship"
  Ensure-StarshipPowerShell -Preset $Config.Starship.Preset
}

if ($Config.ConfigurePwshExtras) {
  Show-Progress "Configuring PowerShell experience (fzf + PSReadLine)"
  Ensure-PowerShellExperience
}

if ($Config.ShowCwdInTabTitle) {
  Show-Progress "Configuring tab titles (current directory)"
  Ensure-ShellTabTitle
}

# After Starship: mise wraps the prompt function Starship's line defines.
if ($Config.InstallMise) {
  Show-Progress "Configuring mise (per-folder environment)"
  Ensure-Mise
}

if ($Config.InstallVSCode -and $Config.VSCodeExtensions.Count -gt 0) {
  Show-Progress "Installing VS Code extensions"
  Ensure-VSCodeExtensions -Extensions $Config.VSCodeExtensions
}

if ($Config.RancherDesktopConfig.Configure) {
  Show-Progress "Configuring Rancher Desktop"
  Ensure-RancherDesktopConfig -RdConfig $Config.RancherDesktopConfig
}

Show-Progress "Applying system settings"
if ($Config.EnableLongPaths)        { Enable-LongPaths }
if ($Config.EnableOpenSSHAgent)     { Enable-OpenSSHAgent }
if ($Config.ExcludeWslFromDefender) { Add-WslDefenderExclusion }
if ($Config.SudoMode)               { Ensure-Sudo -Mode $Config.SudoMode }

$exitCode = Complete-FailedInstallsReport
if ($exitCode -ne 0) { exit $exitCode }
Write-Host "`nDone." -ForegroundColor Green
Write-Host "Tip: Apply WSL resource changes (Rancher Desktop's too) with: wsl --shutdown" -ForegroundColor Cyan
