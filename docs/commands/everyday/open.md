---
title: gx open
description: "open the repo, merge requests, issues, pipelines, a branch, a file... in the browser"
order: 130
---

# `gx open`

open the repo, merge requests, issues, pipelines, a branch, a file... in the browser.

## Usage

```powershell
gx open [repo|mr|new|issues|ci|branch|commit|tags|releases|<file>] [-Print]
```

## Options

| Option | Description |
| --- | --- |
| `-Print` | print the url only |
| `-Remote r` | use another remote |
| `-OriginType t` | override the detected host type |
| `-Live / -IT` | select the repository page to open; supports -Print |

## Examples

```powershell
gx open
gx open new
gx open ci -Print
gx open src/app.ps1
gx open -Live
```

## Notes

- URLs are built directly from the remote URL for GitLab, GitHub and Gitea/Forgejo (while gx issue and gx mr use provider APIs). Map self-hosted hosts under "hosts" in the config.
- Menus require a terminal and reject CI, -Quiet, -Json and -PassThru; Escape cancels. Tab cycles the display mode; type to filter.

::: tip Terminal help
Run `gx help open` or `gx open -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
