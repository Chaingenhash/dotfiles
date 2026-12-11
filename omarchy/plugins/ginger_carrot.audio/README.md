# ginger_carrot.audio

Clone of the built-in Omarchy `omarchy.audio` shell plugin (omarchy 4.0.3,
cloned 2026-12-11) with per-app output routing added.

What changed vs. stock:

- Each playback stream row has an output dropdown: pick a sink to pin that
  app to it, or "Default" to let it follow the global output again. A pinned
  row shows its sink; an unpinned row shows "Default (<sink it follows>)".
  Pin state is read from `pw-metadata -n default` (target.object).
- WirePlumber remembers a pin per application (`node.stream.restore-target`),
  so a pinned app comes back pinned after it restarts. "Default" clears it.
- `stream-move <stream-node-id> <sink-node-id|default>` does the PipeWire
  metadata work (`target.object` on the stream node); the panel shells out
  to it.
- Switching the global output only sets the default sink; it no longer runs
  `omarchy-audio-output-set-default`, which moved every app stream and
  would have flattened pins.
- Enter on a stream row opens its dropdown; `m` and the speaker icon mute.
- Mouse wheel over a volume slider scrolls the panel instead of changing
  the volume (stock nudges the slider by 5% per notch). Drag, click and
  `h`/`l` still adjust it.

Notes:

- Edits to `Panel.qml` need `omarchy restart shell`; hot reload re-reads
  the plugin but the loaded panel keeps the old component.
- Tests: `node --test tests/model.test.cjs`, `bash tests/stream-move-unit.sh`
  (no PipeWire needed) and, with audio playing, `bash tests/stream-move.sh`
  (re-routes the first stream for a second, restores any prior pin).
- After an Omarchy update, diff against stock to pick up upstream fixes:
  `diff -u ~/.local/share/omarchy/shell/plugins/panels/audio/Panel.qml Panel.qml`
  (same for `Model.js`).
- Design and plan: `docs/`.
