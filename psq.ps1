<#
.SYNOPSIS
Queries a local Ollama model as a Windows PowerShell assistant.

.DESCRIPTION
Sends a prompt to a local Ollama server and prints the model response.
Use -Command to ask for a PowerShell command without executing it. Use
-Execute to generate and execute that command after confirmation.

.EXAMPLE
.\psq.ps1 -Prompt "Explain PowerShell hashtables"

.EXAMPLE
.\psq.ps1 -Prompt "List files modified today" -Command

.EXAMPLE
.\psq.ps1 -Prompt "Show processes using the most CPU" -Command -Execute

.EXAMPLE
.\psq.ps1 "Summarize this in three bullets" -System "Be concise."

.EXAMPLE
.\psq.ps1 "Why is the sky blue?" -Save
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Prompt,

    [Parameter(Position = 1)]
    [string]$Model = "ps-helper-1.5b-q8",

    [string]$System = "",

    [string]$Endpoint = "http://localhost:11434/api/generate",

    [switch]$Save,

    [double]$Temperature = 0.2,

    [switch]$Command,

    [switch]$Execute
)

if ($Execute -and -not $Command) {
    $Command = $true
}

$effectiveSystem = $System
if ($Command) {
    $commandInstructions = "You are a Windows PowerShell command assistant. Return only one PowerShell command or a short single script block that accomplishes the request. Do not add markdown fences or explanations. Prefer read-only commands unless the request explicitly requires changes."
    if ([string]::IsNullOrWhiteSpace($effectiveSystem)) {
        $effectiveSystem = $commandInstructions
    }
    else {
        $effectiveSystem = "$effectiveSystem`n`n$commandInstructions"
    }
}

$payload = @{
    model = $Model
    prompt = $Prompt
    stream = $false
    options = @{
        temperature = $Temperature
    }
}

if (-not [string]::IsNullOrWhiteSpace($effectiveSystem)) {
    $payload["system"] = $effectiveSystem
}

try {
    $json = $payload | ConvertTo-Json -Depth 10 -Compress
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $body = $utf8.GetBytes($json)

    $result = Invoke-RestMethod `
        -Uri $Endpoint `
        -Method Post `
        -Body $body `
        -ContentType "application/json; charset=utf-8" `
        -ErrorAction Stop

    if ($null -eq $result -or [string]::IsNullOrEmpty([string]$result.response)) {
        throw "The Ollama response did not contain a response field."
    }

    $responseText = [string]$result.response

    if ($Command) {
        $commandText = $responseText.Trim()
        if ($commandText -match '(?s)```(?:powershell|ps1)?[ \t]*(?:\r?\n)?(.*?)```') {
            $commandText = $Matches[1].Trim()
        }
        else {
            $commandText = $commandText.Trim()
            $commandText = $commandText -replace '(?im)^```(?:powershell|ps1)?[ \t]*$', ''
            $commandText = $commandText -replace '(?im)^```[ \t]*$', ''
            $commandText = $commandText.Trim()
        }

        Write-Host "Generated PowerShell:"
        Write-Output $commandText

        if ($Execute) {
            $destructivePattern = '(?i)\b(Remove-Item|Stop-Process|Format-Volume|Set-ExecutionPolicy)\b|(?<![A-Za-z0-9_-])(?:rm|del|erase)\b|(?i)\b(Set-ItemProperty|New-ItemProperty|Remove-ItemProperty|Clear-ItemProperty)\b|(?i)\b(reg(?:\.exe)?\s+(?:add|delete))\b|(?i)(?:HKLM:|HKCU:|Registry::)|(?i)\bClear-(?:Content|RecycleBin)\b'
            $isDestructive = $commandText -match $destructivePattern

            if ($isDestructive) {
                Write-Warning "Risk check: the generated command may be destructive."
                $answer = Read-Host "Run it anyway? [y/N]"
                if ($answer -notmatch '^(?i:y|yes)$') {
                    Write-Host "Execution cancelled."
                    return
                }
            }
            else {
                $answer = Read-Host "Execute this command? [y/N]"
                if ($answer -notmatch '^(?i:y|yes)$') {
                    Write-Host "Execution cancelled."
                    return
                }
            }

            try {
                $scriptBlock = [ScriptBlock]::Create($commandText)
                & $scriptBlock
            }
            catch {
                Write-Error "Command execution failed: $($_.Exception.Message)"
                exit 1
            }
        }
    }
    else {
        Write-Output $responseText
    }

    if ($Save) {
        $historyPath = Join-Path (Get-Location) "psq-history.log"
        $timestamp = (Get-Date).ToString("o")
        $entry = @(
            "[$timestamp]"
            "Prompt:"
            $Prompt
            "Model: $Model"
            "Response:"
            $responseText
            ""
        ) -join [Environment]::NewLine

        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($historyPath, $entry + [Environment]::NewLine, $utf8NoBom)
    }
}
catch {
    $message = $_.Exception.Message
    $statusCode = $null

    if ($_.Exception.PSObject.Properties["Response"] -and $null -ne $_.Exception.Response) {
        try {
            $statusCode = [int]$_.Exception.Response.StatusCode
        }
        catch {
            $statusCode = $null
        }
    }

    if ($statusCode -eq 404 -or $message -match "model.+(not found|does not exist)" -or $message -match "no such model") {
        Write-Error "Ollama model '$Model' was not found. Run 'ollama pull $Model' or choose an installed model."
    }
    elseif ($statusCode -eq 0 -or $message -match "connection refused|actively refused|unable to connect|could not connect|No connection could be made") {
        Write-Error "Could not connect to Ollama at '$Endpoint'. Start Ollama and verify the endpoint, then try again."
    }
    else {
        Write-Error "Ollama request failed: $message"
    }

    exit 1
}
