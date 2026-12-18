# Reads defaults/options.toml the way the Windows bootstrap will (restricted
# TOML, DESIGN.md P2a) and fails if
#   - a line is outside the subset, or
#   - an `enable` option is not `false` (D13).
#
# Subset: `[section]` headers, one-line `key = value` entries inside a section
# (value: true | false | number | "string without escapes"), and whole-line
# `#` comments. No dotted names, no trailing comments.
#
# Runs on Windows PowerShell 5.1 and PowerShell 7, no modules needed.
param(
    [string]$Path = (Join-Path $PSScriptRoot '../defaults/options.toml')
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

# The reader is shared with bootstrap/windows.ps1.
. (Join-Path $PSScriptRoot 'Read-RestrictedToml.ps1')

$options = Read-Options $Path

if ($options.Count -eq 0) { Write-Host 'no options defined yet' }

foreach ($section in $options.Keys) {
    foreach ($key in $options[$section].Keys) {
        $optionValue = $options[$section][$key]
        Write-Host "$section.$key = $optionValue"
        if ($key -eq 'enable' -and -not ($optionValue -is [bool] -and -not $optionValue)) {
            throw "$section.enable must be false in the defaults (D13)"
        }
    }
}

Write-Host "ok: $Path"
