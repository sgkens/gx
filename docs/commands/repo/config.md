---
title: gx config
description: "show the effective configuration, or write an example config file"
order: 60
---

# `gx config`

show the effective configuration, or write an example config file.

## Usage

```powershell
gx config [-Reload]
gx config [reload]
gx config -Create [-Force]
```

## Options

| Option | Description |
| --- | --- |
| `-Create` | write ~/.gx.json (or $env:GX_CONFIG) with an example |
| `-Reload` | reload the file and show the effective settings |

## Examples

```powershell
gx config
gx config -Create
gx config -Reload
gx config reload
```

## Notes

- The file overlays the defaults at the top of gx.ps1. Unknown keys and bad patterns are reported here.
- The tui object configures every interactive GX panel; gradients affect border chrome, not command content.

::: tip Terminal help
Run `gx help config` or `gx config -Help` in your terminal for this reference, or `gx help repo` for all commands in this section.
:::
