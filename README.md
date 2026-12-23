# psq

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)](#prerequisites)
[![Ollama](https://img.shields.io/badge/Ollama-local-orange.svg)](https://ollama.com/)

# psq (`ollama-ps-helper`)

`psq` is a local Windows PowerShell AI assistant powered by Ollama and aligned with **`a-adnane/ps-helper-1.5b-q8` (v2.4)**. It converts natural-language prompts (EN/FR) into strict, context-aware PowerShell commands while keeping command generation separate from execution.

## Features

- Works in **Windows PowerShell 5.1+** and **PowerShell 7+**
- Native **v2.4 JSON mode** for `ps-helper-1.5b-q8`:
  - Automatic `[CTX: ps=..., admin=..., cwd=...]` context injection
  - No `SYSTEM` prompt injected by default
  - Strict JSON parsing (`command`, `explanation`, `risk`, `requires_admin`, `ps_version`)
- **Deterministic RegEx + `-WhatIf` safety net** independent of the model's reported `risk` tag
- Opt-in execution (`-Execute`) with `[Y/n]` confirmation for `SAFE` commands and explicit uppercase `YES` confirmation for `DESTRUCTIVE` commands
- Executes validated commands via `[ScriptBlock]::Create(...)`
- Automatic **text fallback mode** when using another `-Model` or an explicit `-System` prompt
- UTF-8 (no BOM) REST API requests to local Ollama and optional logging to `psq-history.log` (`-Save`)
- Profile installer (`install-profile-alias.ps1`) with `-Force` update support

## Model Performance (`ps-helper-1.5b-q8` v2.4)

Evaluated on an unseen **51-prompt bilingual (FR/EN) benchmark**:

- **Score:** **48/51** (`14/15` read-only, `13/13` modifying, `5/5` complex paths, `4/4` traps, `4/4` typos)
- **Critical failures:** **0**

## Prerequisites

- Windows 10 or Windows 11
- Windows PowerShell 5.1 or PowerShell 7+
- Ollama installed and running locally
- Pull the default model:

```powershell
ollama pull a-adnane/ps-helper-1.5b-q8
```

## Quick Start

From the repository directory:

```powershell
# Safe query (English) — strict JSON mode with automatic [CTX: ...]
.\psq.ps1 "Show the network adapters and their status"

# Safe query with execution prompt (French)
.\psq.ps1 "Quel est le fuseau horaire de ce PC ?" -Execute

# Destructive query — flags red alert if -WhatIf is missing
.\psq.ps1 "Disable the Ethernet network adapter"
```

## Usage Examples

### Generic text fallback with another model
```powershell
.\psq.ps1 "Summarize quantum tunneling" -Model "qwen2.5:1.5b"
```

### Custom system prompt (switches to text mode)
```powershell
.\psq.ps1 "List three options" -System "Answer briefly using numbered bullets."
```

### Command extraction with another model
```powershell
.\psq.ps1 "List processes using the most CPU" -Model "qwen2.5-coder:1.5b" -Command
```

### Save output to `psq-history.log`
```powershell
.\psq.ps1 "List PowerShell 7 processes" -Save
```

### Custom endpoint and temperature
```powershell
.\psq.ps1 "Show free disk space" -Endpoint "http://localhost:11434/api/generate" -Temperature 0.1
```

## Profile Installation

Run the optional installer from the repository directory:

```powershell
.\install-profile-alias.ps1

# To overwrite an existing psq profile block
.\install-profile-alias.ps1 -Force
```

Reload your profile:

```powershell
. $PROFILE
```

Then call `psq` from anywhere:

```powershell
psq "Show the 10 largest files in the current directory"
psq "List running services" -Execute
psq "Find .bak files in D:\temp" -Save
```

## Parameters

| Parameter | Position | Default | Description |
|---|---|---|---|
| `Prompt` | 0 (required) | — | Prompt sent to the model. |
| `Model` | 1 | `a-adnane/ps-helper-1.5b-q8` | Ollama model name. Models matching `ps-helper` use strict JSON mode when `-System` is empty. |
| `System` | n/a | `""` | Optional system prompt override (forces text fallback mode). |
| `Endpoint` | n/a | `http://localhost:11434/api/generate` | Ollama generate API endpoint. |
| `Save` | n/a | off | Appends timestamped UTF-8 output to `psq-history.log` in the current directory. |
| `Temperature` | n/a | `0.1` | Value passed to `options.temperature`. |
| `Command` | n/a | off | Requests command-only extraction in non-`ps-helper` fallback mode. |
| `Execute` | n/a | off | Prompts for confirmation and executes the generated command (`[Y/n]` for `SAFE`, uppercase `YES` for `DESTRUCTIVE`). |

## Safety

- Command generation is **never** executed automatically. `-Execute` is always opt-in.
- The local RegEx safety net inspects generated commands for modifying/destructive cmdlets (`Remove-`, `Stop-`, `Restart-`, `Clear-`, `Disable-`, `Rename-`, `Move-`, `Uninstall-`, `Reset-`, `Unregister-`, `Set-`, `Format-Volume`, `Invoke-Expression`, `reg add/delete`, etc.).
- If a modifying/destructive command is missing `-WhatIf`, `psq` forces the risk level to **`DESTRUCTIVE`**, displays a red alert, and requires typing **`YES`** in uppercase to run.
- Always review generated commands before approving execution.

## Privacy

Queries are sent only to the configured Ollama endpoint (localhost by default). No external API or cloud service is called by this project.

## License

Code in this repository is released under the **MIT License** (see `LICENSE`). The `a-adnane/ps-helper-1.5b-q8` model weights are distributed separately under the **Apache 2.0 License**.
