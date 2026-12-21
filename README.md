# psq

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)](#prerequisites)
[![Ollama](https://img.shields.io/badge/Ollama-local-orange.svg)](https://ollama.com/)

**psq** is a local Windows PowerShell AI assistant powered by Ollama. It can answer general questions or generate PowerShell commands, while keeping command generation separate from execution.

## Features

- Works in Windows PowerShell 5.1+ and PowerShell 7+
- Sends non-streaming requests to a local Ollama REST API
- Supports custom models, system prompts, endpoints, and temperature
- Generates PowerShell commands with `-Command` without executing them
- Executes a generated command only with explicit `-Execute` use and confirmation
- Performs a risk check and requires explicit confirmation for potentially destructive commands
- Optionally appends timestamped output to `psq-history.log`
- Optional `psq` profile function

## Prerequisites

- Windows 10 or Windows 11
- Windows PowerShell 5.1 or PowerShell 7+
- Ollama installed and running locally
- A suitable model pulled in Ollama

For example:

```powershell
ollama pull a-adnane/ps-helper-1.5b-q8
```

The model name must match the name installed in Ollama. `ps-helper-1.5b-q8` is psq's default and may be replaced with `-Model`.

## Quick Start

From the repository directory:

```powershell
.\psq.ps1 -Prompt "Explain PowerShell hashtables"
```

### Usage examples

Basic assistant query:

```powershell
.\psq.ps1 "Why is the sky blue?"
```

Custom model:

```powershell
.\psq.ps1 "Summarize quantum tunneling" "qwen2.5:1.5b"
```

Generate a PowerShell command without running it:

```powershell
.\psq.ps1 -Prompt "List processes using the most CPU" -Command
```

Generate and offer to execute a command:

```powershell
.\psq.ps1 -Prompt "List files modified today" -Command -Execute
```

`-Execute` implies command mode. The script prints the generated command and asks for `[y/N]` confirmation. For potentially destructive commands, it shows a risk warning and requires a separate explicit `[y/N]` confirmation. Examples of flagged patterns include `Remove-Item`, `rm`, `del`, `Stop-Process`, `Format-Volume`, `Set-ExecutionPolicy`, and registry edits.

Use a system prompt:

```powershell
.\psq.ps1 "List three options" -System "Answer briefly and use numbered bullets."
```

Save the prompt and response:

```powershell
.\psq.ps1 "Write a haiku about automation" -Save
```

Saved entries are appended as UTF-8 to `psq-history.log` in the current directory.

Custom endpoint and temperature:

```powershell
.\psq.ps1 "Hello" -Endpoint "http://localhost:11434/api/generate" -Temperature 0.7
```

### Profile function

Run the optional installer from the repository directory:

```powershell
.\install-profile-alias.ps1
```

Restart PowerShell or dot-source the profile, then use:

```powershell
psq "Explain pipeline objects"
psq "List PowerShell 7 processes" -Command
psq "Show the 10 largest files in the current directory" -Command -Execute
psq "Write a release checklist" -Model "ps-helper-1.5b-q8" -Save
```

The installer creates the profile file and parent directory if needed, and does not duplicate the `psq` block when it is already installed.

## Parameters

| Parameter | Position | Default | Description |
| --- | ---: | --- | --- |
| `Prompt` | 0 | (required) | Prompt sent to the model. |
| `Model` | 1 | `ps-helper-1.5b-q8` | Ollama model name. |
| `System` | n/a | `""` | Optional system prompt override. |
| `Endpoint` | n/a | `http://localhost:11434/api/generate` | Ollama generate API endpoint. |
| `Save` | n/a | off | Appends timestamped output to `psq-history.log` in the current directory. |
| `Temperature` | n/a | `0.2` | Value passed to `options.temperature`. |
| `Command` | n/a | off | Requests a PowerShell command and does not execute it. |
| `Execute` | n/a | off | Requests command mode and, after confirmation, executes the generated command. |

## Safety

Command generation is not the same as command execution. `-Command` only generates and displays a command. `-Execute` additionally asks for confirmation before execution. Potentially destructive commands receive an additional risk warning and require explicit confirmation.

These checks are intended to reduce accidental execution; they are not a security boundary. Review every generated command before approving it, especially commands involving aliases, nested scripts, downloads, or encoded commands.

## Privacy

Queries are made only to the Ollama endpoint configured for the script, normally the local Ollama server. No external API or cloud service is called by this project. Prompts and model data remain on the local machine according to your Ollama and operating-system configuration.

## License

Released under the MIT License. See [LICENSE](LICENSE).
