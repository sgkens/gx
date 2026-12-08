# Changelog

All notable changes to `gx` are recorded in this file.

## Unreleased

### Fixed

- Reload user configuration before each command and let an explicit provider token setting replace a stale repository helper on setup.
- Check staged blob sizes and scan added patch lines without relying on the working copy or the user's diff configuration.
- Preserve branches when undo reaches a shallow history boundary and count merge commits along the first-parent history.
- Honor the requested remote when switching to a remote branch, and treat explicit staging and unstaging paths literally.
- Preserve other push destinations when removing credentials from a remote’s configured push URLs.

### Changed

- Organize the standalone script into foldable regions and separate commit guard checks from the commit workflow.
- Use pastel orange for tracked status paths and soft green for untracked paths, with matching commit summaries and separate status branch/commit accents.
- Use soft cyan for log authors and muted teal for dates; expose the new accents through the shared palette.

### Added

- Configurable `palette.menu` colour/bold/italic roles, with grey italic descriptions, pastel magenta ref hashes and bold pastel menu controls; short hashes appear in branch and ref selectors.
- Explicit `-Live` / `-IT` selection for switch, branch, log refs, diff bases, ignore templates and browser destinations, using an embedded GX adaptation of Rivet's smenu with filtering, paging, display modes and resize handling.
- A masked command writer enabled by PowerShell's `-Debug` common parameter, showing Git commands before their output and recording them in `Data.debug` without changing normal logs or command tracing.
- Safe standalone `gx rebase [base]` workflows with default-branch resolution, autostash, interactive todo editing, ref updates, dry-run previews, structured output, and guided continue/skip/abort conflict recovery.
- First-class `gx stage` and `gx unstage` workflows with literal path handling, tracked/all/intent-to-add modes, interactive patch selection, unborn-branch safety, dry-run previews, and structured index summaries.
- Manifest-derived help version and prerelease metadata, token-aware banner coloring, and italic moon-delimited option hints.
- Rounded, titled panels across every interactive GX mode, with native Git log and diff output, ANSI-aware clipping of panel text, chrome-only tokenizer gradients, xterm-256 fallback, and validated `tui` JSON settings.
- Gradient colours on all four panel edges, with two to six configurable colour steps and a setting to hide the frame.
- `gx gitconfig` reads, updates, and exports local and global Git settings.
- `gx issue` creates issues and downloads reusable Markdown on GitHub, GitLab, Gitea, and Forgejo.

### Fixed

- `gx config reload` rereads the file and recognises existing log and status palette settings, including configurations using the `pallete` spelling.
- Interactive `gx log` wraps full lines inside the frame and honours Git's pager settings.
- Native launcher tab completion uses the PowerShell script's parameter metadata without resolving `gx` again.
- `gx setup -Force` honours an explicitly chosen provider and replaces old fetch and push overrides when changing repositories.
- Setup establishes tracking for an untracked current branch, including before its first commit.
- Restored `gx add` with literal paths, the legacy staging switches, and file completion.

### Changed

- `gx status` groups staged, unstaged, untracked, and conflicted paths, with configurable colours for file states and config labels.
- Interactive help joins its section headings to the panel border with matching divider glyphs and colours.
- Annotated tags default to `snapshot` or `release` based on the SemVer qualifier and accept custom text via `-Annotation`.

## 0.1.0

### Added

- Individual path staging through `gx commit -Add`.
- Optional module packaging that exports only `gx`.
- GitLab CI checks for Pester coverage and PSScriptAnalyzer findings.

### Fixed

- Explicit setup provider changes select that provider's server, with `-Force` required to repoint an existing remote; explicit servers take precedence during provider inference.

- Display token variables using PowerShell `$env:` syntax and preserve whitespace and shell metacharacters in helper credentials.

- Reject credential-bearing HTTP push URLs before changing repository configuration unless URL token storage is explicitly selected.
- Preserve a local tag when remote deletion is refused for missing `-Force`.
- Propagate streamed `git log` and `git diff` failures to `-PassThru` and `$LASTEXITCODE`.
- Report persistent command-trace write failures in result data.
- Check native browser-launch exit codes on macOS and Linux.
