
$scriptRoot = Split-Path -Parent $PSScriptRoot
$psqPath = Join-Path $scriptRoot "psq.ps1"
$installerPath = Join-Path $scriptRoot "install-profile-alias.ps1"
$testsPath = Join-Path $scriptRoot "tests\psq-test.Tests.ps1"

. $psqPath -Prompt "__psq_dot_source_test__"

Describe "psq safety and execution helpers" {
    It "classifies read-only commands as safe" {
        $result = Invoke-PsqSafetyCheck -CommandText "Get-TimeZone" -ModelRisk "SAFE"
        $result.Risk | Should Be "SAFE"
        $result.MissingWhatIf | Should Be $false
    }

    It "allows Set-Location" {
        (Invoke-PsqSafetyCheck "Set-Location C:\Temp").Risk | Should Be "SAFE"
    }

    It "flags Remove-Item without WhatIf" {
        $result = Invoke-PsqSafetyCheck "Remove-Item C:\temp\*.bak" "SAFE"
        $result.Risk | Should Be "DESTRUCTIVE"
        $result.MissingWhatIf | Should Be $true
    }

    It "accepts Remove-Item with WhatIf" {
        $result = Invoke-PsqSafetyCheck "Remove-Item C:\temp\*.bak -WhatIf" "SAFE"
        $result.Risk | Should Be "DESTRUCTIVE"
        $result.MissingWhatIf | Should Be $false
    }

    It "treats WhatIf false as missing" {
        $result = Invoke-PsqSafetyCheck "Remove-Item C:\temp\*.bak -WhatIf:`$false" "SAFE"
        $result.Risk | Should Be "DESTRUCTIVE"
        $result.MissingWhatIf | Should Be $true
    }

    It "flags registry deletion" {
        (Invoke-PsqSafetyCheck "reg delete HKCU\Software\Test").Risk | Should Be "DESTRUCTIVE"
    }

}

Describe "psq helper behavior" {
    BeforeEach {
        $global:capturedPayload = $null
    }

    It "prepends context in native JSON mode and does not duplicate it" {
        Mock Invoke-RestMethod {
            $global:capturedPayload = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($Body))
            [pscustomobject]@{ response = '{"command":"Get-TimeZone","explanation":"Gets time zone","risk":"SAFE","requires_admin":false,"ps_version":"5.1"}' }
        }
        & $psqPath -Prompt "show the time zone" -Model "a-adnane/ps-helper-1.5b-q8"
        [string]$global:capturedPayload.prompt | Should Match '^\[CTX: ps='

        & $psqPath -Prompt "[CTX: ps=7.4, admin=false, cwd=C:\Temp] show the time zone" -Model "a-adnane/ps-helper-1.5b-q8"
        ([string]$global:capturedPayload.prompt -match '^\[CTX:.*\] \[CTX:') | Should Be $false
    }

    It "does not send system in native JSON mode" {
        Mock Invoke-RestMethod {
            $global:capturedPayload = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($Body))
            [pscustomobject]@{ response = '{"command":"Get-TimeZone","explanation":"Gets time zone","risk":"SAFE","requires_admin":false,"ps_version":"5.1"}' }
        }
        & $psqPath -Prompt "show time" -Model "a-adnane/ps-helper-1.5b-q8"
        ($global:capturedPayload.PSObject.Properties.Name -contains "system") | Should Be $false
    }

    It "sends explicit system in fallback text mode" {
        Mock Invoke-RestMethod {
            $global:capturedPayload = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($Body))
            [pscustomobject]@{ response = "Get-TimeZone" }
        }
        & $psqPath -Prompt "show time" -Model "qwen3" -System "Be concise."
        $global:capturedPayload.system | Should Be "Be concise."
    }

    It "uses fallback mode for another model and strips markdown fences" {
        Mock Invoke-RestMethod {
            $global:capturedPayload = ConvertFrom-Json ([Text.Encoding]::UTF8.GetString($Body))
            [pscustomobject]@{ response = (([char]96) + '``powershell' + "`nGet-TimeZone`n" + ([char]96) + ([char]96) + ([char]96)) }
        }
        $output = & $psqPath -Prompt "show time" -Model "qwen3" -Command
        ($output -join "`n").Trim() | Should Be "Get-TimeZone"
        ($global:capturedPayload.PSObject.Properties.Name -contains "system") | Should Be $true
    }

    It "warns and prints raw invalid native JSON" {
        Mock Invoke-RestMethod { [pscustomobject]@{ response = "not json" } }
        Mock Write-Warning {}
        $output = & $psqPath -Prompt "show time"
        ($output -join "`n") | Should Be "not json"
        Assert-MockCalled Write-Warning -Exactly 1
    }

    It "prints friendly model-not-found errors" {
        Mock Invoke-RestMethod { throw "no such model: missing" }
        & $psqPath -Prompt "test" -Model "missing" -ErrorAction Continue 2>&1 | Out-String | Should Match "model 'missing' was not found"
    }

    It "prints friendly connection errors" {
        Mock Invoke-RestMethod { throw "No connection could be made because the target machine actively refused it." }
        & $psqPath -Prompt "test" -ErrorAction Continue 2>&1 | Out-String | Should Match "Could not connect to Ollama"
    }

    It "saves UTF-8 history without BOM" {
        Mock Invoke-RestMethod { [pscustomobject]@{ response = '{"command":"Get-TimeZone","explanation":"Gets time zone","risk":"SAFE","requires_admin":false,"ps_version":"5.1"}' } }
        Push-Location $TestDrive
        try { & $psqPath -Prompt "save this" -Save | Out-Null } finally { Pop-Location }
        $path = Join-Path $TestDrive "psq-history.log"
        Test-Path $path | Should Be $true
        $bytes = [IO.File]::ReadAllBytes($path)
        $bytes[0..2] -join "," | Should Not Be "239,187,191"
        [Text.Encoding]::UTF8.GetString($bytes) | Should Match "save this"
    }
}

Describe "execution guardrails" {
    It "cancels destructive lowercase yes" {
        Mock Read-Host { "yes" }
        $script:executed = $false
        Invoke-PsqExecution "Write-Output executed" "DESTRUCTIVE"
        $script:executed | Should Not Be $true
    }

    It "executes destructive uppercase YES" {
        Mock Read-Host { "YES" }
        $output = Invoke-PsqExecution "Write-Output executed" "DESTRUCTIVE"
        ($output -join "`n") | Should Be "executed"
    }

    It "cancels safe n" {
        Mock Read-Host { "n" }
        Invoke-PsqExecution "Write-Output executed" "SAFE"
    }

    It "handles empty command" {
        { Invoke-PsqExecution "" "SAFE" } | Should Not Throw
    }
}

Describe "syntax" {
    It "parses psq.ps1 without errors" {
        $tokens = $null; $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($psqPath, [ref]$tokens, [ref]$errors) | Out-Null
        $errors.Count | Should Be 0
    }

    It "parses install-profile-alias.ps1 without errors" {
        $tokens = $null; $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($installerPath, [ref]$tokens, [ref]$errors) | Out-Null
        $errors.Count | Should Be 0
    }

    It "parses tests without errors" {
        $tokens = $null; $errors = $null
        [System.Management.Automation.Language.Parser]::ParseFile($testsPath, [ref]$tokens, [ref]$errors) | Out-Null
        $errors.Count | Should Be 0
    }
}

Describe "profile installer" {
    It "installs, skips, forces, and uses splatting" {
        $profile = Join-Path $TestDrive "fresh-profile.ps1"
        & $installerPath -ProfilePath $profile
        $text = [IO.File]::ReadAllText($profile)
        $text | Should Match "# psq helper: psq alias"
        $text | Should Match "# psq helper version: 0\.2\.5"
        $text | Should Match '\$params = @\{'
        $text | Should Match 'Set-Alias -Name sq -Value psq -Scope Global'
        $text | Should Match 'Alias\("c"\)'
        $text | Should Match 'Alias\("e"\)'
        $text | Should Match 'Alias\("p"\)'
        $text | Should Match 'Alias\("m"\)'
        $text | Should Match 'Alias\("s"\)'
        $text | Should Match 'Alias\("ep"\)'
        $text | Should Match 'Alias\("sv"\)'
        $text | Should Match 'Alias\("t"\)'
        $text | Should Not Match '`'

        & $installerPath -ProfilePath $profile
        ([regex]::Matches([IO.File]::ReadAllText($profile), [regex]::Escape("# psq helper: psq alias")).Count) | Should Be 1

        & $installerPath -ProfilePath $profile -Force
        ([regex]::Matches([IO.File]::ReadAllText($profile), [regex]::Escape("# psq helper: psq alias")).Count) | Should Be 1
    }
}
