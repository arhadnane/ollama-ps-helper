<#
.SYNOPSIS
Queries a local Ollama model as a Windows PowerShell assistant.

.DESCRIPTION
Aligned with ps-helper-1.5b-q8 v2.4:
- When using a ps-helper model (default) without -System, it automatically injects
  the live [CTX: ps=..., admin=..., cwd=...] header, sends no SYSTEM prompt, parses
  strict JSON output, and enforces a deterministic RegEx + -WhatIf safety check.
- When using another -Model or an explicit -System prompt, it falls back cleanly
  to standard text/command mode (with optional -Command extraction).

.EXAMPLE
.\psq.ps1 "Show the network adapters and their status"

.EXAMPLE
.\psq.ps1 "Quel est le fuseau horaire de ce PC ?" -Execute

.EXAMPLE
.\psq.ps1 "Summarize quantum tunneling" -Model "qwen2.5:1.5b"

.EXAMPLE
.\psq.ps1 "List three options" -System "Answer briefly using numbered bullets."
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)] [string]$Prompt,

    [Parameter(Position = 1)]
    [string]$Model = "a-adnane/ps-helper-1.5b-q8",

    [string]$System = "",

    [string]$Endpoint = "http://localhost:11434/api/generate",

    [switch]$Save,

    [double]$Temperature = 0.1,

    [switch]$Command,

    [switch]$Execute
)

if ($Execute -and -not$Command) {
    $Command =$true
}

# Detect ps-helper v2.4 JSON mode vs generic text fallback
$isPsHelperModel = $Model -match '(?i)ps-helper'$useJsonMode     = $isPsHelperModel -and [string]::IsNullOrWhiteSpace($System)

$effectivePrompt =$Prompt.Trim()
$effectiveSystem =$System

if ($useJsonMode) {
    if ($effectivePrompt -notmatch '^\[CTX:') {
        $psVer   = "$($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)"
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)$cwd     = (Get-Location).Path
        $effectivePrompt = "[CTX: ps=$psVer, admin=$($isAdmin.ToString().ToLower()), cwd=$cwd]$effectivePrompt"
    }
}
elseif ($Command -and [string]::IsNullOrWhiteSpace($effectiveSystem)) {$effectiveSystem = "You are a Windows PowerShell command assistant. Return only one PowerShell command or a short single script block that accomplishes the request. Do not add markdown fences or explanations. Prefer read-only commands unless the request explicitly requires changes."
}

$payload = @{
    model   = $Model
    prompt  = $effectivePrompt
    stream  = $false
    options = @{
        temperature = $Temperature
    }
}

if (-not [string]::IsNullOrWhiteSpace($effectiveSystem)) {
    $payload["system"] = $effectiveSystem
}

function Invoke-PsqSafetyCheck {
    param(
        [string]$CommandText,
        [string]$ReportedRisk = "SAFE"
    )

    $dangerPattern = '(?i)\b(Remove|Stop|Restart|Clear|Disable|Rename|Move|Uninstall|Reset|Unregister)-[A-Za-z]+|\bSet-(?!Location\b)[A-Za-z]+|\b(Format-Volume|Compress-Archive|Start-Process|Invoke-Expression|iex)\b|(?<!-)\b(del|rmdir|rm|erase|format|shutdown|taskkill|logoff)\s|(?i)\b(reg(?:\.exe)?\s+(?:add|delete))\b|(?i)(?:HKLM:|HKCU:|Registry::)'
    $hasWhatIf     =$CommandText -match '(?i)(?<!\w)-WhatIf\b(?!\s*:\s*\$false)'
    $isDangerous   = ($CommandText -match $dangerPattern) -or ($ReportedRisk -eq 'DESTRUCTIVE')

    [PSCustomObject]@{
        Risk            = if ($isDangerous -and -not $hasWhatIf) { 'DESTRUCTIVE' } elseif ($isDangerous) { 'DESTRUCTIVE' } else { 'SAFE' }
        MissingWhatIf   = ($isDangerous -and -not$hasWhatIf)
        IsDestructive   = $isDangerous
    }
}

function Invoke-PsqExecution {
    param(
        [string]$CommandText,
        [string]$Risk,
        [bool]$MissingWhatIf
    )

    if ([string]::IsNullOrWhiteSpace($CommandText)) {
        Write-Host "Nothing to execute (empty command)." -ForegroundColor Yellow
        return
    }

    if ($MissingWhatIf) {
        Write-Host "[ALERT] Modifying/destructive command without -WhatIf detected!" -ForegroundColor Red
    }

    if ($Risk -eq 'DESTRUCTIVE') {$answer = Read-Host "DESTRUCTIVE action. Type 'YES' (uppercase) to execute"
        if ($answer -cne 'YES') {
            Write-Host "Execution cancelled." -ForegroundColor Yellow
            return
        }
    }
    else {
        $answer = Read-Host "Execute this SAFE command? [Y/n]"
        if ($answer -notin '', 'y', 'Y', 'yes', 'YES', 'o', 'O') {
            Write-Host "Execution cancelled." -ForegroundColor Yellow
            return
        }
    }

    try {
        $scriptBlock = [ScriptBlock]::Create($CommandText)
        & $scriptBlock
    }
    catch {
        Write-Error "Command execution failed: $($_.Exception.Message)"
        exit 1
    }
}

try {
    $json = $payload \vert{} ConvertTo-Json -Depth 10 -Compress$utf8 = New-Object System.Text.UTF8Encoding($false)$body = $utf8.GetBytes($json)

    $result = Invoke-RestMethod `
        -Uri $Endpoint `
        -Method Post `
        -Body $body `
        -ContentType "application/json; charset=utf-8" `
        -ErrorAction Stop

    if ($null -eq $result -or [string]::IsNullOrEmpty([string]$result.response)) {
        throw "The Ollama response did not contain a response field."
    }

    $responseText = ([string]$result.response).Trim()

    if ($useJsonMode) {
        try {
            $data = $responseText | ConvertFrom-Json -ErrorAction Stop
            $cmdText = [string]$data.command
            $explanation = [string]$data.explanation
            $reportedRisk = if ([string]::IsNullOrWhiteSpace([string]$data.risk)) { "SAFE" } else { ([string]$data.risk).ToUpperInvariant() }
            $reqAdmin = [string]$data.requires_admin
            $psCompat = [string]$data.ps_version

            $check = Invoke-PsqSafetyCheck -CommandText $cmdText -ReportedRisk $reportedRisk

            if ($check.MissingWhatIf) {
                Write-Host "`n[ALERT] Modifying command without -WhatIf detected!" -ForegroundColor Red
            }

            Write-Host "`nCommand     : " -NoNewline
            Write-Host $(if ([string]::IsNullOrWhiteSpace($cmdText)) { "(none)" } else { $cmdText }) -ForegroundColor Cyan
            Write-Host "Explanation : $explanation"
            $riskColor = if ($check.Risk -eq 'DESTRUCTIVE') { 'Red' } else { 'Green' }
            Write-Host "Risk        : " -NoNewline
            Write-Host $check.Risk -ForegroundColor $riskColor -NoNewline
            Write-Host " | Admin: $reqAdmin | PS: $psCompat`n"

            if ($Execute) {
                Invoke-PsqExecution -CommandText $cmdText -Risk $check.Risk -MissingWhatIf$check.MissingWhatIf
            }
        }
        catch {
            Write-Warning "Could not parse strict JSON from '$Model'. Displaying raw response:"
            Write-Output $responseText
        }
    }
    elseif ($Command) {
        $commandText =$responseText
        if ($commandText -match '(?s)```(?:powershell|ps1)?[ \t]*(?:\r?\n)?(.*?)```') {
            $commandText =$Matches[1].Trim()
        }
        else {
            $commandText =$commandText -replace '(?im)^```(?:powershell|ps1)?[ \t]*$', ''
            $commandText = $commandText -replace '(?im)^```[ \t]*$', ''
            $commandText =$commandText.Trim()
        }

        $check = Invoke-PsqSafetyCheck -CommandText$commandText -ReportedRisk "SAFE"
        if ($check.MissingWhatIf) {
            Write-Host "`n[ALERT] Modifying command without -WhatIf detected!" -ForegroundColor Red
        }

        Write-Host "Generated PowerShell:"
        Write-Output $commandText

        if ($Execute) {
            Invoke-PsqExecution -CommandText $commandText -Risk $check.Risk -MissingWhatIf$check.MissingWhatIf
        }
    }
    else {
        Write-Output $responseText
    }

    if ($Save) {$historyPath = Join-Path (Get-Location) "psq-history.log"
        $timestamp = (Get-Date).ToString("o")
        $entry = @(
            "[$timestamp]"
            "Prompt:"
            $effectivePrompt
            "Model: $Model"
            "Response:"
            $responseText
            ""
        ) -join [Environment]::NewLine

        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($historyPath, $entry + [Environment]::NewLine,$utf8NoBom)
    }
}
catch {
    $message =$_.Exception.Message
    $statusCode =$null

    if ($_.Exception.PSObject.Properties["Response"] -and $null -ne$_.Exception.Response) {
        try {
            $statusCode = [int]$_.Exception.Response.StatusCode
        }
        catch {
            $statusCode =$null
        }
    }

    if ($statusCode -eq 404 -or $message -match "model.+(not found\vert{}does not exist)" -or $message -match "no such model") {
        Write-Error "Ollama model '$Model' was not found. Run 'ollama pull $Model' or choose an installed model."
    }
    elseif ($statusCode -eq 0 -or$message -match "connection refused|actively refused|unable to connect|could not connect|No connection could be made") {
        Write-Error "Could not connect to Ollama at '$Endpoint'. Start Ollama and verify the endpoint, then try again."
    }
    else {
        Write-Error "Ollama request failed: $message"
    }

    exit 1
}
