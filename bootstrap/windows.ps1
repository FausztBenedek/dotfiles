# Delivery for Windows without nix, user level only: no administrator rights
# (DESIGN.md P3, D7). Counterpart of bootstrap/unix.sh; packages come from
# scoop, which has to be installed already (https://scoop.sh).
#
#   bootstrap/windows.ps1 [-Tool <name>[,<name>...]]
#
# Tools (none means all):
#   options  the local options file, ~/.config/dotfiles-local/options.toml
#   nvim     Neovim: the tools of the core profile (nvim/tools.toml) installed
#            with scoop, and %LOCALAPPDATA%\nvim as a junction to configs\nvim
#            (a copy where a junction cannot be made). Needs git, curl, tar, a
#            C compiler, tree-sitter 0.26.1 or newer and Neovim 0.12 or newer,
#            and says what is missing.
#
# Everything can be run again at any time. An existing local file or config
# directory is never replaced. DOTFILES_LOCAL_DIR replaces the directory of the
# local files, for tests.
#
# DRY_RUN_DOTFILES=1 changes nothing and only says, as "dry run: would ...",
# what would be done. Unset, empty or 0 is a real run; any other value is
# refused, so that a typo cannot start a real run (D31).
#
# Runs on Windows PowerShell 5.1 and PowerShell 7, no modules needed. Dot-source
# it to get the functions without running anything.
param(
    [string[]]$Tool = @('all')
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$repoDir = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $repoDir 'tools/Read-RestrictedToml.ps1')

# ---- helpers ---------------------------------------------------------------

function Test-DryRun {
    $text = $env:DRY_RUN_DOTFILES
    if ([string]::IsNullOrEmpty($text) -or $text -eq '0') { return $false }
    if ($text -eq '1') { return $true }
    throw "DRY_RUN_DOTFILES must be 1 (dry run) or 0 or unset (real run), not '$text'"
}

function Write-DryRun([string]$Text) {
    [Console]::Error.WriteLine("dry run: would $Text")
}

function Write-Problem([string]$Text) {
    [Console]::Error.WriteLine("bootstrap: $Text")
}

# What a scoop install puts on PATH of the user, but not of this process.
function Add-PackageDirectoriesToPath {
    $scoopRoot = if ($env:SCOOP) { $env:SCOOP } else { Join-Path $env:USERPROFILE 'scoop' }
    $directories = @(Join-Path $scoopRoot 'shims')
    if (Get-Command npm -CommandType Application -ErrorAction SilentlyContinue) {
        $npmPrefix = (& npm prefix --global 2>$null)
        if ($npmPrefix) { $directories += $npmPrefix }
    }
    foreach ($directory in $directories) {
        if ((Test-Path -LiteralPath $directory) -and (($env:PATH -split ';') -notcontains $directory)) {
            $env:PATH = "$directory;$env:PATH"
        }
    }
}

# Runs the command with its output on stderr (stdout is for what this script
# reports). Windows PowerShell 5.1 turns what a native command writes to stderr
# into errors, which would end the script.
function Invoke-Logged([scriptblock]$Command) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Command *>&1 | ForEach-Object { [Console]::Error.WriteLine($_) } }
    finally { $ErrorActionPreference = $previous }
}

# Succeeds if any of the programs in the text (names separated by spaces) is on
# PATH. Applications only: in Windows PowerShell 5.1 `curl` is an alias.
function Test-AnyCommand([string]$Names) {
    foreach ($commandName in ($Names -split ' ')) {
        if (Get-Command $commandName -CommandType Application -ErrorAction SilentlyContinue) { return $true }
    }
    return $false
}

function Test-VersionAtLeast([string]$Have, [string]$Need) {
    $haveParts = @($Have -split '\.' | ForEach-Object { [int]$_ })
    $needParts = @($Need -split '\.' | ForEach-Object { [int]$_ })
    for ($index = 0; $index -lt 3; $index++) {
        $haveNumber = if ($index -lt $haveParts.Count) { $haveParts[$index] } else { 0 }
        $needNumber = if ($index -lt $needParts.Count) { $needParts[$index] } else { 0 }
        if ($haveNumber -gt $needNumber) { return $true }
        if ($haveNumber -lt $needNumber) { return $false }
    }
    return $true
}

# The first x.y.z in the first line the command prints, or $null.
function Get-ToolVersion([string]$Command, [string[]]$Arguments) {
    $firstLine = @(& $Command @Arguments 2>$null)[0]
    if ($firstLine -match '(\d+\.\d+(\.\d+)?)') { return $Matches[1] }
    return $null
}

# ---- local options ---------------------------------------------------------

function Get-LocalConfigDir {
    if ($env:DOTFILES_LOCAL_DIR) { return $env:DOTFILES_LOCAL_DIR }
    return (Join-Path (Join-Path $env:USERPROFILE '.config') 'dotfiles-local')
}

# Creates the local file of the tool from its example, unless there is one.
function New-LocalConfig([string]$ToolName) {
    $exampleFile = Join-Path $repoDir "tools/example-configs/$ToolName.example.toml"
    $localFile = Join-Path (Get-LocalConfigDir) "$ToolName.toml"
    if (-not (Test-Path -LiteralPath $exampleFile)) {
        Write-Problem "no example at $exampleFile"
        return $false
    }
    if (Test-Path -LiteralPath $localFile) {
        Write-Host "exists:  $localFile"
        return $true
    }
    if (Test-DryRun) {
        Write-DryRun "create $localFile from $exampleFile"
        return $true
    }
    New-Item -ItemType Directory -Force -Path (Get-LocalConfigDir) | Out-Null
    $header = @(
        '# Created by bootstrap/windows.ps1 from the example at',
        "#   $exampleFile",
        '# That file documents every setting and stays the reference.',
        ''
    )
    Set-Content -LiteralPath $localFile -Encoding UTF8 -Value ($header + (Get-Content -LiteralPath $exampleFile -Encoding UTF8))
    Write-Host "created: $localFile"
    return $true
}

function Initialize-Options {
    return (New-LocalConfig 'options')
}

# ---- neovim ----------------------------------------------------------------

# The tools of the core profile in nvim/tools.toml, in file order.
function Get-NvimCoreTools {
    $sections = Read-Options (Join-Path $repoDir 'nvim/tools.toml')
    foreach ($toolName in $sections.Keys) {
        $section = $sections[$toolName]
        if ($section['profile'] -ne 'core') { continue }
        if ($section.Contains('only') -and $section['only'] -eq 'linux') { continue }
        [pscustomobject]@{
            Name      = $toolName
            Exe       = if ($section.Contains('exe')) { $section['exe'] } else { $toolName }
            Package   = if ($section.Contains('scoop')) { $section['scoop'] } else { $null }
            Npm       = if ($section.Contains('npm')) { $section['npm'] } else { $null }
            CheckOnly = $section.Contains('check_only') -and $section['check_only'] -eq $true
        }
    }
}

function Get-NvimFix([string]$ToolName) {
    switch ($ToolName) {
        'c-compiler' { 'install one, for example: scoop install gcc' }
        'tree-sitter' { 'install the tree-sitter CLI (0.26.1 or newer) with scoop, not with npm' }
        'neovim' { 'install Neovim 0.12 or newer: scoop install neovim' }
        default { 'install it, for example with scoop' }
    }
}

# Installs the core tools that are missing and checks the hard requirements, as
# bootstrap_nvim of unix.sh does. Returns $false if one is not met.
function Install-NvimTools {
    $hardRequirements = @('git', 'tree-sitter', 'c-compiler', 'curl', 'tar', 'neovim')
    $dryRun = Test-DryRun
    $tools = @(Get-NvimCoreTools)
    if ($tools.Count -eq 0) {
        Write-Problem "no tools found in $repoDir/nvim/tools.toml"
        return $false
    }

    Add-PackageDirectoriesToPath
    $hasScoop = [bool](Get-Command scoop -ErrorAction SilentlyContinue)
    if (-not $hasScoop) {
        Write-Problem 'scoop is not installed (https://scoop.sh); it installs the tools'
    }

    $npmPackages = @()
    foreach ($tool in $tools) {
        $isHardRequirement = $hardRequirements -contains $tool.Name
        if (Test-AnyCommand $tool.Exe) {
            Write-Host "ok:      $($tool.Name)"
        }
        elseif ($tool.CheckOnly -or ($isHardRequirement -and -not $tool.Package)) {
            # reported below, with the hard requirements
        }
        elseif ($tool.Package -and $hasScoop) {
            if ($dryRun) {
                Write-DryRun "run: scoop install $($tool.Package)"
            }
            else {
                Invoke-Logged { scoop install $tool.Package }
                Add-PackageDirectoriesToPath
                # What scoop reports is not reliable; look for the program.
                if (Test-AnyCommand $tool.Exe) { Write-Host "installed: $($tool.Name)" }
                else { Write-Host "failed:  $($tool.Name) (scoop install $($tool.Package))" }
            }
        }
        elseif ($tool.Npm -and $hasScoop) {
            $npmPackages += $tool.Npm
        }
        elseif (-not $hasScoop) {
            Write-Host "missing:  $($tool.Name) (nothing here installs it)"
        }
        else {
            Write-Host "not installed (no package): $($tool.Name)"
        }
    }

    # After the loop: the npm packages need npm, which may have been installed in it.
    foreach ($npmPackage in $npmPackages) {
        if ($dryRun) {
            Write-DryRun "run: npm install --global $npmPackage"
        }
        elseif (Get-Command npm -CommandType Application -ErrorAction SilentlyContinue) {
            Invoke-Logged { npm install --global $npmPackage }
            Add-PackageDirectoriesToPath
            if (Test-AnyCommand $npmPackage) { Write-Host "installed: $npmPackage (npm)" }
            else { Write-Host "not installed (npm failed): $npmPackage" }
        }
        else {
            Write-Host "not installed (npm failed): $npmPackage"
        }
    }

    # What cannot work without: say how to fix each. A dry run does not install,
    # so a tool it would install is not missing.
    $requirementsAreMet = $true
    foreach ($tool in $tools) {
        if ($hardRequirements -notcontains $tool.Name) { continue }
        if (-not (Test-AnyCommand $tool.Exe)) {
            if ($dryRun -and -not $tool.CheckOnly -and $tool.Package) { continue }
            Write-Problem "missing: $($tool.Name); $(Get-NvimFix $tool.Name)"
            $requirementsAreMet = $false
        }
        elseif ($tool.Name -eq 'tree-sitter') {
            $version = Get-ToolVersion 'tree-sitter' @('--version')
            if (-not $version -or -not (Test-VersionAtLeast $version '0.26.1')) {
                Write-Problem "tree-sitter $version is too old, 0.26.1 or newer is needed; $(Get-NvimFix 'tree-sitter')"
                $requirementsAreMet = $false
            }
        }
        elseif ($tool.Name -eq 'neovim') {
            $version = Get-ToolVersion 'nvim' @('--version')
            if (-not $version -or -not (Test-VersionAtLeast $version '0.12')) {
                Write-Problem "Neovim $version is too old, 0.12 or newer is needed; $(Get-NvimFix 'neovim')"
                $requirementsAreMet = $false
            }
        }
    }
    return $requirementsAreMet
}

# Where Neovim looks for its config.
function Get-NvimConfigDir {
    if ($env:XDG_CONFIG_HOME) { return (Join-Path $env:XDG_CONFIG_HOME 'nvim') }
    return (Join-Path $env:LOCALAPPDATA 'nvim')
}

# Links the config directory to configs\nvim with a junction, which needs no
# administrator rights, so that the config stays the checkout's own files and
# can be edited. Where a junction cannot be made, the config is copied and has
# to be copied again after a change. Anything else already at that place is
# somebody's choice and is never replaced.
function Install-NvimConfig {
    $configDir = Get-NvimConfigDir
    $sourceDir = Join-Path $repoDir 'configs/nvim'
    if (-not (Test-Path -LiteralPath $sourceDir)) {
        Write-Problem "no config at $sourceDir"
        return $false
    }

    $existing = Get-Item -LiteralPath $configDir -Force -ErrorAction SilentlyContinue
    if ($existing) {
        $target = if ($existing.PSObject.Properties['Target']) { @($existing.Target)[0] } else { $null }
        if ($existing.LinkType -eq 'Junction' -and $target -and ((Resolve-Path -LiteralPath $target).Path -eq (Resolve-Path -LiteralPath $sourceDir).Path)) {
            Write-Host "ok:      $configDir -> $sourceDir"
        }
        else {
            Write-Host "exists:  $configDir (not a junction to $sourceDir, so it is left alone)"
        }
        return $true
    }

    if (Test-DryRun) {
        Write-DryRun "link $configDir to $sourceDir"
        return $true
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $configDir) | Out-Null
    try {
        New-Item -ItemType Junction -Path $configDir -Target $sourceDir | Out-Null
        Write-Host "linked:  $configDir -> $sourceDir"
    }
    catch {
        Copy-Item -LiteralPath $sourceDir -Destination $configDir -Recurse
        Write-Host "copied:  $sourceDir to $configDir (no junction: $($_.Exception.Message)); copy again after a change"
    }
    return $true
}

function Initialize-Nvim {
    $toolsAreOk = Install-NvimTools
    $configIsOk = Install-NvimConfig
    return ($toolsAreOk -and $configIsOk)
}

# ---- running it ------------------------------------------------------------

function Invoke-Bootstrap([string[]]$Names) {
    $known = [ordered]@{ options = ${function:Initialize-Options}; nvim = ${function:Initialize-Nvim} }
    $selected = if ($Names -contains 'all') { @($known.Keys) } else { $Names }

    # Every name is checked before anything runs.
    foreach ($name in $selected) {
        if (-not $known.Contains($name)) { Write-Problem "unknown tool '$name'"; return $false }
    }
    $allSucceeded = $true
    foreach ($name in $selected) {
        if (-not (& $known[$name])) { $allSucceeded = $false }
    }
    return $allSucceeded
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not (Invoke-Bootstrap $Tool)) { exit 1 }
}
