# Per-app output selector in the Omarchy audio panel

Date: 2026-12-11

## Intent
Omarchy 4.0 replaced wiremix with the omarchy-shell audio panel. The panel's
per-app rows (Firefox, Spotify, ...) only offer mute and volume. Guilherme wants
each app row to also pick which output device (sink) that app plays on, as
wiremix allowed.

## Goals
- Each playback stream row shows its current sink and lets the user pick another.
- A "Default" entry unpins the stream so it follows the global output again.
- Pins survive switching the global output in the panel ("stay put").
- Customisation survives `omarchy update`.

## Non-goals
- Per-app input (microphone) routing.
- Changing the stock Omarchy package or its scripts.
- Persisting pins across app restarts beyond what WirePlumber already does.

## Anti-goals
- Breaking keyboard navigation (j/k/h/l/Enter) of the panel.
- Destabilising Quickshell's PipeWire service (reading `PwNode.properties`
  on unbound nodes is known to crash it; avoid).

## Constraints
- Omarchy shell plugin model: clone via `omarchy plugin clone omarchy.audio`
  into `~/.config/omarchy/plugins/guilhermearsenio.audio/`. Never edit the
  packaged copy under `~/.local/share/omarchy/shell/plugins/panels/audio/`.
- Quickshell `PwNode` exposes `id` (PipeWire global id), not `object.serial`.
  `pactl move-sink-input` wants the serial, so a helper must resolve it, or
  use `pw-metadata <node-id> target.object <sink-serial>` after resolving the
  sink serial.
- WirePlumber checks `target.object` metadata before `target.node`; a stale
  `target.object = -1` blocks `target.node`. Unpin must delete the key
  (`pw-metadata -d <id> target.object`), not set it to -1.
- Stock `omarchy-audio-output-set-default` moves every app stream to the new
  default sink. The clone must not call it, or pins are flattened.

## Approaches considered
- **A. Clone stops calling the mover script (chosen).** Output switch in the
  clone only sets the default sink (`Pipewire.preferredDefaultAudioSink` +
  `wpctl set-default`). WirePlumber moves only unpinned streams. Minimal code.
- **B. Clone ships its own mover script** that skips pinned streams. Keeps
  parity with stock special-cases (EasyEffects, speaker tuning) but duplicates
  and must track upstream changes.
- C. Re-apply pins after the stock script runs. Racy; rejected.

## Design (decided)
- Clone `omarchy.audio` → `guilhermearsenio.audio`. Bar entry switches to it.
- `StreamRow` gains a `Dropdown` (from `qs.Ui`) under the volume slider.
  Options: "Default" + every sink in `displayAudioSinks`, labelled with the
  panel's existing `nodeLabel()`.
- Current value: resolved from `Pipewire.linkGroups` where `source` is the
  stream node and `target` is a sink. Shown as that sink; if the stream has
  no pin metadata it still shows the sink it is linked to (label the row's
  pinned/unpinned state is a builder choice, e.g. "Default (Spark 2)").
- Selecting a sink runs a helper script in the plugin dir:
  `stream-move <stream-node-id> <sink-node-id|default>`. It resolves serials
  via `pw-dump` and sets/deletes `target.object` metadata with `pw-metadata`.
- `setDefaultSink` in the clone: keep `Pipewire.preferredDefaultAudioSink`,
  run `wpctl set-default <id>` and `pactl set-default-sink <name>`, drop the
  `omarchy-audio-output-set-default` call.
- Keyboard: when a row's dropdown popup is open, the panel key catcher is
  suspended (Dropdown exposes `popupOpen`), as the shell's gallery does.

## Left to the builder
- Exact dropdown placement/width and label for the unpinned state.
- Whether to expose the helper as `omarchy-audio-stream-move` on PATH or keep
  it inside the plugin dir (plugin dir preferred; no PATH pollution).
- Handling a sink that disappears while pinned (WirePlumber falls back to
  default on its own; UI should just show whatever it is linked to).

## Verification
- Pin Spotify to USB Audio Speakers, Firefox stays on Spark 2.
- Switch global output to HDMI: Firefox moves, Spotify stays.
- Choose "Default" on Spotify: it moves to HDMI.
- j/k through rows, Enter opens dropdown, Esc closes, panel nav resumes.
