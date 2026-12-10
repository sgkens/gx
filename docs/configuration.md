# Configuration & TUI Reference

GX reads `~/.gx.json` (or `$env:GX_CONFIG`) and merges it over built-in defaults in `_GxDefaultConfig`. Unknown keys and invalid values are reported in `gx config` without crashing.

- Run `gx config` to inspect the active configuration, resolved paths, and any validation notes.
- Run `gx config -Create` (or `-Force` to overwrite) to write a starter config file.
- Run `gx config -Reload` (or `gx config reload`) after editing the file in an active session.

---

## Core Identity & Behaviour

| Key | Default | Description |
| --- | --- | --- |
| `user` | `"sgkens"` | Default username (overridden per shell by `$env:GX_USER`) |
| `namespace` | `null` | Default namespace for bare repo names (falls back to `$env:GX_NAMESPACE`, then `user`) |
| `originType` | `"gitlab"` | Default provider for new remotes (`gitlab`, `github`, `gitea`, `custom`) |
| `branch` | `"main"` | Default initial branch for `gx init` and fallback target branch |
| `logCount` | `25` | Default `-Count` for `gx log` (`0` = unlimited) |
| `tokenHelperShell` | `"PowerShell"` | Credential helper shell (`PowerShell` or `Sh`). Re-run `gx setup` to refresh existing helpers |
| `roots` | `[]` | Default root folders scanned by `gx sweep` |
| `traceLog` | `null` | File path where `-CommandTrace` appends entries (also `$env:GX_TRACE_LOG`) |
| `editor` | `null` | Editor executable/command for `gx issue open` (defaults to `zed` if in `PATH`, else `core.editor` / `code` / `nano` / `vi`) |

---

## Providers & Self-Hosted Hosts

### `providers`

Built-in providers (`gitlab`, `github`, `gitea`, `forgejo`, `custom`) support `server` and `tokenVar`:

```json
{
  "providers": {
    "gitlab":  { "server": "gitlab.com", "tokenVar": "GITLAB_API_KEY" },
    "github":  { "server": "github.com", "tokenVar": "GITHUB_API_KEY" },
    "gitea":   { "server": null, "tokenVar": "GITEA_API_KEY" },
    "forgejo": { "server": null, "tokenVar": "FORGEJO_API_KEY" }
  }
}
```

### `hosts`

Map self-hosted domains to a built-in provider type for token resolution, `gx open`, `gx issue`, and `gx mr`:

```json
{
  "hosts": {
    "git.corp.example": "gitlab",
    "code.example": "forgejo"
  }
}
```

### `identity` and `identities`

Written to a repo's **local** Git config (`user.name` / `user.email`) on `gx setup`, `gx clone`, or `gx init` **only when unset**:

```json
{
  "identity": { "name": "Your Name", "email": "you@example.com" },
  "identities": {
    "github.com": { "name": "Your Name", "email": "you@users.noreply.github.com" }
  }
}
```

---

## Commits, SemVer & `.gitignore`

### `commitTypes` and `commitTypesAdd`

- Default `commitTypes`: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, `revert`, `wip`, `deps`, `release`.
- Use `commitTypes` to replace the list, or `commitTypesAdd` to append custom types (e.g. `["hotfix"]`).

### `semver`

```json
{
  "semver": {
    "tagSuffix": null
  }
}
```

- `null`: automatic tag family detection (prefers stable tags, falls back to `-release` tags).
- `""`: stable tags only (`v1.2.3` / `1.2.3`).
- `"-release"`: literal suffix family (overridden by `gx semver -TagSuffix`).

### `gitignore`

```json
{
  "gitignore": {
    "default": ["secrets", "os", "editor"],
    "templates": {
      "terraform": [".terraform/", "*.tfstate", "*.tfstate.*"]
    }
  }
}
```

Built-in templates (`gx ignore -List`): `secrets`, `os`, `editor`, `powershell`, `node`, `python`, `dotnet`, `hugo`, `jekyll`, `eleventy`, `php`, `rust`, `go`.

### `recommended`

Global Git defaults applied by `gx doctor -Fix` (only where unset unless `-Force` is passed):

```json
{
  "recommended": {
    "init.defaultBranch": "main",
    "push.autoSetupRemote": "true",
    "fetch.prune": "true",
    "pull.ff": "only"
  }
}
```

---

## Secrets & Size Guard (`guard`)

`gx commit` scans staged changes before committing (bypass once with `-NoGuard`):

| Key | Default | Description |
| --- | --- | --- |
| `enabled` | `true` | Enable or disable the guard globally |
| `maxFileMB` | `5` | Maximum allowed file size in MB |
| `allowPaths` | `[]` | Wildcard paths skipped by the guard (e.g. `"tests/fixtures/*"`) |
| `extraNamePatterns` | `[]` | Additional `{ "re": "...", "why": "..." }` filename rules |
| `extraContentPatterns` | `[]` | Additional `{ "re": "...", "name": "..." }` content rules |

Built-in protections block `.env` files (allowing `.env.example`/`.sample`/`.template`/`.dist`), private keys/certs (`.pem`, `.key`, `.p12`, `.pfx`, `.jks`, `.kdbx`, `.ppk`, `id_rsa`, `id_ed25519`), `.netrc`/`.npmrc`/`.pypirc`/`.git-credentials`, GitLab/GitHub/AWS/Slack token patterns, and literal values of configured token environment variables.

---

## Palette & Menu Styling (`palette`)

All colour slots accept xterm-256 integers (`0`–`255`) or `null` to keep the built-in default (both `palette` and `pallete` spellings are accepted):

| Slot | Default | Used For |
| --- | --- | --- |
| `label`, `ok`, `warn`, `err`, `dim`, `hash`, `mode` | `39, 114, 214, 203, 244, 214, 141` | General CLI rows, headers, hashes, and modes |
| `subject`, `body`, `author`, `date` | `252, 250, 117, 109` | `gx log` metadata |
| `staged`, `deleted`, `modified`, `created`, `untracked` | `114, 203, 216, 81, 151` | Grouped `gx status` entries |
| `kvBracket`, `kvKey`, `kvValue`, `kvType`, `kvInfo`, `kvWarn`, `kvError` | `13, 12, 8, 6, 7, 3, 1` | Structured key/value output (`gx config`, `gx doctor`) |

### `palette.menu`

Live interactive menus (`-Live`) have independent style roles accepting a `0..255` integer or `{ "color": 183, "bold": true, "italic": false }`:

| Role | Default Colour | Bold | Italic |
| --- | --- | --- | --- |
| `title` | `183` | `true` | `false` |
| `controls` | `117` | `true` | `false` |
| `label` | `252` | `false` | `false` |
| `selected` | `151` | `true` | `false` |
| `description` | `244` | `false` | `true` |
| `hash` | `182` | `false` | `false` |
| `border` | `60` | `false` | `false` |

---

## TUI Panels & Chrome Gradients (`tui`)

| Key | Default | Allowed / Range |
| --- | --- | --- |
| `enabled` | `true` | `true` \| `false` |
| `showBorder` | `true` | `true` \| `false` (keep colours without a frame) |
| `borderStyle` | `"Rounded"` | `"Rounded"` \| `"Thin"` \| `"Double"` |
| `padding` | `1` | `0`–`8` |
| `width` | `0` | `0`–`500` (`0` = terminal width) |
| `maxWidth` | `120` | `0`–`500` (`0` = no cap) |
| `titleAlign` | `"Left"` | `"Left"` \| `"Center"` \| `"Right"` |
| `borderRole`, `titleRole`, `contentRole` | `"dim"`, `"mode"`, `"none"` | `"none"` or any palette slot |

### `tui.gradient`

| Key | Default | Allowed / Range |
| --- | --- | --- |
| `enabled` | `true` | `true` \| `false` |
| `mode` | `"Horizontal"` | `"Horizontal"` \| `"Vertical"` \| `"PerToken"` |
| `steps` | `4` | `2`–`6` |
| `start` | `[0, 150, 255]` | `[R, G, B]` (`0`–`255`) |
| `end` | `[255, 0, 150]` | `[R, G, B]` (`0`–`255`) |
| `colorMode` | `"Auto"` | `"Auto"` \| `"TrueColor"` \| `"Xterm256"` |

::: warning Script & CI safety
When output is redirected, or `-Quiet`, `-Json`, or `-PassThru` is passed, TUI borders and ANSI escapes are automatically disabled so structured output stays clean.
:::

---

## Spinners (`spinner`)

ShellDock spinners run during long-running Git operations (`add`, `commit`, `clone`, `fetch`, `pull`, `push`) and API requests (`gx issue`, `gx mr`):

| Key | Default | Allowed / Range |
| --- | --- | --- |
| `enabled` | `true` | `true` \| `false` |
| `type` | `"line"` | `"line"` \| `"bounce"` \| `"bar"` \| `"dots"` \| `"pulse"` \| custom key in `types` |
| `intervalMs` | `100` | `25`–`2000` |
| `types` | built-in presets | Object mapping preset names to non-empty arrays of 1–8 printable ASCII frames |

---

## Complete `gx.example.json` Layout

```json
{
  "user": "sgkens",
  "namespace": "sgkens",
  "branch": "main",
  "originType": "gitlab",
  "tokenHelperShell": "PowerShell",
  "logCount": 25,
  "editor": "zed",
  "semver": { "tagSuffix": null },
  "roots": ["~/src"],
  "providers": {
    "gitlab":  { "server": "gitlab.com", "tokenVar": "GITLAB_API_KEY" },
    "github":  { "server": "github.com", "tokenVar": "GITHUB_API_KEY" },
    "gitea":   { "server": "git.example.com", "tokenVar": "GITEA_API_KEY" }
  },
  "hosts": { "git.corp.example": "gitlab" },
  "identity": { "name": "sgkens", "email": "you@example.com" },
  "commitTypesAdd": ["hotfix"],
  "guard": { "enabled": true, "maxFileMB": 5, "allowPaths": ["tests/fixtures/*"] },
  "tui": {
    "enabled": true,
    "showBorder": true,
    "borderStyle": "Rounded",
    "padding": 1,
    "width": 0,
    "maxWidth": 120,
    "titleAlign": "Left",
    "gradient": { "enabled": true, "mode": "Horizontal", "steps": 4, "start": [0, 150, 255], "end": [255, 0, 150], "colorMode": "Auto" }
  },
  "spinner": {
    "enabled": true,
    "type": "line",
    "intervalMs": 100,
    "types": {
      "line": ["|", "/", "-", "\\"],
      "custom": ["[>  ]", "[ > ]", "[  >]"]
    }
  }
}
```
