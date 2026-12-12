-- Extra autostart processes.
-- o.launch_on_start("my-service")

-- Startup session (ported from the pre-Lua session.conf / hypr-session-save).
-- Workspaces 1-3 live on the LG 4K (DP-4), 4 on the Dell 24" (HDMI-A-2);
-- the monitor binding itself is set via hl.workspace_rule in hyprland.lua.
hl.on("hyprland.start", function()
  local function start(command, workspace)
    hl.exec_cmd(command, { workspace = workspace .. " silent" })
  end

  -- Firefox profiles (new built-in profile manager). Launched the same way the
  -- manager itself does: --profile <dir> --profiles-activate. Directories from
  -- ~/.mozilla/firefox/Profile Groups/8684393e.sqlite (Profiles table).
  -- --name sets a distinct window class so hypr-session-restore can tell them apart.
  local ff = os.getenv("HOME") .. "/.mozilla/firefox/"
  local firefox_profiles = {
    Work     = ff .. "t89hlcfy.default-release-1788977819503",
    Personal = ff .. "12j6rdso.default-release",
    -- test     = ff .. "oYmCA3xZ.Profile 1",
    -- Vallados = ff .. "nFvn74LU.Profile 3",
  }
  local function firefox(profile, name)
    return o.launch(string.format("firefox --profile '%s' --profiles-activate --name %s",
      firefox_profiles[profile], name))
  end

  -- Workspace 1 (LG 4K): herdr terminal, Zed.
  -- omarchy-launch-terminal already wraps the terminal in uwsm-app.
  start("omarchy-launch-terminal-herdr", 1)
  start(o.launch("zeditor"), 1)

  -- Workspace 2 (LG 4K): Firefox "Work" profile.
  start(firefox("Work", "firefox-work"), 2)

  -- Workspace 3 (LG 4K): Firefox "Personal" profile.
  start(firefox("Personal", "firefox-default"), 3)

  -- Workspace 4 (Dell): WhatsApp web app.
  start("omarchy-launch-webapp https://web.whatsapp.com/", 4)

  -- Ghostty in the CMS dir (dropped from the login session; re-enable if wanted).
  -- start(o.launch("ghostty --working-directory=" .. os.getenv("HOME") .. "/Documents/CMS/"), 2)

  -- One-shot placement fix after apps spawn. Single-instance apps (Zed)
  -- hand the second window to the already-running process, so exec rules miss
  -- it; this script moves windows per ~/.config/hypr/session-layout.tsv.
  hl.exec_cmd(os.getenv("HOME") .. "/.local/bin/hypr-session-restore")
end)
