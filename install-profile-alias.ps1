<#
.SYNOPSIS
Adds or updates the "psq" function in the current user's PowerShell profile.

.DESCRIPTION
Safely creates the parent directory and profile file if needed, then appends
the psq wrapper block. Use -Force to replace an existing installed block.
#>
[CmdletBinding()]
param(
    [switch]$Force
)

$ErrorActionPreference = "Stop"
$profilePath = $PROFILE.CurrentUserCurrentHost
$helperRoot  = $PSScriptRoot
$helperPath  = Join-Path $helperRoot "psq.ps1"

if (-not (Test-Path -LiteralPath $helperPath -PathType Leaf)) {
    throw "Could not find psq.ps1 in '$helperRoot'."
}

$profileDirectory = Split-Path -Parent $profilePath
if (-not [string]::IsNullOrEmpty($profileDirectory) -and -not (Test-Path -LiteralPath $profileDirectory)) {
    New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null
}

if (-not (Test-Path -LiteralPath $profilePath -PathType Leaf)) {
    New-Item -ItemType File -Path $profilePath -Force | Out-Null
}

$startMarker = "# psq helper: psq alias"
$endMarker   = "# end psq helper"
$rootLiteral = "'" + $helperRoot.Replace("'", "''") + "'"

$block = @"
$startMarker
`$psqHelperRoot = $rootLiteral
function psq {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = `$true, Position = 0)]
        [string]`$Prompt,
        [Parameter(Position = 1)]
        [string]`$Model = "a-adnane/ps-helper-1.5b-q8",
        [string]`$System = "",
        [string]`$Endpoint = "http://localhost:11434/api/generate",
        [switch]`$Save,
        [double]`$Temperature = 0.1,
        [switch]`$Command,
        [switch]`$Execute
    )

    & (Join-Path `$psqHelperRoot "psq.ps1") `
        -Prompt `$Prompt `
        -Model `$Model `
        -System `$System `
        -Endpoint `$Endpoint `
        -Save:`$Save `
        -Temperature `$Temperature `
        -Command:`$Command `
        -Execute:`$Execute
}
$endMarker
"@

$utf8NoBom       = New-Object System.Text.UTF8Encoding($false)
$existingProfile = [System.IO.File]::ReadAllText($profilePath)

if ($existingProfile -match [regex]::Escape($startMarker)) {
    if (-not $Force) {
        Write-Host "The 'psq' function is already installed in '$profilePath'. Use -Force to update it."
        exit
    }

    $patternWithEnd = "(?s)\r?\n?$([regex]::Escape($startMarker)).*?$([regex]::Escape($endMarker))\r?\n?"
    if ($existingProfile -match $patternWithEnd) {
        $updatedProfile = [regex]::Replace($existingProfile, $patternWithEnd, [Environment]::NewLine + $block + [Environment]::NewLine)
    }
    else {
        $patternLegacy = "(?s)\r?\n?$([regex]::Escape($startMarker)).*?function\s+psq\s*\{.*?\n\}\r?\n?"
        if ($existingProfile -match $patternLegacy) {
            $updatedProfile = [regex]::Replace($existingProfile, $patternLegacy, [Environment]::NewLine + $block + [Environment]::NewLine)
        }
        else {
            throw "Found '$startMarker' in '$profilePath', but could not safely locate the end of the existing block. Please remove it manually and re-run."
        }
    }

    [System.IO.File]::WriteAllText($profilePath, $updatedProfile, $utf8NoBom)
    Write-Host "Updated 'psq' in '$profilePath'. Restart PowerShell or run '. `"$profilePath`"' to load it."
    exit
}

[System.IO.File]::AppendAllText(
    $profilePath,
    [Environment]::NewLine + $block + [Environment]::NewLine,
    $utf8NoBom
)

Write-Host "Added 'psq' to '$profilePath'. Restart PowerShell or run '. `"$profilePath`"' to load it."
