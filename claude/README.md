# Claude Code

Installs to `~/.claude/`. Only hand-written config lives here — everything
else in `~/.claude/` is runtime state (sessions, transcripts, caches,
`.credentials.json`) and is not tracked.

| File | What |
|---|---|
| `settings.json` | plugins + marketplaces, fullscreen TUI, `darky` theme, statusline, `pw-play` sound hooks on Stop/Notification, co-authored-by off |
| `statusline.sh` | responsive, wrapping statusline: model/effort, cwd/branch/PR, context %, prompt cache, rate limits, cost |
| `settings.local.json` | machine-local permission allowlist |
| `themes/darky.json` | dark theme with an orange accent |
| `mods/md-preview/` | mod: `.md` paths in replies become links that open a rendered preview pane |

## Plugins

Declared in `settings.json` and reinstalled by Claude Code on first run:
`caveman`, `superpowers`, `ui-ux-pro-max`, `frontend-design`, `claude-code-wakatime`.

`claude-code-wakatime` needs an API key in `~/.wakatime.cfg` (not tracked):

```ini
[settings]
api_key = waka_...
```

## Mods

Local mods, loaded from disk via `CLAUDE_CODE_PLUGIN_DIRS` in the `env` block
of `settings.json` (never published to a marketplace or org library, so only
this machine loads them; add more folders with `:`):

- **md-preview** — rewrites `.md` paths in assistant replies (backticked,
  spaces allowed; bare, without spaces) into links when the file exists.
  A single click (fullscreen layout) opens a docked pane with the file rendered
  as Markdown, re-read on change every 1.5 s. Ctrl+click still opens it
  normally. `/md-preview <path>` opens one by hand.

  ```sh
  claude plugin validate ~/.claude/mods/md-preview
  claude plugin test ~/.claude/mods/md-preview
  ```

  The engine writes `.claude-plugin/types/` on load (gitignored);
  `tsconfig.json` extends it for `tsc -p`.

## Skills

`~/.claude/skills/` holds symlinks, not files — recreate them by hand:

```sh
ln -s ~/Documents/SideQuest/claude-skills/skills/commit-review ~/.claude/skills/commit-review
ln -s ~/Documents/SideQuest/claude-skills/skills/commit-fix    ~/.claude/skills/commit-fix
ln -s ~/.local/share/omarchy/default/omarchy-skill             ~/.claude/skills/omarchy
```

`commit-review` / `commit-fix` live in the separate `claude-skills` repo.
`omarchy` ships with Omarchy.

## Not tracked

`~/.claude.json` (account id, machine id, per-project history) and
`~/.claude/projects/*/memory/` (project memories, several from work repos).

## Statusline

`statusline.sh` reads the status JSON on stdin and prints one line when it fits,
more when it does not:

```
[CAVEMAN] · Opus 5 high think · @Explore · dev/portal-sibs · ⎇ main · #128/APPROVED · ctx ███████░░░ 73% 146k/200k · cache warm 93% · 5h 31%(2h) 7d 76%(63h) · $1.23 1h15m +420/-77
```

It is responsive: Claude Code sets `COLUMNS` on every run, the script keeps
`COLUMNS - 4` (the margin Claude Code adds, beyond which it cuts with `…`),
packs the segments onto as many lines as the width needs (greedy, in display
order, min gap 3) and spreads each line evenly across the width. Claude Code
never wraps a statusline line itself. A resize alone does not re-run the script
(Claude Code only cuts the stale line with `…`), so `settings.json` sets
`statusLine.refreshInterval: 1` and the layout re-fits within ~1 s.

- **ctx** — `context_window.used_percentage` (already 0–100), bar recoloured at
  50 / 75 / 90, 20 cells on wide terminals (≥140 cols), 10 otherwise. The early
  warning before auto-compact.
- **cache** — `prompt_cache.warm` + `hit_ratio`. A cold cache is why a session
  suddenly costs more and answers slower.
- **5h / 7d / op / lim** — `rate_limits.*.utilization`, a 0–1 fraction
  (`YKt(e) = round(e*1000)/10` in the binary), with time to reset; the reset is
  hidden when it is further out than a week.
- **model** — `display_name`, `effort.level`, `thinking.enabled`,
  `fast_mode` (orange: it changes behaviour), `agent.name` when a subagent runs.
- **cost** — `total_cost_usd`, session duration, lines added/removed.

Branch comes from `git branch --show-current`, not from the payload's
`workspace.git_worktree` (undocumented shape). The caveman badge is inlined
from the plugin's own `caveman-statusline.sh`, with the same hardening
(rejects a symlinked flag, caps the read at 64 bytes, whitelists the modes) —
so a plugin update no longer breaks the statusline path.

Schema verified against Claude Code 2.1.330. Omitted on purpose:
`session_id`, `output_style`, `version`, and `exceeds_200k_tokens` (redundant —
the window size already shows `/1M` vs `/200k`).

## Note

`settings.json` hardcodes `/home/guilherme/.claude/statusline.sh` as an
absolute path. Change it if the repo is ever used under a different username.
