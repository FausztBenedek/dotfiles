# Windows counterpart of start.sh: starts Neovim headless the way a user's first
# start goes, in a scratch directory for data, state and cache, and checks the
# result (core profile, after bootstrap/windows.ps1).
#
#   nvim/tests/start.ps1 [-Checkout]
#
# -Checkout uses configs/nvim of this checkout instead of what Neovim finds by
# itself (%LOCALAPPDATA%\nvim, linked by the bootstrap).
#
# Runs on Windows PowerShell 5.1 and PowerShell 7.
param(
    [switch]$Checkout
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$testsDir = $PSScriptRoot
$repoDir = (Resolve-Path (Join-Path $testsDir '../..')).Path
$parsersToCheck = @('json', 'xml', 'yaml', 'toml', 'markdown', 'markdown_inline', 'bash', 'lua')

# The functions of the bootstrap (nothing runs: -Tool names no tool, and it is not run when dot-sourced).
# Its parameter is a variable of this script now, so $Tool is not used below.
. (Join-Path $repoDir 'bootstrap/windows.ps1') -Tool none
Add-PackageDirectoriesToPath

$scratchDir = Join-Path ([System.IO.Path]::GetTempPath()) ("nvim-start-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $scratchDir | Out-Null
$env:XDG_DATA_HOME = Join-Path $scratchDir 'data'
$env:XDG_STATE_HOME = Join-Path $scratchDir 'state'
$env:XDG_CACHE_HOME = Join-Path $scratchDir 'cache'
$env:DOTFILES_LOCAL_DIR = Join-Path $scratchDir 'local'
New-Item -ItemType Directory -Path $env:DOTFILES_LOCAL_DIR | Out-Null
# Java is off: the plugin downloads a server of hundreds of megabytes at startup.
Set-Content -LiteralPath (Join-Path $env:DOTFILES_LOCAL_DIR 'nvim.lua') -Value 'return { java = false }'
$env:NVIM_LOG_FILE = Join-Path $scratchDir 'nvim.log'
if ($Checkout) {
    $configHome = Join-Path $scratchDir 'config'
    New-Item -ItemType Directory -Path $configHome | Out-Null
    New-Item -ItemType Junction -Path (Join-Path $configHome 'nvim') -Target (Join-Path $repoDir 'configs/nvim') | Out-Null
    $env:XDG_CONFIG_HOME = $configHome
}
# The nix packages set these; a stray one would turn the core start into a full one.
foreach ($variable in 'DOTFILES_NVIM_PROFILE', 'TREESITTER_PARSERS', 'NIX_MANAGED_NEOVIM_PLUGINS', 'BLINK_CMP_PATH', 'MARKDOWN_PREVIEW_PATH', 'DEBUGPY_PYTHON') {
    Remove-Item "Env:$variable" -ErrorAction SilentlyContinue
}

$outputFile = Join-Path $scratchDir 'output'

function Stop-Start([string]$Message) {
    [Console]::Error.WriteLine("start.ps1: $Message")
    exit 1
}

# Runs Neovim headless with the arguments; the output is in $outputFile.
function Invoke-Nvim([string[]]$Arguments) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue' # Windows PowerShell 5.1 makes errors of what stderr gets
    try { & nvim --headless @Arguments *>&1 | ForEach-Object { "$_" } | Set-Content -LiteralPath $outputFile }
    finally { $ErrorActionPreference = $previous }
    if ($LASTEXITCODE -ne 0) {
        Get-Content -LiteralPath $outputFile -Tail 40 | ForEach-Object { [Console]::Error.WriteLine($_) }
        Stop-Start "nvim $($Arguments -join ' ') ended with status $LASTEXITCODE"
    }
}

# Plugin installation prints a lot; only Lua errors matter there.
function Assert-NoErrorsInOutput([string]$Step) {
    $errors = @(Select-String -LiteralPath $outputFile -Pattern '^Error|^E\d+:|Error in ' -ErrorAction SilentlyContinue)
    if ($errors.Count -gt 0) {
        $errors | ForEach-Object { [Console]::Error.WriteLine($_.Line) }
        Stop-Start "${Step}: errors in the output (above)"
    }
}

Write-Host 'first start'
Invoke-Nvim @('+qa!')
Assert-NoErrorsInOutput 'first start'

Write-Host "installing parsers: $($parsersToCheck -join ' ')"
$parserList = ($parsersToCheck | ForEach-Object { "'$_'" }) -join ','
Invoke-Nvim @("+lua local task = require('nvim-treesitter').install({$parserList}); assert(task:wait(600000))", '+qa!')
Assert-NoErrorsInOutput 'parser installation'

Write-Host 'second start'
Invoke-Nvim @('+qa!')
# The parsers that were not installed above are installed in the background now,
# and say so; how far they get before Neovim ends is not up to the test.
Assert-NoErrorsInOutput 'second start'

Write-Host 'check.lua'
$env:EXPECTED_PROFILE = 'core'
$env:EXPECTED_PARSERS = $parsersToCheck -join ' '
Invoke-Nvim @("+luafile $(Join-Path $testsDir 'check.lua' | ForEach-Object { $_ -replace '\\', '/' })")

Write-Host 'tools'
$missingTools = @()
foreach ($coreTool in @(Get-NvimCoreTools)) {
    # A tool without a package for scoop is not expected.
    if (-not $coreTool.Package -and -not $coreTool.Npm -and -not $coreTool.CheckOnly) {
        Write-Host "skipped (no package): $($coreTool.Name)"
        continue
    }
    if (-not (Test-AnyCommand $coreTool.Exe)) { $missingTools += $coreTool.Name }
}
if ($missingTools.Count -gt 0) { Stop-Start "not on PATH: $($missingTools -join ' ')" }

Remove-Item -LiteralPath $scratchDir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host 'start.ps1: core profile ok'
