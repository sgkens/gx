---
title: gx setup
description: "origin (or another remote), push url and the env-reading credential helper"
order: 10
---

# `gx setup`

origin (or another remote), push url and the env-reading credential helper.

## Usage

```powershell
gx setup [-Name repo] [-Namespace ns] [-Push] [options]
```

## Options

| Option | Description |
| --- | --- |
| `-OriginType t` | gitlab \| github \| gitea \| forgejo \| custom (default from config originType; inferred from an existing remote) |
| `-Server host[:port]` | self-hosted server |
| `-Name / -Namespace / -User` | override what is resolved from the remote or folder |
| `-Remote name` | configure a remote other than origin (e.g. upstream) |
| `-TokenVar VAR` | override the token environment variable for this setup |
| `-TokenStorage` | Env (default: clean url + helper) \| Url (plaintext, opt-in) \| Manager (your credential manager) |
| `-PushUrl url` | separate push url |
| `-Push` | push -u afterwards |
| `-Force` | allow repointing a remote to a different host or repo |

## Examples

```powershell
gx setup
gx setup -Push
gx setup -Remote upstream -Namespace other -Name tool
gx setup -TokenStorage Url
```

## Notes

- Repointing replaces the selected remote's old fetch and push overrides. Pass -PushUrl to keep a separate push destination.
- -Push publishes the selected branch and sets upstream tracking. Setup -Force does not force the Git push.
- Migrates embedded tokens. Fills user.name/email from the config identity when the repo has none.
