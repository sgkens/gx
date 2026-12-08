---
title: gx doctor
description: "versions, identity, credential helpers, token variables and a real credential test"
sidebar:
  order: 20
---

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
