# Workflows, Guardrails & Scripting

This guide covers cross-cutting GX capabilities that span multiple commands.

## Terminal Help & Section Discovery

GX's built-in CLI help is self-documenting and supports both individual commands and whole sections:

```powershell
gx -Help                 # Full overview across all sections
gx help everyday         # Only Everyday commands
gx help repo             # Only Repo Setup & Releases commands
gx help diagnose         # Only Diagnose & SemVer commands
gx help everywhere       # Common flags available on every command
gx commit -Help          # Detailed help for a single command
gx help issue            # Equivalent to gx issue -Help
```

## Secrets & File-Size Guard

Every `gx commit` (and `gx init -Message`) inspects staged changes before creating a commit:

- Blocks `.env` files (while allowing `.env.example`, `.env.sample`, `.env.template`, `.env.dist`), private keys, certificates, and credential files.
- Scans file contents for GitLab (`glpat-`), GitHub (`ghp_`, `github_pat_`), AWS (`AKIA...`), Slack (`xox...`), private key blocks, and literal values of any configured token env vars.
- Blocks files exceeding `guard.maxFileMB` (default `5` MB).
- Bypass once with `-NoGuard`, or whitelist test fixtures via `guard.allowPaths`.

## Interactive Selection (`-Live` / `-IT`)

Supported modes (`switch`, `branch`, `log`, `diff`, `ignore`, `open`, `commit`) accept `-Live` (alias `-IT`) in an interactive terminal:

```powershell
gx switch -Live          # Filter and pick a local or remote branch
gx log -Live             # Pick a branch/tag to inspect
gx commit -Live -AddAll  # Guided Conventional Commit prompt (type, scope, breaking, subject, body)
```

`-Live` refuses non-interactive sessions (`CI`, redirected output, `-Quiet`, `-Json`, `-PassThru`) rather than hanging.

## Scripting Contracts (`-PassThru`, `-Raw`, `-Json`, `-CommandTrace`)

Every mode (except `log`/`diff` for `-Json`) supports structured output:

```powershell
$r = gx status -PassThru -Quiet
$r.Ok                    # Boolean overall status
$r.ExitCode              # 0 on success, 1 on failure
$r.Rows                  # Structured status rows (Level, Label, Value)
$r.Data                  # Mode-specific structured payload (e.g. Sent + Issue/MR on create/push/update)

gx issue create -Title "Bug" -Raw
gx semver -Json | ConvertFrom-Json
gx setup -DryRun -CommandTrace -PassThru
```

When `jq` is on `PATH`, `-Json` formats output through `jq`; otherwise it falls back to PowerShell JSON cleanly. `-Raw` emits the raw mode payload directly to the pipeline (suppressing normal terminal output).

## Environment Variables

| Variable | Purpose |
| --- | --- |
| `GITLAB_API_KEY`, `GITHUB_API_KEY`, `GITEA_API_KEY`, `FORGEJO_API_KEY` | Provider API and Git HTTPS helper tokens |
| `GX_USER`, `GX_NAMESPACE` | Override `user` / `namespace` for the current shell |
| `GX_CONFIG` | Alternate path for `.gx.json` (default `~/.gx.json`) |
| `GX_TRACE_LOG` | File path for `-CommandTrace` JSONL/log entries |
| `GX_EDITOR`, `VISUAL`, `EDITOR` | Editor used by `gx issue open <number>` |
| `NO_COLOR` | Disables all ANSI colours and TUI border styling |
