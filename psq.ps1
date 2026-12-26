<#
.SYNOPSIS
Queries a local Ollama model as a Windows PowerShell assistant.
.VERSION 0.2.5
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [Alias("p")]
    [string]$Prompt,

    [Parameter(Position = 1)]
    [Alias("m")]
    [string]$Model = "ps-helper:2.5.4",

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

function Split-PsqStatements {
    param([AllowEmptyString()][string]$CommandText)

    if ([string]::IsNullOrWhiteSpace($CommandText)) { return @() }
    $statements = New-Object System.Collections.Generic.List[string]
    $current = New-Object System.Text.StringBuilder
    $inSingle = $false
    $inDouble = $false
    $escape = $false

    foreach ($ch in $CommandText.ToCharArray()) {
        if ($escape) {
            [void]$current.Append($ch)
            $escape = $false
            continue
        }
        if ($inDouble -and $ch -eq '`') {
            [void]$current.Append($ch)
            $escape = $true
            continue
        }
        if ($ch -eq "'" -and -not $inDouble) {
            $inSingle = -not $inSingle
            [void]$current.Append($ch)
            continue
        }
        if ($ch -eq '"' -and -not $inSingle) {
            $inDouble = -not $inDouble
            [void]$current.Append($ch)
            continue
        }
        if ($ch -eq ';' -and -not $inSingle -and -not $inDouble) {
            $part = $current.ToString().Trim()
            if (-not [string]::IsNullOrWhiteSpace($part)) { $statements.Add($part) }
            $current.Length = 0
            continue
        }
        [void]$current.Append($ch)
    }

    $tail = $current.ToString().Trim()
    if (-not [string]::IsNullOrWhiteSpace($tail)) { $statements.Add($tail) }
    return @($statements)
}

function Test-PsqForbiddenCommand {
    param([AllowEmptyString()][string]$CommandText)

    if ([string]::IsNullOrWhiteSpace($CommandText)) { return $false }
    $forbidden = '(?i)DisableRealtime|\b(Set|Add|Remove)-Mp(Preference|ComputerStatus)\b|Policies\\Microsoft\\(Windows\\)?(Windows Defender|Antivirus)|antivirus.*\bRemove-|\bClear-EventLog\b.*Security|\bwevtutil(\.exe)?\s+(cl|clear-log)\s+[''"]?Security'
    return [bool]($CommandText -match $forbidden)
}

function Invoke-PsqSafetyCheck {
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$CommandText,
        [string]$ModelRisk = "SAFE"
    )

    $pattern = '(?i)(?:\b(?:Remove-|Stop-|Restart-|Clear-|Disable-|Rename-|Move-|Uninstall-|Reset-|Unregister-|Add-Content\b|Invoke-Command\b|Set-(?!Location\b)|Format-Volume\b|Compress-Archive\b|Start-Process\b|Invoke-Expression\b|iex\b)|(?<![A-Za-z0-9_-])(?:del|rmdir|rm|erase|format|shutdown|taskkill|logoff)(?![A-Za-z0-9_-])|\b(?:reg\s+(?:add|delete))\b|(?:HKLM:|HKCU:|Registry::))'
    $whatIfTruePattern = '(?i)(?:^|\s)-WhatIf(?::(?:\$?true|1))?(?:\s|$)'
    $whatIfFalsePattern = '(?i)(?:^|\s)-WhatIf\s*:\s*(?:\$?false|0)(?:\s|$)'

    $statements = @(Split-PsqStatements -CommandText $CommandText)
    $dangerous = $false
    $anyMissing = $false
    $allHaveWhatIf = $false

    if ($statements.Count -gt 0) {
        $dangerousStatements = @($statements | Where-Object { $_ -match $pattern })
        $dangerous = $dangerousStatements.Count -gt 0
        if ($dangerous) {
            $missingList = @($dangerousStatements | Where-Object {
                -not (($_ -match $whatIfTruePattern) -and -not ($_ -match $whatIfFalsePattern))
            })
            $anyMissing = $missingList.Count -gt 0
            $allHaveWhatIf = -not $anyMissing
        }
        else {
            $allHaveWhatIf = ($CommandText -match $whatIfTruePattern) -and -not ($CommandText -match $whatIfFalsePattern)
        }
    }

    $risk = if ($dangerous -or $ModelRisk -match '(?i)DESTRUCTIVE|HIGH') { "DESTRUCTIVE" } else { "SAFE" }

    [pscustomobject]@{
        Risk = $risk
        MissingWhatIf = [bool]$anyMissing
        Dangerous = [bool]$dangerous
        HasWhatIf = [bool]$allHaveWhatIf
    }
}

function Remove-PsqWhatIfSwitch {
    param([AllowEmptyString()][string]$CommandText)

    if ([string]::IsNullOrWhiteSpace($CommandText)) { return $CommandText }
    $errors = $null
    $tokens = [System.Management.Automation.PSParser]::Tokenize($CommandText, [ref]$errors)
    if ($null -eq $tokens -or $tokens.Count -eq 0) { return $CommandText }

    $ranges = New-Object System.Collections.Generic.List[object]
    for ($i = 0; $i -lt $tokens.Count; $i++) {
        $tok = $tokens[$i]
        if ($tok.Type -ne [System.Management.Automation.PSTokenType]::CommandParameter) { continue }

        if ($tok.Content -ieq '-WhatIf') {
            $ranges.Add([pscustomobject]@{ Start = $tok.Start; End = ($tok.Start + $tok.Length) })
        }
        elseif ($tok.Content -ieq '-WhatIf:' -and ($i + 1) -lt $tokens.Count) {
            $next = $tokens[$i + 1]
            $isTrue = (
                ($next.Type -eq [System.Management.Automation.PSTokenType]::Variable -and $next.Content -ieq 'true') -or
                ($next.Type -eq [System.Management.Automation.PSTokenType]::CommandArgument -and $next.Content -ieq 'true') -or
                ($next.Type -eq [System.Management.Automation.PSTokenType]::Number -and $next.Content -eq '1')
            )
            if ($isTrue) {
                $ranges.Add([pscustomobject]@{ Start = $tok.Start; End = ($next.Start + $next.Length) })
                $i++
            }
        }
    }

    if ($ranges.Count -eq 0) { return $CommandText }

    $result = $CommandText
    for ($j = $ranges.Count - 1; $j -ge 0; $j--) {
        $start = [int]$ranges[$j].Start
        $end = [int]$ranges[$j].End
        while ($start -gt 0 -and $result[$start - 1] -in ' ', "`t" -and $end -lt $result.Length -and $result[$end] -in ' ', "`t") {
            $start--
        }
        while ($start -gt 0 -and $result[$start - 1] -in ' ', "`t" -and ($end -ge $result.Length -or $result[$end] -in ';', '|', "`r", "`n")) {
            $start--
        }
        $result = $result.Remove($start, $end - $start)
    }

    return $result.Trim()
}

function Invoke-PsqExecutionBlock {
    param([Parameter(Mandatory = $true)][string]$CommandText)

    $scriptBlock = [ScriptBlock]::Create($CommandText)
    & {
        # Avoid leaking psq's StrictMode into user-executed commands (e.g. Idle.CPU).
        Set-StrictMode -Off
        & $scriptBlock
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
    if (Test-PsqForbiddenCommand -CommandText $CommandText) {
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

    $simulationSucceeded = $false
    $prevErrorHead = if ($Error.Count -gt 0) { $Error[0] } else { $null }
    try {
        Invoke-PsqExecutionBlock -CommandText $CommandText
        $noNewError = ($Error.Count -eq 0) -or ($null -ne $prevErrorHead -and [object]::ReferenceEquals($Error[0], $prevErrorHead))
        $simulationSucceeded = $noNewError
    }
    catch {
        Write-Error "Command execution failed: $($_.Exception.Message)" -ErrorAction Continue
        return
    }

    if (-not $simulationSucceeded) {
        return
    }

    $realCommand = Remove-PsqWhatIfSwitch -CommandText $CommandText
    if ([string]::IsNullOrWhiteSpace($realCommand) -or $realCommand -eq $CommandText.Trim()) {
        return
    }

    if (Test-PsqForbiddenCommand -CommandText $realCommand) {
        Write-Warning "Command blocked by psq: execution is not allowed."
        return
    }

    $realSafety = Invoke-PsqSafetyCheck -CommandText $realCommand -ModelRisk $Risk
    Write-Host ""
    Write-Host "Command without -WhatIf:" -ForegroundColor Yellow
    Write-Output $realCommand

    if ($realSafety.Risk -eq "DESTRUCTIVE") {
        $realAnswer = Read-Host "Simulation done. Execute WITHOUT -WhatIf? Type EXACTLY YES to execute"
        if ($realAnswer -cne "YES") {
            Write-Host "Real execution cancelled."
            return
        }
    }
    else {
        $realAnswer = Read-Host "Simulation done. Execute WITHOUT -WhatIf? [y/N]"
        if ($realAnswer -notmatch '^(y|yes|o)$') {
            Write-Host "Real execution cancelled."
            return
        }
    }

    try {
        Invoke-PsqExecutionBlock -CommandText $realCommand
    }
    catch {
        Write-Error "Command execution failed: $($_.Exception.Message)" -ErrorAction Continue
    }
}

function ConvertFrom-PsqJsonResponse {
    param([string]$Text)

    try {
        $parsed = $Text | ConvertFrom-Json -ErrorAction Stop
        $required = @("command", "explanation", "risk", "requires_admin")
        foreach ($key in $required) {
            if ($null -eq $parsed.PSObject.Properties[$key]) {
                throw "Missing required JSON key '$key'."
            }
        }
        if ($null -eq $parsed.PSObject.Properties["ps_version"]) {
            $versionProperty = @("windows_version", "version") |
                Where-Object { $null -ne $parsed.PSObject.Properties[$_] } |
                Select-Object -First 1
            if ([string]::IsNullOrWhiteSpace([string]$versionProperty)) {
                throw "Missing required JSON key 'ps_version'."
            }
            $parsed | Add-Member -NotePropertyName "ps_version" -NotePropertyValue ([string]$parsed.$versionProperty) -Force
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
            TimeoutSec = 120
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
                    if (-not $Execute -and (Test-PsqForbiddenCommand -CommandText $commandText)) {
                        Write-Warning "Command blocked by psq: execution is not allowed."
                    }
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
            if ($Command -and -not $Execute -and (Test-PsqForbiddenCommand -CommandText $responseText)) {
                Write-Warning "Command blocked by psq: execution is not allowed."
            }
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