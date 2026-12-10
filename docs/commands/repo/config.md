---
title: gx config
description: "show the effective configuration, open it, or write an example config file"
order: 60
---

# `gx config`

show the effective configuration, open it, or write an example config file.

## Usage

```powershell
gx config [-Reload]
gx config [reload|open|create]
gx config -Open
gx config -Create [-Force]
```

## Options

| Option | Description |
| --- | --- |
| `-Create / create` | write ~/.gx.json (or $env:GX_CONFIG) with an example and open it in the editor |
| `-Open / open` | open the config file in the configured default editor |
| `-Reload / reload` | reload the file and show the effective settings |

## Examples

```powershell
gx config
gx config -Create
gx config open
gx config -Reload
gx config reload
```

## Notes

- The file overlays the defaults at the top of gx.ps1. Unknown keys and bad patterns are reported here.
- The tui object configures every interactive GX panel; gradients affect border chrome, not command content.

::: tip Terminal help
Run `gx help config` or `gx config -Help` in your terminal for this reference, or `gx help repo` for all commands in this section.
:::
