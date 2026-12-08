---
title: gx gitconfig
description: "read, change, or export scoped Git settings"
order: 70
---

# `gx gitconfig`

read, change, or export scoped Git settings.

## Usage

```powershell
gx gitconfig [list|get|set|add|unset|export] [key] [-Scope Local|Global]
```

## Options

| Option | Description |
| --- | --- |
| `-Scope scope` | Local by default, or Global |
| `-Key key / -Value value` | select a key and supply a value for set or add |
| `-File path` | save export as a PowerShell script |
| `-IncludeSensitive` | show or export sensitive settings explicitly |
| `-Force / -DryRun` | replace an existing export or preview a change |

## Examples

```powershell
gx gitconfig list -Scope Global
gx gitconfig set pull.ff -Value only
gx gitconfig export -Scope Global -File git-settings.ps1
```

## Additional Examples

```powershell
gx gitconfig get user.email -Scope Local -Json
gx gitconfig set pull.ff -Value only -Scope Local
gx gitconfig add safe.directory -Value /path/to/repo -Scope Global
gx gitconfig unset pull.ff -Scope Local
gx gitconfig export -Scope Local -File repo-settings.ps1
```

## Notes

- Set replaces existing values, add appends, and unset removes all values for the key.

::: tip Terminal help
Run `gx help gitconfig` or `gx gitconfig -Help` in your terminal for this reference, or `gx help repo` for all commands in this section.
:::
