---
title: gx sweep
description: "one table for many repos; finds and migrates plaintext tokens"
order: 30
---

# `gx sweep`

one table for many repos; finds and migrates plaintext tokens.

## Usage

```powershell
gx sweep [folders...] [-Depth n] [-Fix]
```

## Options

| Option | Description |
| --- | --- |
| `-Depth n` | how deep to look (default 2) |
| `-Detail Full` | list every remote per repo |
| `-Fix` | migrate remotes that hold a token to the env helper |
| `-TokenVar VAR` | for hosts gx cannot infer |
| `-Force` | migrate even when the embedded token differs from the env var |

## Examples

```powershell
gx sweep ~/src
gx sweep ~/src -Fix -DryRun
gx sweep -Depth 3
```

## Notes

- -Fix never touches a repo whose env var is unset (it would stop working). Roots default to "roots" in the config.

::: tip Terminal help
Run `gx help sweep` or `gx sweep -Help` in your terminal for this reference, or `gx help diagnose` for all commands in this section.
:::
