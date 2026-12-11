# SDD ledger — plan: /home/ginger_carrot/Documents/SideQuest/omarchy-audio-plugin/docs/superpowers/plans/2026-12-11-per-app-output.md
Pre-flight: T2 produces stream-move <stream-id> <sink-id|default>; T4 moveStream calls it with (node.id, value) where value is "default" or sink id string — consistent. T4 produces streamSinkId/streamSinkOptions/moveStream; T5 consumes same names — consistent. No conflicts.
Setup: Ruling: no worktree — plugin dir was not a git repo before Task 1; fresh repo on main is the whole history — cost if wrong: none, nothing else lives on this branch.
Task 1: Ruling: clone id is ginger_carrot.audio (omarchy plugin clone uses $USER), plan said guilhermearsenio.audio; $PLUGIN=~/.config/omarchy/plugins/ginger_carrot.audio — cost if wrong: none, only the directory name differs.
Task 1: complete (commits 730ca5b..730ca5b, tests: jq -e '.id=="ginger_carrot.audio"' manifest.json → true)
Task 2: complete (commits 730ca5b..c180db0, tests: bash tests/stream-move.sh → PASS)
Task 3: Ruling: verified by running the exact commands setDefaultSink now issues (wpctl set-default + pactl set-default-sink) while Spotify was pinned, not by clicking the panel — the UI click is covered by Task 5's manual matrix — cost if wrong: none, the click path only calls that function.
Task 3: complete (commits c180db0..ddad5b3, tests: bash tests/stream-move.sh → PASS)
Task 4: complete (commits ddad5b3..39a94a0, tests: node --test tests/model.test.cjs → ℹ duration_ms 25.463166)
Task 5: Ruling: Panel.qml edits do not take effect via hot reload (shell logs "reloading" but the loaded bar-widget Panel keeps the old component; rescanPlugins did not help) — verified by Enter still muting after the edit; `omarchy restart shell` applied it. README documents this — cost if wrong: none, restart is always sufficient.
Task 5: Ruling: manual matrix driven with wtype + grim crops of the panel: rows show dropdown with linked sink; Enter opens popup; k inside popup moves popup highlight only; Enter pins (Spotify -> USB Audio #3 = S/PDIF, confirmed by pw-dump links); j afterwards moves panel cursor; default switch to Lenovo moved Firefox rows live, Spotify stayed. "Default" unpin verified only via stream-move test + Spotify ending on the default sink; not re-driven through the UI because wtype keys leaked into the user's terminal once the panel lost focus. Not exercised: stream with no links, sink disappearing, app closing with popup open — guarded in code (streamSinkId "" -> "default", Math.max on counter) — cost if wrong: stale label or key catcher stuck until panel closes (counter resets on close).
Task 5: minor observed: popup list extends below the panel's bottom border when the row is last on screen; usable, cosmetic.
Task 5: complete (commits 39a94a0..d95b61a, tests: bash -c 'node --test tests/model.test.cjs >/dev/null && bash tests/stream-move.sh' → PASS)
Task 6: complete (commits d95b61a..c6822df, tests: test -f README.md → (no output))
Final review: subagent (opus) — verdict "with fixes": 0 critical, 2 important, 8 minor.
Final: fixed Important 1 (Dropdown.selectCurrent overwrote the value binding) — restored with Qt.binding in onChanged; verified only by shell restart loading Panel.qml without errors, UI re-check handed to user because synthetic key/screenshot driving was blocked after a keystroke leak.
Final: fixed Important 2 (openStreamDropdowns leaked when the Repeater rebuilt rows under an open popup) — counter reset in refreshDisplayAudioModels + release in StreamRow Component.onDestruction; same verification caveat.
Final: Ruling: commit author rewritten from work email to personal identity (memory: SideQuest work uses guia994@gmail.com); repo has no remote — cost if wrong: none.
Final: minor (deferred): stream-move rejects Audio/Duplex nodes that the dropdown lists (pro-audio profile).
Final: minor (deferred): WirePlumber restores target.object per app, so a pin persists across app restarts and the row does not show "pinned"; "Default" clears it.
Final: minor (deferred): helper path from Qt.resolvedUrl is not percent-decoded (breaks only if the path gains spaces/non-ASCII).
Final: minor (deferred): Enter twice on an unpinned row pins it to its current sink.
Final: minor (deferred): check-then-write race in stream-move (harmless).
Final: minor (deferred): popup overflows panel bottom on the last row.
Final: minor (deferred): tests/stream-move.sh changes live routing and does not restore a pre-existing pin; no warning in header.
Minors pass (user asked): all 7 deferred minors addressed — stream-move accepts Audio/Duplex and cleans a pin written for a vanished stream (unit-tested with a stubbed pw-metadata); pinned state read via `pw-metadata -n default` Process, unpinned rows labelled "Default (<linked sink>)" so Enter-twice is a no-op; helper path percent-decoded (Model.pathFromUrl); popup open scrolls the row up so the list fits (ensureSpaceBelow); live test warns and restores prior pin. Verification: node + unit tests green, shell restart and panel open without QML errors; UI look handed to user.
Observed during pass: Firefox 111 had target.object=70 (Lenovo) and Spotify 113 target.object=8993 (Spark 2) set from the panel, not by tests — left as user state.
