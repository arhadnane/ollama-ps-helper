# psq

[![License: MIT](https://camo.githubusercontent.com/e2ec9f9b84cbfa4a84d3c943ea5dcaf295c8cee0c665120898bd30ca552b1e39/68747470733a2f2f696d672e736869656c64732e696f2f62616467652f4c6963656e73652d4d49542d79656c6c6f772e737667)](https://github.com/arhadnane/ollama-ps-helper/blob/main/LICENSE) [![PowerShell](https://camo.githubusercontent.com/71f58dde1d6bbf468c89b0c7f04a727c1f683c019e4097082a3d7c1dbdd5b908/68747470733a2f2f696d672e736869656c64732e696f2f62616467652f506f7765725368656c6c2d352e312532422d626c75652e737667)](https://github.com/arhadnane/ollama-ps-helper/tree/main#prerequisites) [![Ollama](https://camo.githubusercontent.com/9e664fa8ca470cdf66fa57e724e63faedaaff8292e43029ba66cd18f695493bf/68747470733a2f2f696d672e736869656c64732e696f2f62616467652f4f6c6c616d612d6c6f63616c2d6f72616e67652e737667)](https://ollama.com/)

**psq v0.2.5** is a local Windows PowerShell assistant aligned with the fine-tuned Ollama model family
`ps-helper`. The default local model tag is `ps-helper:2.5.4` (published Hub line: `a-adnane/ps-helper-1.5b-q8:v2.5`).

## Model Links

- Ollama Hub: https://ollama.com/a-adnane/ps-helper-1.5b-q8
- Hugging Face: https://huggingface.co/aa-adnane/ps-helper-1.5b-q8

## Features

- Windows PowerShell 5.1+ and PowerShell 7+ compatible.
- Native v2.5 JSON mode for the `ps-helper` model family.
- Context headers formatted as `[CTX: ps=<major.minor>, admin=<true|false>, cwd=<path>]`.
- Independent regex and `-WhatIf` safety checks.
- Opt-in execution with confirmation.
- UTF-8/no-BOM request and history encoding.
- Text fallback mode for other models or explicit system prompts.
- Optional `psq` profile function.

## Prerequisites

- Windows 10 or Windows 11
- Windows PowerShell 5.1 or PowerShell 7+
- Ollama running locally

Pull the published model (or use your local `ps-helper:2.5.4` tag):

```powershell
ollama pull a-adnane/ps-helper-1.5b-q8:v2.5
```

If you use the published Hub tag instead of a local `ps-helper:2.5.4` tag, pass it with `-Model` (`-m`).

## Quick Start

```powershell
.\psq.ps1 -Prompt "Explain PowerShell hashtables"
.\psq.ps1 -Prompt "List processes using the most CPU" -Command
.\psq.ps1 -Prompt "List temporary backup files" -Command -Execute
.\psq.ps1 "Summarize this" -Model "qwen3" -System "Answer briefly."
```

`-Execute` implies `-Command`. SAFE commands prompt `[Y/n]` and accept Enter, `y`, `yes`, `o`, or `O`. DESTRUCTIVE commands require the exact uppercase response `YES`.

When a simulated command containing `-WhatIf` succeeds under `-Execute`, `psq` displays the equivalent command without `-WhatIf` and asks a second confirmation before executing it for real (exact uppercase `YES` for `DESTRUCTIVE`, `[y/N]` for `SAFE`).

### Example

Ask the aligned model to find the five largest files in the current directory:

```powershell
.\psq.ps1 -Prompt "Find the five largest files in the current directory" -Command
```

The native v2.5 response is parsed and the generated command is displayed. For example:

```powershell
Generated PowerShell:
Get-ChildItem -File -Recurse -ErrorAction SilentlyContinue |
    Sort-Object Length -Descending |
    Select-Object -First 5 FullName, Length
```

To enable the opt-in execution prompt:

```powershell
.\psq.ps1 -Prompt "Find the five largest files in the current directory" -Command -Execute
```

The same example can be run through the installed `psq` profile alias:

```powershell
psq "Find the five largest files in the current directory" -Command
psq "Find the five largest files in the current directory" -Command -Execute
```

The installer also creates the short `sq` alias. `-c` and `-e` are short forms of `-Command` and `-Execute`, so these two invocations are equivalent:

```powershell
sq "List running PowerShell processes" -c -e
psq "List running PowerShell processes" -Command -Execute
```

The direct script syntax also supports the short switches:

```powershell
.\psq.ps1 "List running PowerShell processes" -c -e
```

Short aliases are available for the other parameters:

| Parameter | Short alias |
| --- | --- |
| `Prompt` | `p` |
| `Model` | `m` |
| `System` | `s` |
| `Endpoint` | `ep` |
| `Save` | `sv` |
| `Temperature` | `t` |

Examples:

```powershell
psq "Explain hashtables" -m "a-adnane/ps-helper-1.5b-q8:v2.5" -t 0.1
sq "Write a short checklist" -m "qwen3" -s "Answer briefly."
psq "Explain execution policies" -sv
.\psq.ps1 "Hello" -ep "http://localhost:11434/api/generate" -t 0.1
```

More short-alias examples:

```powershell
# Direct script: prompt alias, command alias, and execute alias
.\psq.ps1 -p "Display the current date and time" -c

# psq function: prompt is positional, model and temperature use short aliases
psq "Explain PowerShell splatting" -m "a-adnane/ps-helper-1.5b-q8:v2.5" -t 0.2

# sq alias: fallback text mode with a short system prompt
sq "Summarize this repository" -m "qwen3" -s "Use three concise bullets."

# Save a response
sq "Explain PowerShell profiles" -sv

# Custom endpoint and temperature
sq "Say hello" -ep "http://localhost:11434/api/generate" -t 0.1

# Equivalent short and full forms
sq "List running PowerShell processes" -c -e
sq "List running PowerShell processes" -Command -Execute
```

All aliases can be mixed with positional arguments. For example, `Prompt` is position 0 and `Model` is position 1, so the following are equivalent:

```powershell
psq "Explain hashtables" "a-adnane/ps-helper-1.5b-q8:v2.5" -t 0.1
psq -p "Explain hashtables" -m "a-adnane/ps-helper-1.5b-q8:v2.5" -t 0.1
```

`-c` and `-e` remain aliases for `-Command` and `-Execute`.

To check the installed PowerShell host version directly:

```powershell
$PSVersionTable.PSVersion
```

You can also ask `psq` or the script to generate that command:

```powershell
psq "Display the installed PowerShell version" -Command
.\psq.ps1 -Prompt "Display the installed PowerShell version" -Command
```

`psq` is the profile alias for `psq.ps1`; this project does not provide a `-Version` parameter. The project/repository version documented here is `v0.2.5`, while `$PSVersionTable.PSVersion` reports the installed PowerShell version.

### More examples

General knowledge or explanation:

```powershell
.\psq.ps1 -Prompt "Explain the difference between Where-Object and Select-Object"
psq "Give me three examples of PowerShell splatting"
```

Use a concise system prompt for a fallback text-mode model:

```powershell
.\psq.ps1 -Prompt "Write a short release checklist" -Model "qwen3" -System "Answer briefly with numbered bullets."
```

Use command mode without executing:

```powershell
psq "Show the 10 largest files in C:\Users" -Command
```

Generate and opt in to execution:

```powershell
psq "List running PowerShell processes" -Command -Execute
```

Adjust sampling temperature:

```powershell
.\psq.ps1 -Prompt "Suggest PowerShell variable naming conventions" -Temperature 0.3
```

Save the prompt and response to `psq-history.log` in the current directory:

```powershell
.\psq.ps1 -Prompt "Explain PowerShell execution policies" -Save
```

Use a custom Ollama-compatible endpoint:

```powershell
.\psq.ps1 -Prompt "Hello" -Endpoint "http://localhost:11434/api/generate" -Temperature 0.1
```

Native JSON examples:

```powershell
psq "List stopped Windows services" -Command
psq "Show the current PowerShell process" -Command
```

## Native JSON and fallback modes

Native JSON mode activates when `-Model` contains `ps-helper` (case-insensitive) and `-System` is empty. psq adds no `system` field, and prepends a context header unless the prompt already starts with `[CTX:`. The expected JSON keys are `command`, `explanation`, `risk`, `requires_admin`, and `ps_version`.

Fallback text mode activates for another model or an explicit `-System`. An explicit system prompt is sent; `-Command` with no system prompt adds a concise command-only system prompt. Markdown PowerShell fences are stripped in command mode.

If native JSON cannot be parsed, psq emits a warning and prints the raw response.

## Safety net

The safety net is independent of the model's risk label. It detects modifying/destructive commands including remove, stop, restart, clear, disable, rename, move, uninstall/reset/unregister/set operations (except `Set-Location`), volume formatting, archive compression, process/start-expression operations, registry operations, and common destructive shell commands.

A dangerous command without effective `-WhatIf` is forced to `DESTRUCTIVE`, marked `MissingWhatIf`, and shown with a red `[ALERT]`. `-WhatIf:$false` does not satisfy the check.

These checks reduce accidental execution but are not a security boundary. Review every generated command.

## Profile installer

```powershell
.\install-profile-alias.ps1
.\install-profile-alias.ps1 -Force
```

`-Force` replaces an existing `# psq helper: psq alias` block (including legacy blocks without `# end psq helper`). Without `-Force`, if the installed version matches, installation is skipped; if a different or unknown version is found, `install-profile-alias.ps1` asks for confirmation before updating (WinForms dialog on Windows, console prompt fallback).

Restart PowerShell or dot-source the profile:

```powershell
psq "Explain pipeline objects"
psq "List files" -Command
```

The generated function uses hashtable splatting and defaults to the aligned model at temperature `0.1`.

## Parameters

| Parameter | Position | Default | Description |
| --- | ---: | --- | --- |
| `Prompt` | 0 | required | Prompt sent to Ollama. |
| `Model` | 1 | `ps-helper:2.5.4` | Ollama model name (local default tag; pass `a-adnane/ps-helper-1.5b-q8:v2.5` for the published Hub tag). |
| `System` | n/a | `""` | Optional fallback system prompt. |
| `Endpoint` | n/a | `http://localhost:11434/api/generate` | Ollama generate API endpoint. |
| `Save` | n/a | off | Append timestamped UTF-8/no-BOM output to `psq-history.log` in the current directory. |
| `Temperature` | n/a | `0.1` | Ollama sampling temperature. |
| `Command` | n/a | off | Request and process a PowerShell command. |
| `Execute` | n/a | off | Implies `-Command` and enables opt-in execution. |

## Pester tests

Pester 3.4 or 5.x can run the suite:

```powershell
Import-Module Pester
Invoke-Pester -Script .\tests\psq.Tests.ps1
```

For Pester 5, script-based discovery is also supported:

```powershell
Invoke-Pester -Path .\tests
```

The suite mocks HTTP and console input and does not require Ollama or execute external commands.

## Limitations & Safety Notes

- **Small Model Behavior (1.5B):** Despite scoring **48/51 (0 critical)** on the unseen v2.4 benchmark, a 1.5B quantized model can still occasionally misclassify a command's risk level, omit `-WhatIf`, or return a command for an out-of-scope query (such as math or Python requests).
- **Never Rely Solely on the Model:** Always use a deterministic wrapper (like the `psq` RegEx safety net above) and review every command before execution.
- **No Live System Discovery:** The model only sees the `[CTX: ...]` header—it cannot inspect installed software, exact service names, or disk contents on your machine.

## Privacy

Queries go only to the configured Ollama endpoint (normally local). No external API or cloud service is called by the project.

## License

Released under the MIT License. See [LICENSE](LICENSE).
