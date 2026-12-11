# dotfiles

Personal config for [Omarchy](https://omarchy.org) (Arch + Hyprland) setups.
Only files that diverge from the Omarchy defaults in
`~/.local/share/omarchy/config/` are tracked here.

Two machines share this repo: shared config lives at the root, and anything
machine-specific (monitors, keyboard layout, bindings, waybar) lives under
`hosts/<machine>/` as an overlay applied on top of the shared base.

## Layout

| Path in repo | Installs to |
|---|---|
| `home/.*` | `~/` |
| `home/.zsh/` | `~/.zsh/` (sourced by `.zshrc`) |
| `bin/` | `~/.local/bin/` |
| `claude/` | `~/.claude/` (see `claude/README.md`) |
| `icons/default/` | `~/.icons/default/` |
| `packages/` | not installed as files — package manifests (see Packages) |
| `hosts/<machine>/` | `~/.config/<same path>` (overlay, after base) |
| everything else | `~/.config/<same path>` |

## Hosts

- **laptop** — Acer, eDP-1 2880x1800 + HDMI-A-1 1080p, PT layout, iGPU
  (`waybar/scripts/gpu.sh`), F-row quirk bindings, VRR, zero borders.
- **desktop** — DP-4 4K @ 1.5 + HDMI-A-2 1080p rotated 90°, US layout with
  RAlt compose, nvidia (`nvidia-smi` waybar module), 1px border, volume keys
  on Super+Alt+PgUp/PgDn, session restore at boot (see below).

## Install

```sh
git clone https://github.com/Chaingenhash/dotfiles ~/dotfiles
cd ~/dotfiles
HOST=laptop   # or: desktop

for f in home/.*; do [ -f "$f" ] && cp "$f" ~/; done
mkdir -p ~/.zsh && cp -r home/.zsh/. ~/.zsh/
cp -r icons/default ~/.icons/
mkdir -p ~/.local/bin && cp bin/* ~/.local/bin/
rsync -a --exclude README.md --exclude .git --exclude .gitignore \
      --exclude home --exclude icons --exclude claude --exclude bin \
      --exclude hosts --exclude packages ./ ~/.config/
rsync -a --exclude packages hosts/$HOST/ ~/.config/
cp -r claude/settings*.json claude/themes claude/mods ~/.claude/
```

## Packages

Apps I install on top of Omarchy, as pacman/yay manifests (sectioned,
comments allowed). Shared lists in `packages/`, hardware-specific ones in
`hosts/<machine>/packages/`:

```sh
grep -vhE '^#|^$' packages/pacman.txt hosts/$HOST/packages/pacman.txt 2>/dev/null \
  | sudo pacman -S --needed -
grep -vhE '^#|^$' packages/aur.txt hosts/$HOST/packages/aur.txt 2>/dev/null \
  | yay -S --needed -
```

Names like `cursor-bin`/`zed` resolve from the Omarchy package repo when on
Omarchy; on vanilla Arch move them to the AUR list. Omarchy's own base list
(`~/.local/share/omarchy/install/*.packages`) is never duplicated here —
install Omarchy first, then these.

Five things no manifest can express:

```sh
# zsh Tab completion menu, sourced at the end of home/.zshrc
git clone https://github.com/Aloxaf/fzf-tab ~/.zsh/fzf-tab

# herdr's only plugin (Lantern); config.toml itself is in herdr/
herdr plugin install aigorahub/herdr-lantern

# tmux plugin manager; then prefix + I inside tmux fetches resurrect/continuum
git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm

# toolchains pinned in mise/config.toml (node 25.9.0, flutter latest)
mise install

# Cartao de Cidadao, flatpak build -- the AUR package is the other half
flatpak install flathub pt.gov.autenticacao
```

On the **desktop**, `hypr/autostart.conf` sources `~/.config/hypr/session.conf`,
which is generated and not tracked — create it before the first reload:

```sh
touch ~/.config/hypr/session.conf   # or run hypr-session-save once
```

## Session restore (desktop)

`bin/hypr-session-save` snapshots the current windows (class, workspace,
monitor) into `session.conf`/`session-layout.tsv`; launch commands per window
class live in `hosts/desktop/hypr/session-apps.conf`. At boot, `session.conf`
relaunches everything and `bin/hypr-session-restore` corrects placement once
the windows have spawned. Nothing is pinned afterwards. Requires `jq`.

## What's customized

- **hypr** — per-host monitors/layout/bindings (see Hosts above); shared:
  opaque focused windows, Bibata-Modern-Ice cursor via `envs.conf`,
  fullscreen keeps waybar, Super+L locks.
- **waybar** — per-host: mpris module, kanji workspace icons, cpu/memory/GPU
  readouts (`gpu.sh` on the iGPU laptop, `nvidia-smi` on the desktop).
- **fonts** — Iosevka Nerd Font instead of JetBrainsMono, across ghostty,
  kitty, hyprlock, swayosd, fontconfig (desktop kitty stays JetBrainsMono).
- **terminals** — ghostty default (`xdg-terminals.list`), OSC52 toast off;
  alacritty carries an explicit Tokyo Night palette.
- **shell** — `home/.zshrc` mirrors Omarchy's bash setup in zsh (fzf-tab,
  starship, mise, zoxide, a zsh-safe `tsl`, the `ldk` alias; `ls` → eza
  comes from the sourced Omarchy aliases).
- **lg** — `home/.zsh/lazygit-workspace.zsh` makes lazygit workspace-aware,
  for projects split across many repos. A `.lgspace` file in a parent dir
  lists its repos; `lg` then opens a repo picker there and plain lazygit
  once you are inside one of them. Each workspace also gets its own lazygit
  state dir, so the recent-repos popup only ever lists that project. Run
  `lg -h` for the full contract. Supersedes the old `lg=lazygit` alias —
  unknown arguments are passed straight through.
- **omarchy shell** (Omarchy 4) — `omarchy/plugins/ginger_carrot.audio`, a
  clone of the stock audio panel with a per-app output dropdown (see its
  README; needs `omarchy restart shell` after edits); `guilhermearsenio.vpn`
  bar widget; cpu/gpu/mem bar scripts. Bar layout in
  `hosts/desktop/omarchy/shell.json` (nvidia gpu module).
- **claude code** — plugin set, hooks, theme; see `claude/README.md`.
- **opencode** — plugin pins (gemini-auth, superpowers).
- **misc** — btop layout, lazygit nerd fonts v3, mise toolchain pins,
  wiremix device naming, chromium theme extension.

## Not tracked

- `~/.config/git/config` — machine-local identity and credential helpers.
- `~/.XCompose` — only customization is a compose shortcut that expands to a
  personal email address.
- `~/.config/hypr/session.conf` / `session-layout.tsv` — generated by
  `hypr-session-save`.

Deliberately kept out of a public repo.
