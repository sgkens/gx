# Changelog

## Unreleased (2026-12-09)

### Features
- feat(help): support section-level output in gx help (4dff317)
- feat(cli): add issue list/open/push, mr, changelog, commit -Live, and -SyncManifest (2a7a7c1)
- feat(tag): classify and customize tag annotations (6f138b6)
- feat(issue): create and download hosted issues (6907f4f)
- feat(gitconfig): administer and export scoped settings (df4b2af)
- feat(tui): group file status and connect help dividers (283b669)
- feat(tui): add configurable gradient borders (e671ff5)
- feat(cli): add configurable TUI panels (e71bf46)
- feat: add live selection and expand Git workflows (90c876e)
- feat: add standalone staging and polish gx workflows (8a82e52)
- feat(core-lib): embed shelldock in gx (c682e28)
- feat(cli): add staging workflows (079b382)
- feat(cli): improve interactive workflows and output (8dcf3cf)

### Fixes
- fix(pull): detect autostash conflicts via repo state and unmerged paths (25d22a9)
- fix(pull): detect autostash conflicts regardless of git exit code (f0e8abe)
- fix(rebase): reconcile config reload, setup helper, and add dispatch (17b948f)
- fix(cli): restore standalone add (b933f42)
- fix(setup): align remote routing and upstream tracking (9195356)
- fix(completion): prevent native launcher recursion (da3e80b)
- fix(cli): reload palettes and frame interactive logs (d2c9977)
- fix(cli): preserve native Git paging and output (cd43a18)
- fix(config): honor updated token variables in GX setup (cd7ec99)
- fix: harden gx commit guards and branch operations (2b8106f)
- fix: read credentials through PowerShell by default (826a931)

### Documentation
- docs(theme): style links with GX blue and purple accent colours (c68793c)
- docs(splash): link all referenced commands, props, and params in hero cards (261e4da)
- docs(commit): note that commit message quotes are mostly not needed (9a160af)
- docs(getting-started): add Import-Module load example (95149cb)
- docs(logo): extract banner glyph to gx.svg for README and VitePress (0a77e21)
- docs(vitepress): expand config reference, workflows guide, and command examples (97b7279)
- docs(vitepress): replace Starlight with VitePress docs site (d7e2c36)
- docs(starlight): update README SOT and scaffold Starlight docs site (c0416a8)

### Other
- chore(remove): removed context-source (ac4771e)
- ci: run PowerShell checks in GitHub Actions (f8eba7c)
- Merge pull request #5 from sgkens/develop (52b2f4c)
- Merge pull request #4 from sgkens/main (9c52658)
- Merge pull request #3 from sgkens/develop (65cfed0)
- Merge pull request #2 from sgkens/develop (018d709)
- Merge pull request #1 from sgkens/fix/powershell-token-helper (41711ca)
- Merge branch 'develop' into fix/powershell-token-helper (273dd42)
- chore: update changelog and readme.md (7c1ee44)
- chore(docse): update readme to relect new features (0555d2e)
- Merge branch 'develop' into 'main' (7f541bb)
