<#
.SYNOPSIS
Adds a "psq" function to the current user's PowerShell profile.

.DESCRIPTION
Safely creates the parent directory and profile file if needed, then appends
the alias block unless it is already present.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$profilePath = $PROFILE.CurrentUserCurrentHost
$helperRoot = $PSScriptRoot
$helperPath = Join-Path $helperRoot "psq.ps1"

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

$marker = "# psq helper: psq alias"
$existingProfile = [System.IO.File]::ReadAllText($profilePath)
if ($existingProfile -match [regex]::Escape($marker)) {
    Write-Host "The 'psq' function is already installed in '$profilePath'."
    exit
}

$rootLiteral = "'" + $helperRoot.Replace("'", "''") + "'"
$block = @"

$marker
`$psqHelperRoot = $rootLiteral
function psq {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = `$true, Position = 0)]
        [string]`$Prompt,
        [Parameter(Position = 1)]
        [string]`$Model = "ps-helper-1.5b-q8",
        [string]`$System = "",
        [string]`$Endpoint = "http://localhost:11434/api/generate",
        [switch]`$Save,
        [double]`$Temperature = 0.2,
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
"@

[System.IO.File]::AppendAllText(
    $profilePath,
    $block + [Environment]::NewLine,
    (New-Object System.Text.UTF8Encoding($false))
)

Write-Host "Added 'psq' to '$profilePath'. Restart PowerShell or run '. `"$profilePath`"' to load it."
