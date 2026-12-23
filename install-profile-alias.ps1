<#
.SYNOPSIS
Adds a psq function to the current user's PowerShell profile.
#>
[CmdletBinding()]
param(
    [switch]$Force,
    [string]$ProfilePath
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProfilePath)) { $ProfilePath = $PROFILE.CurrentUserCurrentHost }
$helperRoot = $PSScriptRoot
$helperPath = Join-Path $helperRoot "psq.ps1"
if (-not (Test-Path -LiteralPath $helperPath -PathType Leaf)) { throw "Could not find psq.ps1 in '$helperRoot'." }

$profileDirectory = Split-Path -Parent $ProfilePath
if (-not [string]::IsNullOrEmpty($profileDirectory) -and -not (Test-Path -LiteralPath $profileDirectory)) {
    New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $ProfilePath -PathType Leaf)) { New-Item -ItemType File -Path $ProfilePath -Force | Out-Null }

$marker = "# psq helper: psq alias"
$endMarker = "# end psq helper"
$existingProfile = [System.IO.File]::ReadAllText($ProfilePath)
$markerIndex = $existingProfile.IndexOf($marker, [System.StringComparison]::Ordinal)
if ($markerIndex -ge 0 -and -not $Force) {
    Write-Host "The 'psq' function is already installed in '$ProfilePath'. Use -Force to replace it."
    exit
}

if ($markerIndex -ge 0) {
    $endIndex = $existingProfile.IndexOf($endMarker, $markerIndex, [System.StringComparison]::Ordinal)
    if ($endIndex -ge 0) {
        $endIndex += $endMarker.Length
        while ($endIndex -lt $existingProfile.Length -and $existingProfile[$endIndex] -in "`r", "`n") { $endIndex++ }
        $existingProfile = $existingProfile.Substring(0, $markerIndex) + $existingProfile.Substring($endIndex)
    }
    else {
        $existingProfile = $existingProfile.Substring(0, $markerIndex)
    }
}

$rootLiteral = "'" + $helperRoot.Replace("'", "''") + "'"
$block = @"

$marker
`$psqHelperRoot = $rootLiteral
function psq {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = `$true, Position = 0)]
        [Alias("p")]
        [string]`$Prompt,
        [Parameter(Position = 1)]
        [Alias("m")]
        [string]`$Model = "a-adnane/ps-helper-1.5b-q8",
        [Alias("s")]
        [string]`$System = "",
        [Alias("ep")]
        [string]`$Endpoint = "http://localhost:11434/api/generate",
        [Alias("sv")]
        [switch]`$Save,
        [Alias("t")]
        [double]`$Temperature = 0.1,
        [Alias("c")]
        [switch]`$Command,
        [Alias("e")]
        [switch]`$Execute
    )

    `$params = @{
        Prompt = `$Prompt
        Model = `$Model
        System = `$System
        Endpoint = `$Endpoint
        Save = `$Save
        Temperature = `$Temperature
        Command = `$Command
        Execute = `$Execute
    }
    & (Join-Path `$psqHelperRoot "psq.ps1") @params
}
Set-Alias -Name sq -Value psq -Scope Global
$endMarker
"@

$utf8 = New-Object System.Text.UTF8Encoding($false)
$separator = ""
if ($existingProfile.Length -gt 0 -and -not $existingProfile.EndsWith("`n")) { $separator = [Environment]::NewLine }
[System.IO.File]::WriteAllText($ProfilePath, $existingProfile.TrimEnd() + $separator + $block.TrimStart() + [Environment]::NewLine, $utf8)
Write-Host "Added 'psq' to '$ProfilePath'. Restart PowerShell or dot-source the profile to load it."
