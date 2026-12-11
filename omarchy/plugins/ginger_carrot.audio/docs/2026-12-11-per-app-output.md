# Per-app Output Selector Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each app row in the Omarchy audio panel gets a dropdown that pins that stream to an output sink (or "Default"), and pins survive switching the global output.

**Architecture:** Clone the built-in `omarchy.audio` shell plugin into the user plugin dir, then edit the clone only. A bash helper in the plugin dir does the PipeWire metadata work (resolve serials, set/delete `target.object`); the QML panel reads the stream's current sink from `Pipewire.linkGroups` and shells out to the helper on selection. The clone's output switch stops calling the stock all-streams mover.

**Tech Stack:** Quickshell QML (`Quickshell.Services.Pipewire`, `qs.Ui.Dropdown`), bash, `pw-dump`, `pw-metadata`, `wpctl`, `pactl`.

**Spec:** `~/Documents/SideQuest/omarchy-audio-plugin/docs/superpowers/specs/2026-12-11-per-app-output-design.md`

## Global Constraints

- Never edit `~/.local/share/omarchy/shell/plugins/panels/audio/` (packaged, root-owned). Only `~/.config/omarchy/plugins/guilhermearsenio.audio/`.
- Never read `PwNode.properties` in the panel (spec anti-goal: crashes Quickshell on unbound nodes). Use `node.id`, `node.name`, `Pipewire.linkGroups`.
- Unpin deletes the `target.object` and `target.node` metadata keys; never sets `-1`.
- Clone's `setDefaultSink` must not call `omarchy-audio-output-set-default`.
- Plugin dir hot-reloads on save; if a change does not apply run `omarchy-shell shell rescanPlugins`.
- Plugin dir is `$PLUGIN` = `~/.config/omarchy/plugins/guilhermearsenio.audio`; git repo lives there.

## Review Focus

1. Stream pinned to a sink that then disappears (BT headset off): row must show whatever sink it is now linked to, no crash, dropdown still lists live sinks. Pinned in Task 4 test "disappeared sink".
2. Stream with no links yet (`[init]` state, Firefox tab paused): `streamSinkId` returns `""`; dropdown shows "Default". Pinned in Task 4.
3. Helper called with a stream id that no longer exists: exit non-zero, no metadata written. Pinned in Task 2.
4. Dropdown popup open while PipeWire removes that stream: panel must not crash; snapshot model (`displayAudioStreams`) already defers removal. Pinned in Task 5 manual check.
5. Keyboard: j/k inside open popup must not move the panel cursor. Pinned in Task 5.

---

### Task 1: Clone the plugin and put it under git

**Files:**
- Create: `$PLUGIN/` via `omarchy plugin clone omarchy.audio`
- Modify (by the clone command): `~/.config/omarchy/shell.json` — bar entry `omarchy.audio` becomes `guilhermearsenio.audio`

**Interfaces:**
- Produces: `$PLUGIN/Panel.qml`, `$PLUGIN/Model.js`, `$PLUGIN/manifest.json` with `id: "guilhermearsenio.audio"`, `omarchy.clonedFrom: "omarchy.audio"`.

- [ ] **Step 1: Clone**

Run: `omarchy plugin clone omarchy.audio`
Expected: prints the new plugin path; `jq .id $PLUGIN/manifest.json` → `"guilhermearsenio.audio"`.

- [ ] **Step 2: Verify bar switched**

Run: `jq '.bar.layout.right[] | select(.id|test("audio"))' ~/.config/omarchy/shell.json`
Expected: `{"id": "guilhermearsenio.audio"}`.

- [ ] **Step 3: Verify panel still opens from the clone**

Run: `omarchy-shell shell rescanPlugins; sleep 1; omarchy-shell omarchy.audio toggle` (IPC target stays `omarchy.audio`, routed via `clonedFrom`).
Expected: audio panel opens, looks identical to before. Close it again with the same command.

- [ ] **Step 4: Init git and commit the pristine clone**

```bash
cd $PLUGIN && git init -q && git add -A && git commit -qm "chore: clone omarchy.audio plugin as guilhermearsenio.audio"
```

---

### Task 2: `stream-move` helper script

**Files:**
- Create: `$PLUGIN/stream-move` (bash, `chmod 755`)

**Interfaces:**
- Produces: `stream-move <stream-node-id> <sink-node-id|default>`; exit 0 on success, 1 on bad args or unknown node. Called by Task 5 via `Quickshell.execDetached`.

Behaviour:
- `default` → `pw-metadata -d <stream> target.object` and `pw-metadata -d <stream> target.node`.
- sink id → resolve sink `object.serial` with `pw-dump <sink-id>` (`.[0].info.props."object.serial"`), then `pw-metadata <stream> target.object <serial>` and delete `target.node`.
- Validate both ids exist with `pw-dump <id>` returning a non-empty array whose `media.class` is `Stream/Output/Audio` (stream) / `Audio/Sink` (sink).

- [ ] **Step 1: Write the test script `$PLUGIN/tests/stream-move.sh`**

```bash
#!/bin/bash
# Needs a live PipeWire with at least one playback stream and two sinks.
set -u
PLUGIN=$(cd "$(dirname "$0")/.." && pwd)
stream=$(pw-dump | jq -r '[.[] | select(.info.props."media.class"=="Stream/Output/Audio")][0].id')
sinks=($(pw-dump | jq -r '.[] | select(.info.props."media.class"=="Audio/Sink") | .id'))
fail=0
"$PLUGIN/stream-move" "$stream" "${sinks[1]}" || fail=1
sleep 0.5
serial=$(pw-dump "${sinks[1]}" | jq -r '.[0].info.props."object.serial"')
pw-metadata -n default "$stream" target.object | grep -q "value:'$serial'" || { echo "FAIL: target.object not set"; fail=1; }
"$PLUGIN/stream-move" "$stream" default || fail=1
pw-metadata -n default "$stream" target.object 2>&1 | grep -q "value:" && { echo "FAIL: target.object still set after default"; fail=1; }
"$PLUGIN/stream-move" 999999 "${sinks[0]}" 2>/dev/null && { echo "FAIL: accepted bogus stream id"; fail=1; }
"$PLUGIN/stream-move" "$stream" 2>/dev/null && { echo "FAIL: accepted missing sink arg"; fail=1; }
[ $fail -eq 0 ] && echo PASS
exit $fail
```

- [ ] **Step 2: Run it to verify it fails**

Run: `bash $PLUGIN/tests/stream-move.sh`
Expected: errors "No such file" for `stream-move`, no `PASS`.

- [ ] **Step 3: Write `$PLUGIN/stream-move`**

Bash with `set -euo pipefail`, usage message on wrong arg count, the two code paths above, `chmod 755`.

- [ ] **Step 4: Run the test, verify PASS**

Run: `bash $PLUGIN/tests/stream-move.sh`
Expected: `PASS`, exit 0. Also `wpctl status` shows the stream back on the default sink after the `default` call.

- [ ] **Step 5: Commit**

```bash
cd $PLUGIN && git add stream-move tests/stream-move.sh && git commit -qm "feat: stream-move helper pins a stream to a sink via target.object"
```

---

### Task 3: Output switch no longer flattens pins

**Files:**
- Modify: `$PLUGIN/Panel.qml` `function setDefaultSink(node)` (around line 463)

**Interfaces:**
- Consumes: nothing new.
- Produces: `setDefaultSink(node)` that only sets the default.

- [ ] **Step 1: Replace the `execDetached` call**

Keep `Pipewire.preferredDefaultAudioSink = node`. Replace the `omarchy-audio-output-set-default` call with two detached commands: `["wpctl", "set-default", String(node.id)]` and `["pactl", "set-default-sink", String(node.name)]`. Leave `setDefaultSource` untouched.

- [ ] **Step 2: Verify manually**

Run: `$PLUGIN/stream-move <spotify-id> <usb-speakers-id>` then in the panel click a different output (e.g. HDMI).
Expected: `wpctl status` → Firefox streams on HDMI, Spotify still on USB Audio Speakers, default sink marked `*` is HDMI. Then `stream-move <spotify-id> default` → Spotify moves to HDMI.

- [ ] **Step 3: Commit**

```bash
cd $PLUGIN && git add Panel.qml && git commit -qm "feat: switching output keeps pinned streams in place"
```

---

### Task 4: Stream sink resolution and dropdown options

**Files:**
- Modify: `$PLUGIN/Model.js` — add pure helpers
- Modify: `$PLUGIN/Panel.qml` root — add properties/functions
- Test: `$PLUGIN/tests/model.test.cjs` — `Model.js` ends with `if (typeof module !== "undefined") module.exports = {...}`, so Node can `require` it directly. New functions must be added to that export object.

**Interfaces:**
- Produces in `Model.js`:
  - `streamSinkId(streamNode, linkGroups) -> string` — id of the sink node linked from `streamNode`, `""` if none. Match on `lg.source && lg.source.id === streamNode.id && lg.target && lg.target.isSink && !lg.target.isStream`.
  - `sinkOptions(sinks, labelFn) -> [{value, label}]` — `[{value: "default", label: "Default"}]` followed by one entry per sink `{value: String(sink.id), label: labelFn(sink)}`.
- Produces in `Panel.qml` root:
  - `readonly property var linkGroups: Pipewire.linkGroups ? Pipewire.linkGroups.values : []`
  - `function streamSinkId(node)` → `Model.streamSinkId(node, linkGroups)`
  - `readonly property var streamSinkOptions` → `Model.sinkOptions(displayAudioSinks, nodeLabel)`
  - `function moveStream(node, value)` → `Quickshell.execDetached([helperPath, String(node.id), value])` where `helperPath = String(Qt.resolvedUrl("stream-move")).replace(/^file:\/\//, "")`.

- [ ] **Step 1: Write failing tests `$PLUGIN/tests/model.test.cjs`**

```js
const { test } = require("node:test")
const assert = require("node:assert/strict")
const Model = require("../Model.js")

const sinkA = { id: 56, isSink: true, isStream: false, name: "hdmi" }
const sinkB = { id: 67, isSink: true, isStream: false, name: "usb" }
const stream = { id: 113, isSink: true, isStream: true, name: "spotify" }

test("streamSinkId returns linked sink id", () => {
  const lgs = [{ source: stream, target: sinkB }]
  assert.equal(Model.streamSinkId(stream, lgs), "67")
})
test("streamSinkId returns empty when unlinked (init state)", () => {
  assert.equal(Model.streamSinkId(stream, []), "")
})
test("streamSinkId ignores links to other streams", () => {
  const lgs = [{ source: stream, target: { id: 9, isSink: true, isStream: true } }]
  assert.equal(Model.streamSinkId(stream, lgs), "")
})
test("sinkOptions puts Default first then one per sink", () => {
  const opts = Model.sinkOptions([sinkA, sinkB], n => n.name.toUpperCase())
  assert.deepEqual(opts, [
    { value: "default", label: "Default" },
    { value: "56", label: "HDMI" },
    { value: "67", label: "USB" },
  ])
})
```

- [ ] **Step 2: Run, verify fails**

Run: `node --test $PLUGIN/tests/model.test.cjs`
Expected: 4 failing, `Model.streamSinkId is not a function`.

- [ ] **Step 3: Implement the two functions in `$PLUGIN/Model.js` and register them in its export block**

- [ ] **Step 4: Run, verify passes**

Run: `node --test $PLUGIN/tests/model.test.cjs`
Expected: 4 pass.

- [ ] **Step 5: Add the Panel.qml root properties/functions listed in Interfaces**

Place next to `candidateSinks`. No UI yet.

- [ ] **Step 6: Verify panel still loads**

Run: `omarchy-shell omarchy.audio toggle`; `journalctl --user -u omarchy-shell -n 20 --no-pager 2>/dev/null || true`
Expected: panel opens, no QML errors mentioning `Panel.qml` in the shell log (check `omarchy-shell` stderr via `journalctl --user _COMM=quickshell -n 30`).

- [ ] **Step 7: Commit**

```bash
cd $PLUGIN && git add Model.js Panel.qml tests/model.test.cjs && git commit -qm "feat: resolve a stream's sink from link groups; build sink options"
```

---

### Task 5: Dropdown in each stream row + keyboard wiring

**Files:**
- Modify: `$PLUGIN/Panel.qml` — `component StreamRow` (around line 1138), `PanelKeyCatcher` (around line 660), `activateCursor()` (around line 290), root properties.

**Interfaces:**
- Consumes: Task 4 `streamSinkId`, `streamSinkOptions`, `moveStream`.
- Produces: root `property int openStreamDropdowns: 0`; `StreamRow` exposes `function openSinkDropdown()`.

- [ ] **Step 1: Add the Dropdown to `StreamRow`**

Inside `streamColumn`, after `PanelSlider`, add:

```qml
Dropdown {
  id: sinkDropdown
  width: parent.width
  showLabel: false
  fontFamily: root.bar.fontFamily
  foreground: root.bar.foreground
  options: root.streamSinkOptions
  value: root.streamSinkId(streamRow.node) || "default"
  hasCursor: streamRow.hasCursor
  onChanged: function(v) { root.moveStream(streamRow.node, v) }
  onPopupOpenChanged: root.openStreamDropdowns += popupOpen ? 1 : -1
}
```

Decision: the value shows the *linked* sink even when unpinned, so an unpinned stream on Spark 2 reads "Spark 2 Audio", not "Default". "Default" is an action (unpin), not a state. Document this in a one-line comment.

- [ ] **Step 2: Block the key catcher while any popup is open**

On `PanelKeyCatcher { id: keyCatcher ... }` add `blocked: root.openStreamDropdowns > 0`. Add `property int openStreamDropdowns: 0` on root; reset it to 0 in `onOpenedChanged` when the panel closes.

- [ ] **Step 3: Enter on a stream row opens its dropdown**

In `activateCursor()`, streams branch: instead of toggling mute, open the row's dropdown. Give the streams `Repeater` an `id: streamRepeater`; call `streamRepeater.itemAt(selectedIndex).openSinkDropdown()`; `StreamRow` gets `function openSinkDropdown() { sinkDropdown.open() }`. Mute stays on `m` and on the icon click.

- [ ] **Step 4: Manual verification**

Open the panel (`omarchy-shell omarchy.audio toggle`) and check:

| Action | Expected |
|---|---|
| Each app row shows a dropdown under its slider with the current sink | yes |
| Pick "USB Audio Speakers" on Spotify | `wpctl status`: Spotify → USB Audio Speakers, Firefox unchanged |
| Click HDMI in Output section | Firefox → HDMI, Spotify stays USB |
| Pick "Default" on Spotify | Spotify → HDMI |
| Pause a Firefox tab so its stream is `[init]`, reopen panel | that row's dropdown shows "Default", no crash |
| Turn Spark 2 off while a stream is pinned to it | row shows the fallback sink; Spark 2 gone from options |
| Keyboard: j to a stream row, Enter | dropdown opens; j/k move inside the list, panel cursor does not move; Esc closes; j moves panel cursor again |
| `m` on a stream row | mutes it (unchanged) |
| Close the stream's app while its dropdown is open | panel stays up, dropdown gone |

Check the Quickshell log after each: `journalctl --user _COMM=quickshell -n 30 --no-pager | grep -i -E "error|warn.*Panel.qml"` → nothing new.

- [ ] **Step 5: Commit**

```bash
cd $PLUGIN && git add Panel.qml && git commit -qm "feat: per-app output dropdown in stream rows"
```

---

### Task 6: Wrap up

- [ ] **Step 1: Copy the spec and plan into the plugin repo** so the plugin is self-describing: `mkdir -p $PLUGIN/docs && cp ~/Documents/SideQuest/omarchy-audio-plugin/docs/superpowers/{specs,plans}/*.md $PLUGIN/docs/` and commit.
- [ ] **Step 2: Note upgrade path** in `$PLUGIN/README.md` (5 lines): clone of `omarchy.audio` as of omarchy 4.0.3; what was changed (3 bullets); how to re-diff against stock after an update: `diff -u ~/.local/share/omarchy/shell/plugins/panels/audio/Panel.qml $PLUGIN/Panel.qml`.
- [ ] **Step 3: Commit.**
