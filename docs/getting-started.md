# Getting Started

## Requirements

- **PowerShell 7.3+** (`pwsh`) on Linux, macOS, or Windows
- **Git** on `PATH`
- Optional: `jq` for pretty-printed `-Json` output

## Load GX in your session

::: code-group

```powershell [Import-Module (Recommended)]
Import-Module ./gx.psd1
gx -Help

# Or persist in your PowerShell profile:
Add-Content $PROFILE 'Import-Module "$HOME/gx/gx.psd1"'
```

```powershell [Dot-source]
. ./gx.ps1
gx -Help
```

```powershell [Direct script]
./gx.ps1 status
./gx.ps1 commit feat: add parser -AddAll
```

```bash [Shell wrapper]
./gx status
./gx issue list
```

:::

::: info Unquoted commit messages
Quotes are mostly not needed for `gx commit` (e.g. `gx commit fix the parser bug -AddAll`). Only quote a message when it contains PowerShell special characters (`# ; | & > < $`) or a word starting with `-`.
:::

## Common flags everywhere

| Flag | Behaviour |
| --- | --- |
| `-DryRun` | Preview mutating Git/API commands without changing state |
| `-PassThru` | Return structured `[pscustomobject]` (`Mode`, `Ok`, `ExitCode`, `Rows`, `Data`) |
| `-Json` | Emit machine-readable JSON (implies `-Quiet`) |
| `-Quiet` | Suppress terminal output while keeping exit code and `-PassThru` |
| `-CommandTrace` | Record every Git command, exit code, and duration |
| `-Live` / `-IT` | Interactive selection or guided prompt where supported |

::: tip Next step
Run `gx config -Create` to generate `~/.gx.json` and customize your user, providers, palette, and TUI panel settings.
:::
