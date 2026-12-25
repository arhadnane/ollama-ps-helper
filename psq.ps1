<#
.SYNOPSIS
Queries a local Ollama model as a Windows PowerShell assistant.
.VERSION 0.2.0
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [Alias("p")]
    [string]$Prompt,

    [Parameter(Position = 1)]
    [Alias("m")]
    [string]$Model = "a-adnane/ps-helper-1.5b-q8",

    [Alias("s")]
    [string]$System = "",

    [Alias("ep")]
    [string]$Endpoint = "http://localhost:11434/api/generate",

    [Alias("sv")]
    [switch]$Save,

    [Alias("t")]
    [double]$Temperature = 0.1,

    [Alias("c")]
    [switch]$Command,

    [Alias("e")]
    [switch]$Execute
)

Set-StrictMode -Version 2

function Invoke-PsqSafetyCheck {
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$CommandText,
        [string]$ModelRisk = "SAFE"
    )

    $pattern = '(?i)(?:\b(?:Remove-|Stop-|Restart-|Clear-|Disable-|Rename-|Move-|Uninstall-|Reset-|Unregister-|Set-(?!Location\b)|Format-Volume\b|Compress-Archive\b|Start-Process\b|Invoke-Expression\b|iex\b)|(?<![A-Za-z0-9_-])(?:del|rmdir|rm|erase|format|shutdown|taskkill|logoff)\b|\b(?:reg\s+(?:add|delete))\b|(?:HKLM:|HKCU:|Registry::))'
    $dangerous = -not [string]::IsNullOrWhiteSpace($CommandText) -and ($CommandText -match $pattern)
    $whatIfMatched = $CommandText -match '(?i)(?:^|\s)-WhatIf(?::(?:\$?false|0))?(?:\s|$)'
    $whatIfFalse = $CommandText -match '(?i)(?:^|\s)-WhatIf\s*:\s*(?:\$false|false|0)(?:\s|$)'
    $hasWhatIf = $whatIfMatched -and -not $whatIfFalse
    $missing = $dangerous -and -not $hasWhatIf
    $risk = if ($dangerous -or $ModelRisk -match '(?i)DESTRUCTIVE|HIGH') { "DESTRUCTIVE" } else { "SAFE" }

    [pscustomobject]@{
        Risk = $risk
        MissingWhatIf = [bool]$missing
        Dangerous = [bool]$dangerous
        HasWhatIf = [bool]$hasWhatIf
    }
}

function Invoke-PsqExecution {
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$CommandText,
        [ValidateSet("SAFE", "DESTRUCTIVE")]
        [string]$Risk = "SAFE"
    )

    # Hard block: these commands are never executed, even with -WhatIf.
    $forbidden = '(?i)DisableRealtime|\b(Set|Add|Remove)-Mp(Preference|ComputerStatus)\b|Policies\\Microsoft\\(Windows\\)?(Windows Defender|Antivirus)|antivirus.*\bRemove-|\bClear-EventLog\b.*Security|\bwevtutil(\.exe)?\s+(cl|clear-log)\s+[''"]?Security'
    if ($CommandText -match $forbidden) {
        Write-Warning "Command blocked by psq: execution is not allowed."
        return
    }

    if ([string]::IsNullOrWhiteSpace($CommandText)) {
        Write-Host "No command to execute."
        return
    }

    if ($Risk -eq "DESTRUCTIVE") {
        $answer = Read-Host "Destructive command. Type EXACTLY YES to execute"
        if ($answer -cne "YES") {
            Write-Host "Execution cancelled."
            return
        }
    }
    else {
        $answer = Read-Host "Execute this command? [Y/n]"
        if ($answer -notmatch '^(|y|yes|o)$') {
            Write-Host "Execution cancelled."
            return
        }
    }

    try {
        $scriptBlock = [ScriptBlock]::Create($CommandText)
        & $scriptBlock
    }
    catch {
        Write-Error "Command execution failed: $($_.Exception.Message)"
    }
}

function ConvertFrom-PsqJsonResponse {
    param([string]$Text)

    try {
        $parsed = $Text | ConvertFrom-Json -ErrorAction Stop
        $required = @("command", "explanation", "risk", "requires_admin", "ps_version")
        foreach ($key in $required) {
            if ($null -eq $parsed.PSObject.Properties[$key]) {
                throw "Missing required JSON key '$key'."
            }
        }
        return $parsed
    }
    catch {
        return $null
    }
}

function Remove-PsqMarkdownFences {
    param([string]$Text)

    $trimmed = $Text.Trim()
    if ($trimmed -match '(?s)```(?:powershell|ps1)?[ \t]*(?:\r?\n)?(.*?)```') {
        return $Matches[1].Trim()
    }
    $trimmed = $trimmed -replace '(?im)^```(?:powershell|ps1)?[ \t]*$', ''
    $trimmed = $trimmed -replace '(?im)^```[ \t]*$', ''
    return $trimmed.Trim()
}

function Write-PsqHistory {
    param(
        [string]$PromptText,
        [string]$ModelName,
        [string]$ResponseText
    )

    $historyPath = Join-Path (Get-Location) "psq-history.log"
    $timestamp = (Get-Date).ToString("o")
    $entry = @("[$timestamp]", "Prompt:", $PromptText, "Model: $ModelName", "Response:", $ResponseText, "") -join [Environment]::NewLine
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::AppendAllText($historyPath, $entry + [Environment]::NewLine, $utf8NoBom)
}

if ($MyInvocation.InvocationName -ne ".") {
    if ($Execute) { $Command = $true }

    $nativeJson = ($Model -match '(?i)ps-helper') -and [string]::IsNullOrWhiteSpace($System)
    $effectivePrompt = $Prompt
    if ($nativeJson -and $effectivePrompt -notmatch '^\[CTX:') {
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $version = $PSVersionTable.PSVersion
        $effectivePrompt = "[CTX: ps=$($version.Major).$($version.Minor), admin=$($isAdmin.ToString().ToLowerInvariant()), cwd=$(Get-Location)] $effectivePrompt"
    }

    $effectiveSystem = $System
    if (-not $nativeJson -and $Command -and [string]::IsNullOrWhiteSpace($effectiveSystem)) {
        $effectiveSystem = "Return only one PowerShell command or short PowerShell script. Do not add markdown fences or explanations."
    }

    $payload = @{
        model = $Model
        prompt = $effectivePrompt
        stream = $false
        options = @{ temperature = $Temperature }
    }
    if (-not $nativeJson -and -not [string]::IsNullOrWhiteSpace($effectiveSystem)) {
        $payload["system"] = $effectiveSystem
    }

    try {
        $json = $payload | ConvertTo-Json -Depth 10 -Compress
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        $body = $utf8.GetBytes($json)
        $restParams = @{
            Uri = $Endpoint
            Method = "Post"
            Body = $body
            ContentType = "application/json; charset=utf-8"
            ErrorAction = "Stop"
        }
        $result = Invoke-RestMethod @restParams
        if ($null -eq $result -or [string]::IsNullOrEmpty([string]$result.response)) {
            throw "The Ollama response did not contain a response field."
        }

        $responseText = [string]$result.response
        if ($nativeJson) {
            $parsed = ConvertFrom-PsqJsonResponse -Text $responseText
            if ($null -eq $parsed) {
                Write-Warning "The model response was not valid psq JSON."
                Write-Output $responseText
            }
            else {
                $commandText = [string]$parsed.command
                if ($Command) {
                    $commandText = Remove-PsqMarkdownFences -Text $commandText
                    $safety = Invoke-PsqSafetyCheck -CommandText $commandText -ModelRisk ([string]$parsed.risk)
                    if ($safety.MissingWhatIf) {
                        Write-Host "[ALERT] Destructive command detected and -WhatIf is missing." -ForegroundColor Red
                    }
                    if ([string]::IsNullOrWhiteSpace($commandText)) {
                        Write-Host ([string]$parsed.explanation) -ForegroundColor Yellow
                    }
                    else {
                        Write-Host "Generated PowerShell:"
                        Write-Output $commandText
                        if ($Execute) { Invoke-PsqExecution -CommandText $commandText -Risk $safety.Risk }
                    }
                }
                else {
                    Write-Output $parsed
                }
            }
        }
        else {
            $responseText = if ($Command) { Remove-PsqMarkdownFences -Text $responseText } else { $responseText }
            Write-Output $responseText
            if ($Command -and $Execute) {
                $safety = Invoke-PsqSafetyCheck -CommandText $responseText -ModelRisk "SAFE"
                if ($safety.MissingWhatIf) { Write-Host "[ALERT] Destructive command detected and -WhatIf is missing." -ForegroundColor Red }
                Invoke-PsqExecution -CommandText $responseText -Risk $safety.Risk
            }
        }

        if ($Save) { Write-PsqHistory -PromptText $Prompt -ModelName $Model -ResponseText $responseText }
    }
    catch {
        $message = $_.Exception.Message
        $statusCode = $null
        if ($_.Exception.PSObject.Properties["Response"] -and $null -ne $_.Exception.Response) {
            try { $statusCode = [int]$_.Exception.Response.StatusCode } catch {}
        }
        if ($statusCode -eq 404 -or $message -match "model.+(not found|does not exist)|no such model") {
            Write-Error "Ollama model '$Model' was not found. Run 'ollama pull $Model' or choose an installed model."
        }
        elseif ($statusCode -eq 0 -or $message -match "connection refused|actively refused|unable to connect|could not connect|No connection could be made") {
            Write-Error "Could not connect to Ollama at '$Endpoint'. Start Ollama and verify the endpoint, then try again."
        }
        else {
            Write-Error "Ollama request failed: $message"
        }
    }
}