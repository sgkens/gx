---
title: gx issue
description: "list, open, create, pull, or push hosted issues"
order: 150
---

# `gx issue`

list, open, create, pull, or push hosted issues.

## Usage

```powershell
gx issue list [-Label names] [-Count n]
gx issue open <number> [-File path] [-Force]
gx issue create -Title title [-Body markdown] [-Label names] [-Assigned users] [-Priority name]
gx issue create -File draft.md
gx issue pull <number> [-File gx-issue-<number>.md]
gx issue push [<number>] [-File path]
```

## Options

| Option | Description |
| --- | --- |
| `-Remote name / -OriginType provider` | choose the repository and issue provider |
| `-TokenVar VAR` | override the provider API token environment variable |
| `-Title / -Body / -Label / -Assigned` | issue fields, filters, or overrides for a Markdown draft |
| `-Priority name` | attach a label such as priority:medium |
| `-Count n` | maximum issues to list (default 25) |
| `-File path / -Force / -DryRun` | read, write, or open a local Markdown issue file |

## Examples

```powershell
gx issue list
gx issue open 42
gx issue create -Title 'Feature request' -Label feature -Assigned sgkens -Priority medium
gx issue pull 42
gx issue push -File gx-issue-42.md
```

## Additional Examples

```powershell
gx issue list [-Label bug] [-Count 25]
gx issue create -Title 'Feature request' -Body 'The requested behaviour' -Label feature -Assigned sgkens -Priority medium -DryRun
gx issue create -File issue-draft.md
```

## Notes

- Supports GitHub, GitLab, Gitea, and Forgejo. Downloaded Markdown contains reusable JSON front matter.

::: tip Terminal help
Run `gx help issue` or `gx issue -Help` in your terminal for this reference, or `gx help everyday` for all commands in this section.
:::
