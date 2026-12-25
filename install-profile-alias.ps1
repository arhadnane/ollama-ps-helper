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

$sourceText = [System.IO.File]::ReadAllText($helperPath)
if ($sourceText -notmatch '(?m)^\.VERSION\s+([0-9]+(?:\.[0-9]+){1,3})\s*$') {
    throw "Could not determine the psq version from '$helperPath'."
}
$sourceVersion = $Matches[1]

function Show-PsqUpdatePrompt {
    param(
        [string]$InstalledVersion,
        [string]$AvailableVersion
    )

    if (-not [string]::IsNullOrWhiteSpace($InstalledVersion)) {
        $message = "psq $InstalledVersion est deja installe. Une autre version ($AvailableVersion) est disponible.`n`nMettre a jour l'installation actuelle?"
    }
    else {
        $message = "Une installation existante de psq a ete trouvee, mais sa version est inconnue. Version disponible : $AvailableVersion.`n`nMettre a jour l'installation?"
    }

    if ($env:OS -eq "Windows_NT") {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
            $result = [System.Windows.Forms.MessageBox]::Show(
                $message,
                "Mise a jour psq",
                [System.Windows.Forms.MessageBoxButtons]::YesNo,
                [System.Windows.Forms.MessageBoxIcon]::Question
            )
            return $result -eq [System.Windows.Forms.DialogResult]::Yes
        }
        catch {
            # Fall through to console confirmation if WinForms cannot be displayed.
        }
    }

    $answer = Read-Host "$message [Y/N]"
    return $answer -match '(?i)^(?:y(?:es)?|o(?:ui)?)$'
}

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
    $installedVersion = $null
    if ($existingProfile -match '(?m)^# psq helper version:\s*([0-9]+(?:\.[0-9]+){1,3})\s*$') {
        $installedVersion = $Matches[1]
    }

    if (-not [string]::IsNullOrWhiteSpace($installedVersion) -and [version]$installedVersion -eq [version]$sourceVersion) {
        Write-Host "psq $sourceVersion is already installed and is up to date."
        exit
    }

    if (-not (Show-PsqUpdatePrompt -InstalledVersion $installedVersion -AvailableVersion $sourceVersion)) {
        Write-Host "Update cancelled."
        exit
    }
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
# psq helper version: $sourceVersion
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
