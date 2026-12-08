# Configuration & TUI

GX reads `~/.gx.json` (or `$env:GX_CONFIG`) and merges it over built-in defaults. Run `gx config` to inspect effective settings, or `gx config -Reload` after editing.

## Key sections

| Key | Purpose |
| --- | --- |
| `user`, `namespace`, `branch`, `logCount` | Default identity, namespace for bare repo names, default branch, and log length |
| `originType` | Default provider for new remotes (`gitlab`, `github`, `gitea`, `custom`) |
| `providers`, `hosts` | Server URLs, token env var names, and self-hosted domain mappings |
| `guard` | `enabled`, `maxFileMB`, `allowPaths`, `extraNamePatterns`, `extraContentPatterns` |
| `palette` | xterm-256 codes (`label`, `ok`, `warn`, `err`, `dim`, `subject`, `body`, `staged`, `deleted`, `modified`, `created`, `untracked`, `menu`) |
| `tui` | Interactive panel framing (`enabled`, `showBorder`, `borderStyle`, `padding`, `width`, `maxWidth`, `titleAlign`, `gradient`) |

## Example TUI & palette configuration

```json
{
  "user": "sgkens",
  "originType": "gitlab",
  "tui": {
    "enabled": true,
    "showBorder": true,
    "borderStyle": "Rounded",
    "padding": 1,
    "maxWidth": 120,
    "gradient": {
      "enabled": true,
      "mode": "Horizontal",
      "steps": 4,
      "start": [0, 150, 255],
      "end": [255, 0, 150],
      "colorMode": "Auto"
    }
  }
}
```

::: warning Script & CI safety
When output is redirected, or `-Quiet`, `-Json`, or `-PassThru` is passed, TUI borders and ANSI gradients are automatically disabled so structured output stays clean.
:::
