# Reader of the restricted TOML of DESIGN.md D22, shared by
# tools/check-defaults.ps1 and bootstrap/windows.ps1: dot-source it.
#
# Subset: `[section]` headers, one-line `key = value` entries inside a section
# (value: true | false | number | "string without escapes"), and whole-line
# `#` comments. No dotted names, no trailing comments.
#
# Read-Options returns an ordered table of sections, each an ordered table of
# keys; it throws, with file and line number, at the first line outside the
# subset. Runs on Windows PowerShell 5.1 and PowerShell 7, no modules needed.

$tomlName = '[A-Za-z][A-Za-z0-9_-]*'
$tomlValue = '(true|false|-?[0-9]+(\.[0-9]+)?|"[^"\\]*")'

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

        if ($text -match "^\[($tomlName)\]$") {
            $section = $Matches[1]
            if ($options.Contains($section)) { throw "$where`: duplicate section [$section]" }
            $options[$section] = [ordered]@{}
        }
        elseif ($text -match "^($tomlName)\s*=\s*$tomlValue$") {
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
