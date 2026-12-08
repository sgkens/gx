---
title: gx commit
description: "git commit -m with a conventional prefix, a staged summary and a secrets guard"
order: 30
---

# `gx commit`

git commit -m with a conventional prefix, a staged summary and a secrets guard.

## Usage

```powershell
gx commit <message words> [options]
gx commit "message with # ; | & $" [options]
```

## Options

| Option | Description |
| --- | --- |
| `-Type feat -Scope cli` | builds "feat(cli): message" (type must be in the known list; feat! marks a breaking change) |
| `-Body "text"` | second paragraph of the message |
| `-Add path[,path...]` | git add -- &lt;paths&gt; first (only the selected files or pathspecs) |
| `-AddAll` | git add -A first (includes untracked files) |
| `-Tracked` | commit tracked changes only, like git commit -a |
| `-Amend` | amend HEAD (no message = keep it); refuses -Push if HEAD is already on the upstream |
| `-Push` | push afterwards (-u origin &lt;branch&gt; when there is no upstream) |
| `-Force` | with -Amend -Push: push with --force-with-lease |
| `-NoVerify / -Signoff` | --no-verify / -s |
| `-Live / -IT` | interactively prompt for Conventional Commit type, scope, breaking flag, subject, and body |
| `-NoGuard` | skip the secrets and size guard for this commit |

## Examples

```powershell
gx commit fix the parser bug -Add src/parser.ps1
gx commit add cache -Type feat -Scope api -Body "TTL is 5m" -Add src/cache.ps1,tests/cache.Tests.ps1 -Push
gx commit -Amend -Message "better wording"
```

## Notes

- The guard blocks .env files, keys, credentials files, files over 5 MB and token patterns, plus the literal value of your own token variables. It never prints what it matched.
- Quotes are mostly not needed (e.g. gx commit fix the parser bug); only quote a message that contains # ; | & &gt; &lt; $ or a word starting with -.

::: tip Terminal help
Run `gx help commit` or `gx commit -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
