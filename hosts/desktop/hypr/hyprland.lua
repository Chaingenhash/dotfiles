-- Learn how to configure Hyprland: https://wiki.hypr.land/Configuring/Start/

-- Omarchy's bootstrap keeps path setup out of this user config.
dofile((os.getenv("OMARCHY_PATH") or "/usr/share/omarchy") .. "/default/hypr/bootstrap.lua")

-- Disable all Omarchy default bindings. Add your own in hypr/bindings.lua.
-- omarchy_default_bindings = false
--
-- Or disable only bindings for Omarchy's preinstalled apps/web apps while
-- keeping core window-manager bindings:
-- omarchy_preinstalled_bindings = false

-- Load Omarchy defaults.
require("default.hypr.omarchy")

-- Put your personal overrides in these files. They're loaded after Omarchy's
-- defaults so package updates can improve the defaults without rewriting your
-- ~/.config/hypr files.
require("hypr.monitors")
require("hypr.input")
require("hypr.bindings")
require("hypr.looknfeel")
require("hypr.autostart")

-- Toggle config flags dynamically.
require("default.hypr.toggles")

-- Add any other personal Hyprland configuration below.
-- o.window("qemu", { workspace = "5" })

-- Cursor theme (restored from pre-v4 hyprland.conf).
hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice")
o.exec_on_start("hyprctl setcursor Bibata-Modern-Ice 24")

-- Browsers do not register a Wayland idle inhibitor while playing video, so
-- the Omarchy shell would start the screensaver mid-video. Keep the screen
-- awake whenever a browser window is fullscreen (video fullscreen).
o.window("^(firefox|Firefox|vivaldi-stable|chromium|Chromium)$", { idle_inhibit = "fullscreen" })

-- Monitor <-> workspace layout at login.
-- LG 4K (DP-4) opens on workspace 1; Dell (HDMI-A-2) opens on workspace 4 (WhatsApp).
-- Workspaces 2-3 are unpinned so Super+2/3 open on whichever monitor is focused.
hl.workspace_rule({ workspace = "1", monitor = "DP-4", default = true, persistent = true })
hl.workspace_rule({ workspace = "4", monitor = "HDMI-A-2", default = true, persistent = true })

-- Omarchy 4.5+ gives every monitor its own block of ten workspaces
-- (default/hypr/monitor-workspaces.lua). Keep the classic shared 1-10 across
-- monitors instead: disable its reconciler, which otherwise renumbers and moves
-- workspaces between blocks on every reload and monitor change. The Super+N
-- bindings are redone in hypr/bindings.lua to use plain workspace numbers.
o.workspaces.reconcile = function() end
