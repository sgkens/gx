---
title: gx doctor
description: "versions, identity, credential helpers, token variables and a real credential test"
order: 20
---

# `gx doctor`

versions, identity, credential helpers, token variables and a real credential test.

## Usage

```powershell
gx doctor [-Fix [-Force]]
```

## Options

| Option | Description |
| --- | --- |
| `-Fix` | apply recommended global git defaults (only where unset) |
| `-Force` | with -Fix: also overwrite existing values |

## Examples

```powershell
gx doctor
gx doctor -Fix
```

## Notes

- Prints token lengths, never values.

::: tip Terminal help
Run `gx help doctor` or `gx doctor -Help` in your terminal for this reference, or `gx help diagnose` for all commands in this section.
:::
