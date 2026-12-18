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

$name = '[A-Za-z][A-Za-z0-9_-]*'
$value = '(true|false|-?[0-9]+(\.[0-9]+)?|"[^"\\]*")'

function ConvertTo-OptionValue([string]$Text) {
    if ($Text -eq 'true') { return $true }
    if ($Text -eq 'false') { return $false }
    if ($Text.StartsWith('"')) { return $Text.Substring(1, $Text.Length - 2) }
    return [double]::Parse($Text, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Read-Options([string]$File) {
    $options = [ordered]@{}
    $section = $null
    $lineNumber = 0

    foreach ($line in @(Get-Content -LiteralPath $File -Encoding UTF8)) {
        $lineNumber++
        $text = $line.Trim()
        $where = "${File}:${lineNumber}"

        if ($text -eq '' -or $text.StartsWith('#')) { continue }

        if ($text -match "^\[($name)\]$") {
            $section = $Matches[1]
            if ($options.Contains($section)) { throw "$where`: duplicate section [$section]" }
            $options[$section] = [ordered]@{}
        }
        elseif ($text -match "^($name)\s*=\s*$value$") {
            $key = $Matches[1]
            if ($null -eq $section) { throw "$where`: key '$key' outside a [section]" }
            if ($options[$section].Contains($key)) { throw "$where`: duplicate key '$section.$key'" }
            $options[$section][$key] = ConvertTo-OptionValue $Matches[2]
        }
        else {
            throw "$where`: outside the restricted TOML subset: $line"
        }
    }

    return $options
}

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
