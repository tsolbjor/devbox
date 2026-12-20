#Requires -Version 7.4
# =========================
# PARAMETERS (edit these)
# =========================
#
# Read-only DRIFT AUDIT for the Windows host. Compares the current machine against
# what setup-windows.ps1 / update-windows.ps1 would install and configure, and
# reports where they diverge. It changes NOTHING — every finding comes with a
# two-way reconcile hint: how to fix the drift, and (for unexpected apps) how to
# adopt it into setup so the report doubles as a setup-update worklist.
#
# "Expected" state is parsed straight out of the setup scripts (winget -Id calls,
# the $Config arrays, git/profile/cache settings) so this audit can never drift
# from setup itself.
#
# -Triage is the one mode that writes: it walks the "Extra" findings in an
# interactive picker and folds what you tick into $Config.Ignore below, in this
# file. Nothing else on the machine is touched, and the change lands in git where
# you can read it before committing.

param(
  # Interactively choose which "Extra" findings to silence from now on.
  [switch]$Triage
)

$Config = @{
  SetupScript  = Join-Path $PSScriptRoot "setup-windows.ps1"
  UpdateScript = Join-Path $PSScriptRoot "update-windows.ps1"

  CheckApps        = $true   # winget-managed apps: installed-not-in-setup + missing
  CheckNativeApps  = $true   # apps installed outside winget by their own installer
  CheckVSCodeExts  = $true   # code --list-extensions vs $Config.VSCodeExtensions
  CheckNpmGlobals  = $true   # npm -g globals vs the ones setup installs
  CheckDotnet      = $true   # .NET SDKs left behind: replaced feature bands/patches, out-of-support majors
  CheckConfigFiles = $true   # Nerd Font, Windows Terminal, PowerShell profiles, .wslconfig, cache env vars, git
  CheckStartup     = $true   # devbox-managed startup (Dev Drive task, ssh-agent) + autostart inventory

  # Microsoft's support calendar per .NET major, read by the .NET SDKs section
  # (the same source `dotnet sdk check` uses). Unreachable → that check is skipped.
  DotnetReleasesIndex = "https://builds.dotnet.microsoft.com/dotnet/release-metadata/releases-index.json"

  # Things installed on purpose that are not part of the dev environment: personal
  # software, Office, browsers, runtime redistributables. Listing them here stops
  # them being reported as "Extra" without pretending setup installs them — the
  # third answer the remove/adopt hint has no room for.
  #
  # Populate interactively:  .\audit-windows.ps1 -Triage
  Ignore = @{
    Apps       = @()
    Extensions = @()
    NpmGlobals = @()
    # Regex over winget ids, for families that would otherwise need a dozen
    # literal entries each. These ship as dependencies of other packages and are
    # never something you would "adopt into setup" — bar the .NET SDKs, which the
    # ".NET SDKs" section reports per version instead.
    Patterns   = @(
      '^Microsoft\.VCRedist\.',
      '^Microsoft\.VCLibs',
      '^Microsoft\.UI\.Xaml\.',
      '^Microsoft\.WindowsAppRuntime',
      '^Microsoft\.DotNet\.(Desktop|ASPNET)?Runtime',
      '^Microsoft\.DotNet\.Native\.',
      '^Microsoft\.DotNet\.SDK\.',
      '^Microsoft\.AppInstaller$',
      '^Microsoft\.WindowsApp$'
    )
  }
}

# =========================
# IMPLEMENTATION
# =========================

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$script:driftCount   = 0
$script:ignoredCount = 0
# The "Extra" findings of each kind, kept for -Triage to offer up afterwards.
$script:extraApps = @()
$script:extraExts = @()
$script:extraNpm  = @()
# -Triage does its own rendering, so the ordinary report is collected silently.
$script:quiet = $Triage.IsPresent

function Write-Section { param([string]$Title) if (-not $script:quiet) { Write-Host "`n=== $Title ===" -ForegroundColor White } }
function Report-Ok    { param([string]$Msg) if (-not $script:quiet) { Write-Host "✓ $Msg" -ForegroundColor Green } }
function Report-Warn  { param([string]$Msg) if (-not $script:quiet) { Write-Host "⚠ $Msg" -ForegroundColor Yellow } }
# Inventory line — visibility only, never counted as drift.
function Report-Info  { param([string]$Msg) if (-not $script:quiet) { Write-Host "· $Msg" -ForegroundColor DarkGray } }
function Report-Drift {
  param([string]$Msg, [string[]]$Fix)
  $script:driftCount++
  if ($script:quiet) { return }
  Write-Host "⚠ $Msg" -ForegroundColor Yellow
  foreach ($f in $Fix) { Write-Host "    $f" -ForegroundColor DarkGray }
}

# The value of Key in [Section] of INI-style lines, or $null. Matches the way
# setup-windows.ps1's Set-IniValue finds a key: case-insensitive, first one wins.
function Get-IniValue {
  param([string[]]$Lines, [string]$Section, [string]$Key)
  $headerRe = '^\s*\[\s*' + [regex]::Escape($Section) + '\s*\]\s*$'
  $keyRe    = '^\s*' + [regex]::Escape($Key) + '\s*=\s*(.*?)\s*$'
  $inSection = $false
  foreach ($line in $Lines) {
    if ($line -match '^\s*\[') { $inSection = $line -match $headerRe; continue }
    if ($inSection -and $line -match $keyRe) { return $Matches[1] }
  }
  return $null
}

# Extract the top-level `$Config = @{ ... }` hashtable literal from a setup script
# WITHOUT executing the script. The right-hand side is pure data (strings/bools/
# arrays/nested hashtables), so invoking just that literal in a fresh scope is safe.
function Get-SetupConfig {
  param([string]$Path)
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
  $assign = $ast.Find({
    param($n)
    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and
    $n.Left.Extent.Text -eq '$Config'
  }, $false)
  if (-not $assign) { throw "Could not locate `$Config in $Path" }
  return & ([scriptblock]::Create($assign.Right.Extent.Text))
}

# The managed profile block a given Ensure-* function writes, lifted out of the
# setup script's here-string. Lets the audit spot a block that is present but
# stale — the case a marker-only check misses entirely.
function Get-ManagedBlockText {
  param([string]$Path, [string]$FunctionName)
  $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
  $func = $ast.Find({
    param($n)
    $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $FunctionName
  }, $true)
  if (-not $func) { return $null }
  $str = $func.Find({
    param($n)
    $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and
    $n.Value -match 'end devbox block'
  }, $true)
  if ($str) { return $str.Value.Trim() }
  return $null
}

# All literal winget IDs installed by the given scripts (Install-WingetPackage -Id "…").
function Get-LiteralWingetIds {
  param([string[]]$Paths)
  $ids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
  foreach ($p in $Paths) {
    if (-not (Test-Path $p)) { continue }
    foreach ($m in [regex]::Matches((Get-Content $p -Raw), '-Id\s+"([^"]+)"')) {
      [void]$ids.Add($m.Groups[1].Value)
    }
  }
  return ,$ids   # comma stops PowerShell enumerating the HashSet into an array
}

# npm packages setup installs globally (npm install -g <name>).
function Get-ExpectedNpmGlobals {
  param([string[]]$Paths)
  $names = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
  foreach ($p in $Paths) {
    if (-not (Test-Path $p)) { continue }
    foreach ($m in [regex]::Matches((Get-Content $p -Raw), 'npm\s+install\s+-g\s+((?:@[\w.-]+/)?\w[\w@\/.-]*)')) {
      [void]$names.Add($m.Groups[1].Value)
    }
  }
  return ,$names   # comma stops PowerShell enumerating the HashSet into an array
}

function Test-Command($Name) { return [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

# A registry value, or $null when the key or the value is missing (StrictMode
# Latest throws on (Get-ItemProperty ... -ErrorAction SilentlyContinue).Name).
function Get-RegistryValue($Path, $Name) {
  $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
  if (-not $key) { return $null }
  return $key.GetValue($Name)
}

# --- ignore list ---------------------------------------------------------------

# Is this name silenced, either by an exact entry or by one of the regex patterns?
function Test-Ignored {
  param(
    [Parameter(Mandatory=$true)][AllowEmptyString()][string]$Name,
    [string[]]$Exact,
    [string[]]$Patterns
  )
  foreach ($e in @($Exact)) { if ($e -and $e -eq $Name) { return $true } }
  foreach ($p in @($Patterns)) { if ($p -and $Name -match $p) { return $true } }
  return $false
}

# Console checkbox picker. Returns the ticked items, or an empty array if the
# user escapes. Deliberately dependency-free: Out-GridView is absent on PS7
# without extra modules, and this has to work in whichever host the audit is run.
function Select-FromList {
  param(
    [Parameter(Mandatory=$true)][string]$Title,
    [Parameter(Mandatory=$true)][string[]]$Items
  )
  if ($Items.Count -eq 0) { return @() }

  $checked = New-Object 'System.Collections.Generic.HashSet[int]'
  $cursor  = 0
  # WindowHeight throws when output is redirected; fall back to something sane.
  $height = 24
  try { $height = [Console]::WindowHeight } catch { }
  $page = [Math]::Max(5, $height - 8)

  while ($true) {
    $first = [Math]::Min([Math]::Max(0, $cursor - [int]($page / 2)), [Math]::Max(0, $Items.Count - $page))
    $last  = [Math]::Min($Items.Count - 1, $first + $page - 1)

    Clear-Host
    Write-Host $Title -ForegroundColor White
    Write-Host "  ↑/↓ move   Space toggle   A all   N none   Enter confirm   Esc skip" -ForegroundColor DarkGray
    Write-Host ("  {0} of {1} ticked" -f $checked.Count, $Items.Count) -ForegroundColor DarkGray
    Write-Host ""
    for ($i = $first; $i -le $last; $i++) {
      $mark = if ($checked.Contains($i)) { "[x]" } else { "[ ]" }
      if ($i -eq $cursor) { Write-Host "> $mark $($Items[$i])" -ForegroundColor Cyan }
      else                { Write-Host "  $mark $($Items[$i])" -ForegroundColor Gray }
    }
    if ($last -lt $Items.Count - 1) {
      Write-Host ("  … {0} more" -f ($Items.Count - 1 - $last)) -ForegroundColor DarkGray
    }

    $key = [Console]::ReadKey($true)
    switch ($key.Key) {
      "UpArrow"   { if ($cursor -gt 0) { $cursor-- } }
      "DownArrow" { if ($cursor -lt $Items.Count - 1) { $cursor++ } }
      "PageUp"    { $cursor = [Math]::Max(0, $cursor - $page) }
      "PageDown"  { $cursor = [Math]::Min($Items.Count - 1, $cursor + $page) }
      "Home"      { $cursor = 0 }
      "End"       { $cursor = $Items.Count - 1 }
      "Spacebar"  {
        if ($checked.Contains($cursor)) { [void]$checked.Remove($cursor) } else { [void]$checked.Add($cursor) }
      }
      "Enter"  { Clear-Host; return @(@($checked) | Sort-Object | ForEach-Object { $Items[$_] }) }
      "Escape" { Clear-Host; return @() }
      default  {
        if     ("$($key.KeyChar)" -eq "a") { 0..($Items.Count - 1) | ForEach-Object { [void]$checked.Add($_) } }
        elseif ("$($key.KeyChar)" -eq "n") { $checked.Clear() }
      }
    }
  }
}

# Render the Ignore hashtable back as a PowerShell literal. Single-quoted
# throughout: Patterns are regexes, and a `$anchor` inside a double-quoted string
# would be swallowed as variable interpolation.
function Format-IgnoreLiteral {
  param([Parameter(Mandatory=$true)][hashtable]$Ignore)
  $nl = "`r`n"
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append("@{$nl")
  foreach ($k in @("Apps", "Extensions", "NpmGlobals", "Patterns")) {
    $vals = @(@($Ignore[$k]) | Where-Object { $_ } | Sort-Object -Unique)
    if ($vals.Count -eq 0) {
      [void]$sb.Append(("    {0,-10} = @(){1}" -f $k, $nl))
      continue
    }
    [void]$sb.Append(("    {0,-10} = @({1}" -f $k, $nl))
    for ($i = 0; $i -lt $vals.Count; $i++) {
      $comma = if ($i -lt $vals.Count - 1) { "," } else { "" }
      [void]$sb.Append(("      '{0}'{1}{2}" -f ($vals[$i] -replace "'", "''"), $comma, $nl))
    }
    [void]$sb.Append("    )$nl")
  }
  [void]$sb.Append("  }")
  return $sb.ToString()
}

# Replace the Ignore block in this script, located by AST offset rather than by
# regex so a value containing braces or quotes cannot derail the splice.
function Save-IgnoreList {
  param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][hashtable]$Ignore
  )
  $raw = Get-Content $Path -Raw
  $ast = [System.Management.Automation.Language.Parser]::ParseInput($raw, [ref]$null, [ref]$null)
  $assign = $ast.Find({
    param($n)
    $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -eq '$Config'
  }, $false)
  if (-not $assign) { throw "Could not locate `$Config in $Path" }
  $hash = $assign.Right.Find({ param($n) $n -is [System.Management.Automation.Language.HashtableAst] }, $false)
  if (-not $hash) { throw "Could not locate the `$Config hashtable in $Path" }
  $pair = $hash.KeyValuePairs | Where-Object { $_.Item1.Extent.Text -eq "Ignore" } | Select-Object -First 1
  if (-not $pair) { throw "Could not locate the Ignore block in $Path" }

  $ext = $pair.Item2.Extent
  $updated = $raw.Substring(0, $ext.StartOffset) + (Format-IgnoreLiteral -Ignore $Ignore) + $raw.Substring($ext.EndOffset)
  # WITH a BOM, explicitly — the encoding differs between Set-Content on 5.1 and
  # on 7, so neither is left to decide. Without one, Windows PowerShell 5.1 reads
  # the file as Windows-1252, where the UTF-8 bytes of ✓ / → / — include curly
  # quotes that PowerShell parses as string delimiters, and the script no longer
  # loads. $raw came from Get-Content, which already stripped the old BOM.
  [System.IO.File]::WriteAllText($Path, $updated, (New-Object System.Text.UTF8Encoding($true)))
}

# --- load expected state ---
if (-not (Test-Path $Config.SetupScript)) { throw "setup script not found: $($Config.SetupScript)" }
$setup   = Get-SetupConfig -Path $Config.SetupScript
$scripts = @($Config.SetupScript, $Config.UpdateScript)

Write-Host "devbox drift audit (Windows)" -ForegroundColor Cyan
Write-Host "Comparing this machine against $(Split-Path $Config.SetupScript -Leaf) + $(Split-Path $Config.UpdateScript -Leaf)" -ForegroundColor DarkGray

# ---------- Apps (winget) ----------
if ($Config.CheckApps) {
  Write-Section "winget apps"
  if (-not (Test-Command "winget")) {
    Report-Warn "winget not available — skipping app drift."
  } else {
    $expected = Get-LiteralWingetIds -Paths $scripts
    # Installed through a variable (Install-WingetPackage -Id $x), so the literal
    # scrape above cannot see them.
    foreach ($f in @($setup.Fonts) + @($setup.CloudCLIs) + @($setup.CliTools)) { if ($f) { [void]$expected.Add($f) } }
    # A package setup installs only behind a $Config flag is expected only while
    # the flag is on; otherwise turning one off (ADR 0009) would read as "missing".
    # One-line `if ($Config.X) { Install-WingetPackage -Id "Y" }` gates are read
    # from setup; ids installed inside an Ensure-* function are gated by its caller's flag.
    $setupText = Get-Content $Config.SetupScript -Raw
    # Id → the flag that switched it off, for the "keep" hint below.
    $gatedOff = @{}
    foreach ($m in [regex]::Matches($setupText, '(?m)^if \(\$Config\.(\w+)\)\s*\{\s*Install-WingetPackage -Id "([^"]+)"')) {
      if (-not $setup[$m.Groups[1].Value]) { $gatedOff[$m.Groups[2].Value] = $m.Groups[1].Value }
    }
    $insideFunctions = @(
      ,@("Schniz.fnm",        "InstallNode",          $setup.InstallNode)
      ,@("jdx.mise",          "InstallMise",          $setup.InstallMise)
      ,@("Starship.Starship", "Starship.Configure",   $setup.Starship.Configure)
      ,@("junegunn.fzf",      "ConfigurePwshExtras",  $setup.ConfigurePwshExtras)
      ,@("Git.Git",           "InstallGit",           $setup.InstallGit)
    )
    foreach ($g in $insideFunctions) { if (-not $g[2]) { $gatedOff[$g[0]] = $g[1] } }
    foreach ($id in $gatedOff.Keys) { [void]$expected.Remove($id) }
    # Setup installs the Nerd Font from its release zip, so winget never lists it;
    # "Managed config" checks the font face instead.
    if ($setup.NerdFont -and $setup.NerdFont.DownloadUrl) { [void]$expected.Remove($setup.NerdFont.PackageId) }

    $tmp = Join-Path $env:TEMP "devbox-winget-export.json"
    winget export -o $tmp --accept-source-agreements --disable-interactivity 2>$null | Out-Null
    $installed = @()
    if (Test-Path $tmp) {
      $json = Get-Content $tmp -Raw | ConvertFrom-Json
      $installed = @($json.Sources | ForEach-Object { $_.Packages.PackageIdentifier }) | Where-Object { $_ }
      Remove-Item $tmp -ErrorAction SilentlyContinue
    }
    $installedSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$installed, [System.StringComparer]::OrdinalIgnoreCase)

    $missing  = @($expected) | Where-Object { -not $installedSet.Contains($_) }
    $extraAll = @($installed | Sort-Object -Unique) | Where-Object { -not $expected.Contains($_) }
    $extra    = @($extraAll | Where-Object {
      -not (Test-Ignored -Name $_ -Exact $Config.Ignore.Apps -Patterns $Config.Ignore.Patterns)
    })
    $script:ignoredCount += ($extraAll.Count - $extra.Count)
    $script:extraApps = $extra

    foreach ($id in $missing) {
      Report-Drift "Missing (setup installs it, not present): $id" @(
        "install: winget install --id $id -e",
        "or rerun: .\setup-windows.ps1"
      )
    }
    foreach ($id in $extra) {
      if ($gatedOff.ContainsKey($id)) {
        Report-Drift "Extra (setup has it switched off): $id" @(
          "remove:  winget uninstall --id $id",
          "keep:    set `$Config.$($gatedOff[$id]) = `$true in setup-windows.ps1"
        )
        continue
      }
      Report-Drift "Extra (installed, not in setup): $id" @(
        "remove:  winget uninstall --id $id",
        "adopt:   add `"$id`" to a `$Config array (Fonts/CloudCLIs/CliTools) or an Install-WingetPackage -Id line in setup-windows.ps1",
        "ignore:  .\audit-windows.ps1 -Triage   (not a dev tool — silence it)"
      )
    }
    if (-not $missing -and -not $extra) { Report-Ok "winget apps match setup ($($expected.Count) expected)." }
  }
}

# ---------- Native (non-winget) installs ----------
# Apps that come from their own installer because they self-update better than a
# `winget upgrade` on a maintenance run can. They are invisible to the winget
# inventory above, so they need their own presence check — the Windows
# counterpart of the expected-command list audit-ubuntu.sh parses out of setup.
if ($Config.CheckNativeApps) {
  Write-Section "native installs"
  if ($setup.InstallClaudeCode) {
    $claudeCmd = Get-Command "claude" -ErrorAction SilentlyContinue
    if (-not $claudeCmd) {
      Report-Drift "Missing (setup installs it, not present): Claude Code" @(
        "install: irm https://claude.ai/install.ps1 | iex",
        "or rerun: .\setup-windows.ps1"
      )
    } else {
      # A claude.exe outside ~/.local/bin is a winget or npm copy winning the PATH
      # race. Only the native install updates itself, so the stale one has to go —
      # a leftover winget package also shows up as "Extra" in the section above.
      $claudeNative = Join-Path $env:USERPROFILE ".local\bin"
      if ($claudeCmd.Source -notlike (Join-Path $claudeNative "*")) {
        Report-Drift "Claude Code on PATH is not the native install: $($claudeCmd.Source)" @(
          "fix:       .\setup-windows.ps1   (removes the winget copy, installs the native one)",
          "find them: where.exe claude"
        )
      } else {
        Report-Ok "Claude Code is the native install — it self-updates ($($claudeCmd.Source))."
      }
    }
  }
  # OpenCode has no winget package; Ensure-OpenCode puts it in ~/.opencode/bin.
  if ($setup.InstallOpenCode) {
    $openCodeExe = Join-Path $env:USERPROFILE ".opencode\bin\opencode.exe"
    if (-not (Test-Path $openCodeExe)) {
      Report-Drift "Missing (setup installs it, not present): OpenCode" @(
        "install: .\setup-windows.ps1"
      )
    } elseif (-not (Get-Command "opencode" -ErrorAction SilentlyContinue)) {
      Report-Drift "OpenCode is installed but not on PATH: $openCodeExe" @(
        "fix: .\setup-windows.ps1   (adds $(Split-Path $openCodeExe) to the user PATH)"
      )
    } else {
      Report-Ok "OpenCode installed ($openCodeExe) — update-windows.ps1 keeps it current."
    }
  }
  # T3 Code on Windows is the desktop app (winget). A T3 CLI background service on
  # the same home makes the app refuse to start ("This T3 home is unavailable").
  # Same match as Get-T3CliService in setup-windows.ps1.
  if ($setup.InstallT3Code) {
    $t3Home = if ($env:T3CODE_HOME) { $env:T3CODE_HOME } else { Join-Path $env:USERPROFILE ".t3" }
    $t3Versions = [regex]::Escape((Join-Path $t3Home "runtime\versions\"))
    $t3Service = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
      # Only exec actions carry Execute/Arguments (StrictMode throws on COM ones).
      @($_.Actions | Where-Object { $_.PSObject.Properties['Execute'] -and
                                    "$($_.Execute) $($_.Arguments)" -match "__service-launcher" -and
                                    "$($_.Execute) $($_.Arguments)" -match $t3Versions }).Count -gt 0
    }) | Select-Object -First 1
    if ($t3Service) {
      Report-Drift "T3 Code CLI service ($($t3Service.TaskName)) holds $t3Home — the desktop app will not start" @(
        "fix: .\setup-windows.ps1   (runs 't3 uninstall'; threads and settings are kept)"
      )
    } else {
      Report-Ok "No T3 Code CLI service competing with the desktop app."
    }
  }
}

# ---------- VS Code extensions ----------
if ($Config.CheckVSCodeExts) {
  Write-Section "VS Code extensions"
  if (-not (Test-Command "code")) {
    Report-Warn "'code' not on PATH — skipping extension drift."
  } else {
    $expected = @($setup.VSCodeExtensions)
    $installed = @(code --list-extensions 2>$null)
    $expSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$expected, [System.StringComparer]::OrdinalIgnoreCase)
    $insSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$installed, [System.StringComparer]::OrdinalIgnoreCase)

    $missingExt  = @($expected  | Where-Object { -not $insSet.Contains($_) })
    $extraExtAll = @($installed | Where-Object { -not $expSet.Contains($_) })
    $extraExt    = @($extraExtAll | Where-Object { -not (Test-Ignored -Name $_ -Exact $Config.Ignore.Extensions) })
    $script:ignoredCount += ($extraExtAll.Count - $extraExt.Count)
    $script:extraExts = $extraExt
    foreach ($e in $missingExt) {
      Report-Drift "Missing extension: $e" @("install: code --install-extension $e")
    }
    foreach ($i in $extraExt) {
      Report-Drift "Extra extension (not in setup): $i" @(
        "remove: code --uninstall-extension $i",
        "adopt:  add `"$i`" to `$Config.VSCodeExtensions in setup-windows.ps1",
        "ignore: .\audit-windows.ps1 -Triage"
      )
    }
    if ($missingExt.Count -eq 0 -and $extraExt.Count -eq 0) {
      Report-Ok "VS Code extensions match setup."
    }
  }
}

# ---------- Node (fnm) ----------
# Setup provides Node through fnm, with npm globals in one prefix shared by every
# version. Any other node.exe — the MSI, nvm-windows — is shadowed by fnm in a
# profile-loaded shell but not elsewhere, and it rides the machine PATH into WSL.
if ($Config.CheckNpmGlobals -and $setup.InstallNode) {
  Write-Section "Node (fnm)"
  if (-not (Test-Command "fnm")) {
    Report-Drift "fnm not installed — setup provides Node through it" @("fix: .\setup-windows.ps1")
  } else {
    # Audit the fnm default whatever shell this runs in (and the npm globals
    # section below reads the same npm).
    fnm env --shell powershell | Out-String | Invoke-Expression
    $clean = $true
    $default = @(fnm list) | ForEach-Object { if ($_ -match '(v\d+\.\d+\.\d+).*\bdefault\b') { $Matches[1] } } | Select-Object -First 1
    if ($default -like "v$($setup.NodeMajorVersion).*") {
      Report-Ok "node $($setup.NodeMajorVersion).x is the fnm default ($default)."
    } else {
      $clean = $false
      Report-Drift "node (fnm default): pinned $($setup.NodeMajorVersion).x, default $(if ($default) { $default } else { 'unset' })" @(
        "fix:  fnm install $($setup.NodeMajorVersion); fnm default $($setup.NodeMajorVersion)",
        "keep: change NodeMajorVersion in setup-windows.ps1"
      )
    }

    $prefix = if ($setup.NpmGlobalPrefix) { $setup.NpmGlobalPrefix } else { Join-Path $env:APPDATA "npm" }
    $npmrc = Join-Path $env:USERPROFILE ".npmrc"
    if (-not ((Test-Path $npmrc) -and (@(Get-Content $npmrc) -contains "prefix=$prefix"))) {
      $clean = $false
      Report-Drift "npm global prefix is not $prefix (globals would be per Node version)" @("fix: .\setup-windows.ps1")
    }

    if (Test-Path (Join-Path $env:ProgramFiles "nodejs\node.exe")) {
      $clean = $false
      Report-Drift "Node.js MSI installed alongside fnm ($env:ProgramFiles\nodejs)" @(
        "fix: .\setup-windows.ps1   (offers to uninstall it; MigrateLegacyNode = 'yes' skips the prompt)",
        "or:  winget uninstall --id OpenJS.NodeJS.LTS   (or OpenJS.NodeJS)"
      )
    }
    if ($env:NVM_HOME) {
      $clean = $false
      Report-Drift "nvm-windows installed alongside fnm ($env:NVM_HOME)" @(
        "fix: .\setup-windows.ps1   (offers to move its globals under fnm and uninstall it)",
        "or:  winget uninstall --id CoreyButler.NVMforWindows"
      )
    }
    $nodeCmd = Get-Command "node" -ErrorAction SilentlyContinue
    if ($nodeCmd -and $nodeCmd.Source -notmatch 'fnm_multishells') {
      $clean = $false
      Report-Drift "node on PATH is not fnm's: $($nodeCmd.Source)" @("find them: where.exe node")
    }
    if ($clean) { Report-Ok "fnm is the only Node provider; npm globals in $prefix." }
  }
}

# ---------- npm globals ----------
# Only while setup provides host Node (InstallNode, off by default since ADR 0009):
# otherwise setup's globals are not expected, and a host Node someone keeps is theirs.
if ($Config.CheckNpmGlobals -and $setup.InstallNode) {
  Write-Section "npm -g globals"
  if (-not (Test-Command "npm")) {
    Report-Warn "npm not on PATH — skipping npm global drift."
  } else {
    $expected = Get-ExpectedNpmGlobals -Paths $scripts
    $globals = @()
    try {
      $lsJson = npm ls -g --depth=0 --json 2>$null | Out-String | ConvertFrom-Json
      if ($lsJson.PSObject.Properties.Name -contains 'dependencies') {
        $globals = @($lsJson.dependencies.PSObject.Properties.Name) | Where-Object { $_ -ne 'npm' }
      }
    } catch { Report-Warn "Could not parse 'npm ls -g'." }

    $insSet = [System.Collections.Generic.HashSet[string]]::new([string[]]$globals, [System.StringComparer]::OrdinalIgnoreCase)
    $missingNpm  = @($expected | Where-Object { -not $insSet.Contains($_) })
    $extraNpmAll = @($globals  | Where-Object { -not $expected.Contains($_) })
    $extraNpm    = @($extraNpmAll | Where-Object { -not (Test-Ignored -Name $_ -Exact $Config.Ignore.NpmGlobals) })
    $script:ignoredCount += ($extraNpmAll.Count - $extraNpm.Count)
    $script:extraNpm = $extraNpm

    foreach ($e in $missingNpm) {
      Report-Drift "Missing npm global: $e" @("install: npm install -g $e")
    }
    foreach ($g in $extraNpm) {
      Report-Drift "Extra npm global (not in setup): $g" @(
        "remove: npm uninstall -g $g",
        "adopt:  add 'npm install -g $g' to Ensure-Node in setup-windows.ps1",
        "ignore: .\audit-windows.ps1 -Triage"
      )
    }
    if ($missingNpm.Count -eq 0 -and $extraNpm.Count -eq 0) {
      Report-Ok "npm globals match setup."
    }
  }
}

# ---------- .NET SDKs ----------
# Setup installs no .NET on Windows, but winget's Microsoft.DotNet.SDK.<major>
# packages and Visual Studio do, and neither ever removes one: each new feature
# band is its own MSI next to the old ones, and a major stays after it leaves
# support. Each SDK also holds on to the runtime it brought, so the runtimes
# pile up with them. This reports what a newer SDK of the same major replaces
# and every out-of-support major. Removing is left to you, because a global.json
# with the default rollForward (latestPatch) is locked to its feature band.
if ($Config.CheckDotnet) {
  Write-Section ".NET SDKs"
  if (-not (Test-Command "dotnet")) {
    Report-Ok "No .NET SDK installed (setup installs none)."
  } else {
    $driftBefore = $script:driftCount
    # Previews (10.0.100-rc.1...) never match and are left alone.
    $sdks = @(dotnet --list-sdks 2>$null | ForEach-Object {
      if ($_ -match '^(\d+)\.(\d+)\.(\d+)\s') {
        [pscustomobject]@{
          Text    = "$($Matches[1]).$($Matches[2]).$($Matches[3])"
          Version = [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])"
          Major   = [int]$Matches[1]
          Channel = "$($Matches[1]).$($Matches[2])"
          Band    = [math]::Floor([int]$Matches[3] / 100)
        }
      }
    })

    # Channel → end-of-support date, for the channels already past it.
    $eol = @{}
    $supportKnown = $false
    try {
      [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
      $index = Invoke-RestMethod -Uri $Config.DotnetReleasesIndex -TimeoutSec 20
      foreach ($r in @($index.'releases-index')) {
        $eolDate = [datetime]::MinValue
        $pastDate = $r.'eol-date' -and
          [datetime]::TryParseExact([string]$r.'eol-date', 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::None, [ref]$eolDate) -and
          $eolDate -le (Get-Date).Date
        if ($r.'support-phase' -eq 'eol' -or $pastDate) { $eol[[string]$r.'channel-version'] = [string]$r.'eol-date' }
      }
      $supportKnown = $true
    } catch {
      Report-Warn "Could not read the .NET release index — skipping the support check ($($_.Exception.Message))."
    }

    # Visual Studio installs its SDK under its own uninstall entry, which winget
    # cannot remove; the VS Installer has to.
    $arpNames = @(Get-ItemProperty -Path @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
      ) -ErrorAction SilentlyContinue |
      Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -like 'Microsoft .NET SDK *' } |
      ForEach-Object { $_.DisplayName })
    $removeHint = {
      param($sdk)
      if ($arpNames | Where-Object { $_ -like "Microsoft .NET SDK $($sdk.Text) *from Visual Studio*" }) {
        "remove:  Visual Studio Installer > Modify > Individual components (Visual Studio owns this SDK)"
      } else {
        "remove:  winget uninstall --id Microsoft.DotNet.SDK.$($sdk.Major) --version $($sdk.Text)   (or Settings > Apps > Installed apps)"
      }
    }

    foreach ($g in @($sdks | Group-Object Channel)) {
      $channel = $g.Name
      $inChannel = @($g.Group | Sort-Object Version)
      if ($eol.ContainsKey($channel)) {
        foreach ($s in $inChannel) {
          Report-Drift ".NET SDK $($s.Text): .NET $channel is out of support (since $($eol[$channel]))" @(
            (& $removeHint $s),
            "keep:    only while a repo still has to run on net$channel — it gets no security fixes"
          )
        }
        continue
      }
      $newest = $inChannel[-1]
      foreach ($s in $inChannel | Where-Object { $_.Version -ne $newest.Version }) {
        $why = if ($s.Band -lt $newest.Band) { "feature band $($s.Band)xx, replaced by $($newest.Text)" } else { "replaced by patch $($newest.Text)" }
        Report-Drift ".NET SDK $($s.Text): $why" @(
          (& $removeHint $s),
          "keep:    only if a global.json pins $channel.$($s.Band)xx with rollForward latestPatch (the default) or disable"
        )
      }
    }

    # Runtimes of a supported major that a newer patch replaces mostly go away
    # with the SDKs above, so they are listed, not counted. Out-of-support ones
    # are drift: nothing patches them any more.
    $runtimes = @(dotnet --list-runtimes 2>$null | ForEach-Object {
      if ($_ -match '^(\S+) ((\d+)\.(\d+)\.\d+)\s') {
        [pscustomobject]@{ Name = $Matches[1]; Text = $Matches[2]; Version = [version]$Matches[2]; Channel = "$($Matches[3]).$($Matches[4])" }
      }
    })
    foreach ($g in @($runtimes | Group-Object Channel)) {
      $channel = $g.Name
      if ($eol.ContainsKey($channel)) {
        $list = (@($g.Group | Sort-Object Name, Version | ForEach-Object { "$($_.Name) $($_.Text)" }) -join ', ')
        Report-Drift ".NET $channel runtimes, out of support: $list" @(
          "remove:  most leave with the .NET $channel SDKs above; the rest: winget list Microsoft.DotNet, or Settings > Apps > Installed apps",
          "keep:    only while an app you run still needs net$channel"
        )
        continue
      }
      foreach ($fw in @($g.Group | Group-Object Name)) {
        $sorted = @($fw.Group | Sort-Object Version)
        if ($sorted.Count -gt 1) {
          $old = ($sorted[0..($sorted.Count - 2)] | ForEach-Object { $_.Text }) -join ', '
          Report-Info "$($fw.Name) $old next to $($sorted[-1].Text) — removed with the SDK that brought it"
        }
      }
    }

    if ($script:driftCount -eq $driftBefore) {
      $kept = (@($sdks | ForEach-Object { $_.Text }) -join ', ')
      if ($supportKnown) {
        Report-Ok ".NET SDKs: newest of each major, all in support ($kept)."
      } else {
        Report-Ok ".NET SDKs: newest of each major ($kept); support not checked."
      }
    }
  }
}

# ---------- Config files ----------
if ($Config.CheckConfigFiles) {
  Write-Section "Managed config"

  # The Nerd Font comes from a zip, not winget, so look for its face among the
  # registered fonts ("JetBrainsMono NFM Regular (TrueType)", machine or per-user).
  $nf = $setup.NerdFont
  if ($nf -and $nf.DownloadUrl -and $setup.Fonts -contains $nf.PackageId) {
    $fontNames = @("HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts",
                   "HKCU:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Fonts") | ForEach-Object {
      $fontKey = Get-Item -LiteralPath $_ -ErrorAction SilentlyContinue
      if ($fontKey) { $fontKey.GetValueNames() }
    }
    $faces = @($nf.FaceCandidates) | Where-Object { $_ } | Select-Object -Unique
    $found = $faces | Where-Object { $face = $_; $fontNames | Where-Object { $_ -like "$face *" } } | Select-Object -First 1
    if ($found) { Report-Ok "Nerd Font installed: $found." }
    else { Report-Drift "No Nerd Font face installed ($($faces -join ', '))." @("fix: .\setup-windows.ps1") }
  }

  # Windows Terminal — the keys Ensure-WindowsTerminalSettings merges into each
  # settings.json (same paths as Get-WindowsTerminalSettingsPaths in setup).
  $wtc = $setup.WindowsTerminal
  if ($wtc -and $wtc.Configure) {
    $wtPaths = @(
      (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"),
      (Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"),
      (Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\settings.json")
    ) | Where-Object { Test-Path $_ }
    if (-not $wtPaths) {
      Report-Info "Windows Terminal settings.json not found (never launched); setup configures it after the first launch."
    }
    foreach ($wtPath in $wtPaths) {
      try { $wts = Get-Content $wtPath -Raw | ConvertFrom-Json } catch {
        Report-Drift "Could not parse $wtPath ($($_.Exception.Message))." @("check: open it from Windows Terminal's Settings → Open JSON file")
        continue
      }
      # Strict mode throws on a missing property, so walk with PSObject.Properties.
      $get = {
        param($obj, [string[]]$path)
        foreach ($k in $path) {
          if ($null -eq $obj) { return $null }
          $prop = $obj.PSObject.Properties[$k]
          $obj = if ($prop) { $prop.Value } else { $null }
        }
        $obj
      }
      $bad = @()
      $face = & $get $wts @("profiles", "defaults", "font", "face")
      $okFaces = if ($wtc.FontFace) { @($wtc.FontFace) } else { @($setup.NerdFont.FaceCandidates) }
      if ($okFaces -notcontains $face) { $bad += "font.face=$face (want $($okFaces[0]))" }
      $keys = @(
        @{ Path = @("font", "size"); Want = $wtc.FontSize }
        @{ Path = @("colorScheme");  Want = $wtc.ColorScheme }
        @{ Path = @("cursorShape");  Want = $wtc.CursorShape }
        @{ Path = @("bellStyle");    Want = $wtc.BellStyle }
        @{ Path = @("historySize");  Want = $wtc.HistorySize }
      )
      foreach ($k in $keys) {
        if ($null -eq $k.Want) { continue }
        $have = & $get $wts (@("profiles", "defaults") + $k.Path)
        if ("$have" -cne "$($k.Want)") { $bad += "$($k.Path -join '.')=$have (want $($k.Want))" }
      }
      if ($wtc.DefaultProfileWsl) {
        $defGuid = & $get $wts @("defaultProfile")
        $defProfile = @(& $get $wts @("profiles", "list")) | Where-Object { $_ -and $_.PSObject.Properties["guid"] -and $_.guid -eq $defGuid } | Select-Object -First 1
        $defName = if ($defProfile -and $defProfile.PSObject.Properties["name"]) { $defProfile.name } else { $defGuid }
        if ($defName -ne $setup.UbuntuDistroName) { $bad += "defaultProfile=$defName (want $($setup.UbuntuDistroName))" }
      }
      # The pinned profiles (WSL, then pwsh): first in newTabMenu and, with
      # StartupTabs, the startup tabs. Profiles not generated yet are skipped, as in setup.
      $wtList = @(& $get $wts @("profiles", "list")) | Where-Object { $_ -and $_.PSObject.Properties["name"] -and $_.PSObject.Properties["guid"] }
      $pinned = @()
      $pinNames = @()
      if ($wtc.DefaultProfileWsl) { $pinNames += $setup.UbuntuDistroName }
      if ($wtc.PwshProfile) { $pinNames += $wtc.PwshProfile }
      foreach ($n in $pinNames) {
        $p = $wtList | Where-Object { $_.name -eq $n -and -not ($_.PSObject.Properties["hidden"] -and $_.hidden) } | Select-Object -First 1
        if ($p) { $pinned += $p }
      }
      if ($wtc.PwshProfile -and $pinned) {
        $menu = @(& $get $wts @("newTabMenu")) | Where-Object { $_ }
        for ($i = 0; $i -lt $pinned.Count; $i++) {
          $e = if ($i -lt $menu.Count) { $menu[$i] } else { $null }
          $ok = $e -and $e.PSObject.Properties["type"] -and $e.type -eq "profile" -and
                $e.PSObject.Properties["profile"] -and @($pinned[$i].guid, $pinned[$i].name) -contains $e.profile
          if (-not $ok) { $bad += "newTabMenu does not start with $(($pinned | ForEach-Object name) -join ', ')"; break }
        }
      }
      if ($wtc.StartupTabs -and $pinned.Count -ge 2) {
        $wantActions = (@($pinned | ForEach-Object { "new-tab -p `"$($_.guid)`"" }) + "focus-tab -t 0") -join " ; "
        $haveActions = & $get $wts @("startupActions")
        if ("$haveActions" -cne $wantActions) { $bad += "startupActions=$haveActions (want tabs $(($pinned | ForEach-Object name) -join ' + '))" }
      }
      if ($wtc.PruneStaleWslProfiles) {
        # Same rule as Get-StaleWslTerminalProfiles in setup: a WSL-written profile
        # without its fragment, or a Terminal-generated one without its distro.
        $fragDirs = @(
          (Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\Fragments\Microsoft.WSL"),
          (Join-Path $env:ProgramData "Microsoft\Windows Terminal\Fragments\Microsoft.WSL")
        ) | Where-Object { Test-Path $_ }
        $fragGuids = @($fragDirs | ForEach-Object { Get-ChildItem $_ -Filter *.json } | ForEach-Object BaseName)
        $lxss = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss"
        $distros = if (Test-Path $lxss) { @(Get-ChildItem $lxss | ForEach-Object { $_.GetValue("DistributionName") } | Where-Object { $_ }) } else { $null }
        $stale = @($wtList | Where-Object {
          $_.PSObject.Properties["source"] -and (
            ($_.source -eq "Microsoft.WSL" -and $fragDirs -and $fragGuids -notcontains $_.guid) -or
            ($_.source -eq "Windows.Terminal.Wsl" -and $null -ne $distros -and $distros -notcontains $_.name))
        })
        if ($stale) { $bad += "$($stale.Count) stale WSL profile(s) whose distro is gone: $((@($stale | ForEach-Object name) | Sort-Object -Unique) -join ', ')" }
      }
      if ($wtc.HideOtherProfiles -and $pinned) {
        $keepGuids = @($pinned | ForEach-Object guid)
        $shown = @($wtList | Where-Object { $keepGuids -notcontains $_.guid -and -not ($_.PSObject.Properties["hidden"] -and $_.hidden) })
        if ($shown) { $bad += "profiles not hidden: $(($shown | ForEach-Object name) -join ', ')" }
      }
      if ($bad) {
        Report-Drift "Windows Terminal settings drifted ($wtPath): $($bad -join '; ')" @(
          "fix: .\setup-windows.ps1 (merges these keys, keeps the rest)",
          "keep yours: change the WindowsTerminal block in setup-windows.ps1 (`$null leaves a key alone)"
        )
      } else { Report-Ok "Windows Terminal settings match setup." }
    }
  }
  # PowerShell profile — Starship init + the managed blocks. pwsh 7 only (ADR 0009):
  # blocks left in the Windows PowerShell 5.1 profile are no longer checked.
  $docs = [Environment]::GetFolderPath("MyDocuments")
  $profiles = @(
    @{ Name = "PS7"; Path = Join-Path $docs "PowerShell\Microsoft.PowerShell_profile.ps1" }
  )
  foreach ($p in $profiles) {
    $content = if (Test-Path $p.Path) { Get-Content $p.Path -Raw } else { "" }
    $starshipManaged = $content -match '(?m)^# --- devbox: starship'
    if ($setup.Starship.Configure -and $content -notmatch 'starship(\.exe)?[''"]?\s+init') {
      Report-Drift "$($p.Name) profile missing Starship init." @("fix: .\setup-windows.ps1")
    } elseif ($setup.Starship.Configure -and -not $starshipManaged -and
              $content -match '(?m)^[ \t]*Invoke-Expression \(&starship init powershell\)[ \t]*\r?$') {
      Report-Drift "$($p.Name) profile has the unguarded Starship line; every new shell errors if starship goes missing." @(
        "fix: .\setup-windows.ps1 (swaps it for a guarded block in place)"
      )
    }
    $blocks = @(
      @{ Enabled = $setup.Starship.Configure -and $starshipManaged; Marker = "starship"; Label = "Starship"; Func = "Ensure-StarshipPowerShell" }
      @{ Enabled = $setup.ConfigurePwshExtras; Marker = "PSReadLine predictions"; Label = "PSReadLine/PSFzf"; Func = "Ensure-PowerShellExperience" }
      @{ Enabled = $setup.ShowCwdInTabTitle;   Marker = "tab title";              Label = "tab-title";        Func = "Ensure-ShellTabTitle" }
      @{ Enabled = $setup.InstallNode;         Marker = "fnm";                    Label = "fnm";              Func = "Ensure-Node" }
      @{ Enabled = $setup.InstallMise;         Marker = "mise";                   Label = "mise";             Func = "Ensure-Mise" }
    )
    foreach ($b in $blocks) {
      if (-not $b.Enabled) { continue }
      $pattern = "(?ms)^# --- devbox: $([regex]::Escape($b.Marker)).*?^# --- end devbox block ---"
      if ($content -notmatch $pattern) {
        Report-Drift "$($p.Name) profile missing $($b.Label) block." @("fix: .\setup-windows.ps1")
        continue
      }
      $expected = Get-ManagedBlockText -Path $Config.SetupScript -FunctionName $b.Func
      if ($expected -and $Matches[0].Trim() -ne $expected) {
        Report-Drift "$($p.Name) profile has an outdated $($b.Label) block." @(
          "fix: .\setup-windows.ps1 (rewrites the block in place)"
        )
      }
    }
    # mise wraps the prompt function that exists when its block runs. A Starship
    # line after the block replaces that wrapper, and the per-folder env stops applying.
    if ($setup.InstallMise) {
      $miseAt = $content.IndexOf("# --- devbox: mise")
      if ($miseAt -ge 0 -and $content.LastIndexOf("starship init") -gt $miseAt) {
        Report-Drift "$($p.Name) profile runs Starship after the mise block, so mise's per-folder env never applies." @(
          "fix: move the Starship line above '# --- devbox: mise' in $($p.Path)"
        )
      }
    }
    # Only the last prompt engine to initialise wins; a second one is wasted startup
    # time at best, and a broken command at worst once its binary is uninstalled.
    if ($setup.Starship.Configure -and $content -match 'oh-my-posh') {
      Report-Drift "$($p.Name) profile initialises oh-my-posh as well as Starship." @(
        "fix: remove the oh-my-posh line from $($p.Path)",
        "keep it instead: set `$Config.Starship.Configure = `$false in setup-windows.ps1"
      )
    }
  }

  # ~/.wslconfig — each key setup manages, the same way Ensure-WSLConfigFile
  # resolves it ($null memory/processors auto-detect; any other $null is left alone).
  $wslConfPath = Join-Path $env:USERPROFILE ".wslconfig"
  if (Test-Path $wslConfPath) {
    $wslLines = @(Get-Content $wslConfPath)
    $wc = $setup.WslConfig
    $cs = Get-CimInstance Win32_ComputerSystem
    $want = [ordered]@{
      "wsl2.memory"                    = if ($wc.memory) { "$($wc.memory)" } else { "$([Math]::Max(2, [Math]::Floor($cs.TotalPhysicalMemory / 1GB * 0.75)))GB" }
      "wsl2.processors"                = if ($wc.processors) { "$($wc.processors)" } else { "$([Math]::Max(1, [int]$cs.NumberOfLogicalProcessors))" }
      "wsl2.swap"                      = if ($null -ne $wc.swap) { "$($wc.swap)" } else { $null }
      "wsl2.networkingMode"            = $wc.networkingMode
      "experimental.autoMemoryReclaim" = $wc.autoMemoryReclaim
    }
    foreach ($k in $want.Keys) {
      if (-not $want[$k]) { continue }
      $section, $key = $k -split '\.', 2
      $have = Get-IniValue -Lines $wslLines -Section $section -Key $key
      if ($have -ne $want[$k]) {
        $shown = if ($null -eq $have) { "missing" } else { "'$have'" }
        Report-Drift ".wslconfig [$section] $key is $shown, setup wants '$($want[$k])'." @("fix: .\setup-windows.ps1, then wsl --shutdown")
      } else { Report-Ok ".wslconfig [$section] $key = $have." }
    }
  } else {
    Report-Drift ".wslconfig missing." @("fix: .\setup-windows.ps1")
  }

  # Dev Drive package-cache env vars.
  $dd = $setup.DevDrivePackageCaches
  if ($dd.Configure) {
    $expectVars = @{}
    if ($dd.Npm)   { $expectVars["npm_config_cache"] = (Join-Path $dd.Root "npm") }
    if ($dd.NuGet) {
      $expectVars["NUGET_PACKAGES"]           = (Join-Path $dd.Root "nuget\packages")
      $expectVars["NUGET_HTTP_CACHE_PATH"]    = (Join-Path $dd.Root "nuget\http")
      $expectVars["NUGET_PLUGINS_CACHE_PATH"] = (Join-Path $dd.Root "nuget\plugins")
    }
    foreach ($name in $expectVars.Keys) {
      $cur = [Environment]::GetEnvironmentVariable($name, "User")
      if ($cur -ne $expectVars[$name]) {
        Report-Drift "env $name = '$cur' (expected '$($expectVars[$name])')." @("fix: .\setup-windows.ps1")
      }
    }
  }

  # Default editor: EDITOR/VISUAL user env (git core.editor is checked with the git keys).
  if ($setup.Editor) {
    foreach ($name in @("EDITOR", "VISUAL")) {
      $cur = [Environment]::GetEnvironmentVariable($name, "User")
      if ($cur -ne $setup.Editor) {
        Report-Drift "env $name = '$cur' (expected '$($setup.Editor)')." @("fix: .\setup-windows.ps1")
      }
    }
  }

  # Per-folder AZURE_CONFIG_DIR support: one shared az extension dir, and azd
  # signing in through az so it follows the folder's config dir too.
  if ($setup.AzureCli.SharedExtensionDir -and (@($setup.CloudCLIs) -contains "Microsoft.AzureCLI")) {
    $want = Join-Path $env:USERPROFILE ".azure\cliextensions"
    $cur = [Environment]::GetEnvironmentVariable("AZURE_EXTENSION_DIR", "User")
    if ($cur -ne $want) {
      Report-Drift "env AZURE_EXTENSION_DIR = '$cur' (expected '$want') — every AZURE_CONFIG_DIR needs its own az extensions." @("fix: .\setup-windows.ps1")
    }
  }
  if ($setup.AzureCli.AzdUseAzCliAuth -and (@($setup.CloudCLIs) -contains "Microsoft.Azd") -and (Test-Command "azd")) {
    $azdAuth = (& azd config get auth.useAzCliAuth 2>$null | Out-String).Trim().Trim('"')
    if ($azdAuth -ne "true") {
      Report-Drift "azd keeps a login of its own (auth.useAzCliAuth = '$azdAuth'), so it ignores the folder's AZURE_CONFIG_DIR." @(
        "fix:  .\setup-windows.ps1",
        "keep: set `$Config.AzureCli.AzdUseAzCliAuth = `$false in setup-windows.ps1"
      )
    }
  }

  # yazi's file(1): setup points YAZI_FILE_ONE at Git's file.exe.
  if (@($setup.CliTools) -contains "sxyazi.yazi") {
    $yf = [Environment]::GetEnvironmentVariable("YAZI_FILE_ONE", "User")
    if (-not $yf -or -not (Test-Path $yf)) {
      Report-Drift "env YAZI_FILE_ONE = '$yf' (expected Git's usr\bin\file.exe) — yazi can't detect mime types." @("fix: .\setup-windows.ps1")
    }
  }

  # Git global config keys setup manages.
  if ($setup.GitConfig.Configure -and (Test-Command "git")) {
    $gitWant = @{
      "core.autocrlf"        = $setup.GitConfig.AutoCRLF
      "init.defaultBranch"   = $setup.GitConfig.DefaultBranch
      "pull.rebase"          = $setup.GitConfig.PullRebase
      "push.autoSetupRemote" = $setup.GitConfig.AutoSetupRemote
    }
    if ($setup.GitConfig.UseDelta) {
      $gitWant["core.pager"]             = "delta"
      $gitWant["interactive.diffFilter"] = "delta --color-only"
      $gitWant["delta.navigate"]         = "true"
    }
    if ($setup.Editor) { $gitWant["core.editor"] = $setup.Editor }
    foreach ($k in $gitWant.Keys) {
      $cur = (git config --global --get $k) 2>$null
      if ($cur -ne $gitWant[$k]) {
        # Quoted: values like "delta --color-only" contain spaces, and an unquoted
        # hint would be pasted as two arguments and set the wrong thing.
        Report-Drift "git $k = '$cur' (expected '$($gitWant[$k])')." @("fix: git config --global $k `"$($gitWant[$k])`"")
      }
    }
    # Identity has no single expected value (Ensure-GitIdentity keeps what is set,
    # else detects it) — only that it is set, or the first commit fails.
    foreach ($k in @("user.name", "user.email")) {
      $want = if ($k -eq "user.name") { $setup.GitConfig.UserName } else { $setup.GitConfig.UserEmail }
      $cur = (git config --global --get $k) 2>$null
      if (-not $cur) {
        Report-Drift "git $k is unset — commits will fail." @("fix: .\setup-windows.ps1 (detects it from the Entra user), or git config --global $k `"...`"")
      } elseif ($want -and $cur -ne $want) {
        Report-Drift "git $k = '$cur' (expected '$want')." @("fix: git config --global $k `"$want`"")
      }
    }
  }

  # Rancher Desktop: the defaults profile setup writes for a first start, and
  # Kubernetes' current state — drift only when setup enforces it.
  $rd = $setup.RancherDesktopConfig
  if ($rd -and $rd.Configure -and $setup.InstallRancherDesktop) {
    $root = "HKCU:\Software\Policies\Rancher Desktop\Defaults"
    $profWant = @{ "containerEngine\name" = $rd.containerEngine }
    if ($null -ne $rd.kubernetesDefault) { $profWant["kubernetes\enabled"] = [int][bool]$rd.kubernetesDefault }
    foreach ($k in $profWant.Keys) {
      $key, $name = $k -split '\\'
      $cur = Get-RegistryValue "$root\$key" $name
      if ("$cur" -ne "$($profWant[$k])") {
        Report-Drift "Rancher Desktop defaults profile $key.$name = '$cur' (expected '$($profWant[$k])') — a first start or factory reset would not get setup's defaults." @("fix: .\setup-windows.ps1")
      }
    }
    $rdSettings = @(
      (Join-Path $env:LOCALAPPDATA "rancher-desktop\settings.json"),
      (Join-Path $env:APPDATA "rancher-desktop\settings.json")
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if ($rdSettings) {
      $k8s = $null
      try { $k8s = (Get-Content $rdSettings -Raw | ConvertFrom-Json).kubernetes.enabled } catch { }
      if ($null -ne $rd.kubernetesEnabled -and $k8s -ne $rd.kubernetesEnabled) {
        Report-Drift "Rancher Desktop Kubernetes enabled = '$k8s' (setup enforces '$($rd.kubernetesEnabled)')." @(
          "fix:  .\setup-windows.ps1",
          "keep: set `$Config.RancherDesktopConfig.kubernetesEnabled = `$null in setup-windows.ps1"
        )
      } elseif ($k8s) {
        Report-Info "Rancher Desktop Kubernetes is on (k3s holds memory while Rancher Desktop runs; off: rdctl set --kubernetes.enabled=false)."
      } else {
        Report-Info "Rancher Desktop Kubernetes is off (on: rdctl set --kubernetes.enabled=true)."
      }
    }
  }
}

# ---------- Startup & services ----------
if ($Config.CheckStartup) {
  Write-Section "Startup & services"

  # --- devbox-managed autostart (drift if wrong) ---

  # Dev Drive re-attach task registered by bootstrap-windows.ps1.
  $devDriveTask = "DevboxMountDevDrive"
  $task = Get-ScheduledTask -TaskName $devDriveTask -ErrorAction SilentlyContinue
  if ($task) {
    if ($task.State -eq 'Disabled') {
      Report-Drift "Scheduled task '$devDriveTask' is disabled." @("fix: Enable-ScheduledTask -TaskName $devDriveTask")
    } else {
      Report-Ok "Scheduled task '$devDriveTask' present ($($task.State))."
    }
  } else {
    Report-Warn "Scheduled task '$devDriveTask' not found (expected only if the Dev Drive was created by bootstrap-windows.ps1)."
  }

  # ssh-agent — setup sets StartupType Automatic.
  $ssh = Get-Service -Name "ssh-agent" -ErrorAction SilentlyContinue
  if ($ssh) {
    if ($ssh.StartType -ne 'Automatic') {
      Report-Drift "ssh-agent StartupType is '$($ssh.StartType)' (expected Automatic)." @(
        "fix: Set-Service -Name ssh-agent -StartupType Automatic",
        "or rerun: .\setup-windows.ps1"
      )
    } else {
      Report-Ok "ssh-agent StartupType = Automatic (Status: $($ssh.Status))."
    }
  } else {
    Report-Warn "ssh-agent service not found (enable OpenSSH Client in Optional Features)."
  }

  # Windows sudo — setup enables it when off (any mode counts; setup keeps the user's).
  if ($setup.ContainsKey("SudoMode") -and $setup.SudoMode -and (Test-Path (Join-Path $env:SystemRoot "System32\sudo.exe"))) {
    $sudoModes = @{ 1 = "forceNewWindow"; 2 = "disableInput"; 3 = "normal" }
    $sudoState = [int](Get-RegistryValue "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo" "Enabled")
    if ($sudoState -gt 0) {
      Report-Ok "sudo enabled ($($sudoModes[$sudoState]))."
    } else {
      Report-Drift "Windows sudo is disabled." @(
        "fix:  sudo config --enable $($setup.SudoMode)   (from an elevated prompt), or rerun .\setup-windows.ps1",
        "keep: set `$Config.SudoMode = `$null in setup-windows.ps1"
      )
    }
  }

  # --- autostart inventory (informational — not counted as drift) ---
  Write-Host "  autostart inventory (informational — review, adopt into setup, or remove):" -ForegroundColor DarkGray

  # Non-Microsoft scheduled tasks that fire at logon or boot.
  try {
    $userTasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
      $_.TaskName -ne $devDriveTask -and
      $_.TaskPath -notlike '\Microsoft\*' -and
      $_.State -ne 'Disabled' -and
      @($_.Triggers | Where-Object { $_.CimClass.CimClassName -in 'MSFT_TaskLogonTrigger','MSFT_TaskBootTrigger' }).Count -gt 0
    })
    foreach ($t in $userTasks) { Report-Info "task (logon/boot): $($t.TaskPath)$($t.TaskName)" }
  } catch {}

  # Run keys (per-user + machine, incl. WOW6432Node).
  $runKeys = @(
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
  )
  foreach ($rk in $runKeys) {
    if (Test-Path $rk) {
      $props = Get-ItemProperty $rk
      foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -notmatch '^PS(Path|ParentPath|ChildName|Provider|Drive)$') {
          Report-Info "Run key [$(Split-Path $rk -Leaf)@$($rk.Split(':')[0])]: $($p.Name)"
        }
      }
    }
  }

  # Startup-folder shortcuts (user + all-users).
  $startupDirs = @(
    [Environment]::GetFolderPath('Startup'),
    (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\StartUp')
  )
  foreach ($d in $startupDirs) {
    if ($d -and (Test-Path $d)) {
      foreach ($item in Get-ChildItem $d -File -ErrorAction SilentlyContinue) {
        Report-Info "startup folder: $($item.Name)"
      }
    }
  }

  # Auto-start services running from outside %SystemRoot% (i.e. third-party).
  try {
    $sysRoot = $env:SystemRoot
    $svcs = @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object {
      $_.StartMode -eq 'Auto' -and $_.PathName -and ($_.PathName -notmatch [regex]::Escape($sysRoot))
    })
    foreach ($s in $svcs | Sort-Object Name) {
      Report-Info "auto service: $($s.Name) [$($s.State)]"
    }
  } catch {}
}

# ---------- triage ----------
# The one writing mode. Walks each category of "Extra" finding through a checkbox
# picker and folds the ticked entries into $Config.Ignore in this file. Nothing
# else is touched: the machine is left exactly as found, and the edit lands in
# git where it can be read before committing.
if ($Triage) {
  $ignore = @{
    Apps       = @($Config.Ignore.Apps)
    Extensions = @($Config.Ignore.Extensions)
    NpmGlobals = @($Config.Ignore.NpmGlobals)
    Patterns   = @($Config.Ignore.Patterns)
  }

  $rounds = @(
    @{ Key = "Apps";       Items = $script:extraApps; Label = "winget apps" },
    @{ Key = "Extensions"; Items = $script:extraExts; Label = "VS Code extensions" },
    @{ Key = "NpmGlobals"; Items = $script:extraNpm;  Label = "npm globals" }
  )

  $added = 0
  foreach ($r in $rounds) {
    $items = @($r.Items)
    if ($items.Count -eq 0) { continue }
    $title = "Extra $($r.Label) — tick the ones that are NOT drift (personal software, not dev tooling)"
    $picked = @(Select-FromList -Title $title -Items $items)
    if ($picked.Count -gt 0) {
      $ignore[$r.Key] = @(@($ignore[$r.Key]) + $picked | Where-Object { $_ } | Sort-Object -Unique)
      $added += $picked.Count
    }
  }

  if ($added -eq 0) {
    Write-Host "Nothing ticked — $(Split-Path $PSCommandPath -Leaf) left unchanged." -ForegroundColor Green
    return
  }

  Save-IgnoreList -Path $PSCommandPath -Ignore $ignore
  Write-Host "Added $added entr$(if ($added -eq 1) { 'y' } else { 'ies' }) to `$Config.Ignore in $(Split-Path $PSCommandPath -Leaf)." -ForegroundColor Green
  Write-Host "Review with: git diff $(Split-Path $PSCommandPath -Leaf)" -ForegroundColor DarkGray
  return
}

# ---------- summary ----------
Write-Host ""
if ($script:driftCount -eq 0) {
  Write-Host "No drift detected — machine matches setup." -ForegroundColor Green
} else {
  Write-Host "$($script:driftCount) drift item(s) found. Each lists a fix and (for extras) how to adopt it into setup." -ForegroundColor Yellow
}
if ($script:ignoredCount -gt 0) {
  Write-Host "$($script:ignoredCount) extra(s) silenced by `$Config.Ignore. Revisit with: .\audit-windows.ps1 -Triage" -ForegroundColor DarkGray
}
