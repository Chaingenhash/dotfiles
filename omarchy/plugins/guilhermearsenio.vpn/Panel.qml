// plugin/Panel.qml
//
// Task 9 laid down a walking skeleton: a shield icon on the bar and an
// empty popup, with no vpnctl calls, no VPN list, and no 2FA token field.
// Its only job was to prove the Quickshell API assumptions below against
// the real, installed Omarchy shell before any logic got built on top of
// them. Task 10 fills the popup in: polls `vpnctl status` (plugin/Model.js
// has the pure parsing/formatting), lists the configured VPNs with their
// state, and dims the bar icon when none are up. Task 11 adds the 2FA
// token field, connect/disconnect, the bar icon's right-click toggle, and
// its tooltip — the finished widget.
//
// The token never reaches argv: it travels on the `vpnctl up` child
// process's stdin, the same `Process { stdinEnabled: true }` pattern
// `panels/network` uses for its own inline passphrase prompt. The bar
// icon's right-click and tooltip likewise follow what `panels/tailscale`'s
// own bar button and `bar/widgets/Microphone.qml` actually do — branching
// on `onPressed`'s `buttonCode` and setting a plain `tooltipText` property
// that `WidgetButton`'s own built-in `MouseArea` already reads and feeds to
// `bar.showTooltip` — rather than the plan's draft of a second, overlapping
// `MouseArea` plus a bespoke `PanelToolTip` layered on top of
// `BarIconButton`: `WidgetButton` already owns exactly one `MouseArea`
// across the whole button, so a second one would only fight the first for
// clicks and duplicate hover/tooltip plumbing that is already there. See
// task-11-report.md.
//
// Shape follows the first-party `panels/tailscale` and `panels/monitor`
// plugins (same kind of widget: a bar icon + a popup, built on the shared
// `Panel` base from qs.Ui), not the simpler `PopupCard`-only widgets like
// `bar/widgets/Tray.qml`. See task-9-report.md for where the plan's draft
// QML disagreed with the installed shell and why this file follows the
// shell instead.
//
// Silent-failure class: several properties on this base below fail by
// doing nothing — no QML error, no log line — so check them by eye, not
// by error log, when extending this file:
//   - `Panel.implicitWidth`/`implicitHeight` unset: the widget gets a 0x0
//     slot in the bar and never renders (this skeleton's own first bug).
//   - `BarIconButton.text`/`iconComponent` unset: no error, just an
//     invisible button — but (correction, reviewed) the bar slot still
//     reserves a small non-zero width for it, a blank gap rather than the
//     true 0x0 a missing `implicitWidth` causes above. Whether an
//     unmapped glyph codepoint then renders blank or as a tofu box is
//     font-fallback dependent and was not verified either way.
//   - `BarIconButton.bar` unset: tooltips, click-target registration, and
//     vertical-bar detection all silently drop.
//   - `Panel.ipcTarget` unset or blank: IPC toggling becomes a silent
//     no-op on the shell side.
//   - `barWidget.schema` entries in manifest.json: never structurally
//     validated by the shell's `validateManifest()`. (Correction,
//     reviewed: that a malformed `type`/`key` then "renders no control" is
//     unconfirmed — no QML in this shell version consumes `schema`
//     entries at all, so only the validation gap itself is established.)
import QtQuick
import Quickshell.Io
import qs.Ui
import qs.Commons
import "Model.js" as Model

Panel {
  id: root
  moduleName: "guilhermearsenio.vpn"
  ipcTarget: "guilhermearsenio.vpn"

  // Panel extends a plain Item with no implicit size of its own; without
  // this, the bar gives the widget a 0x0 slot and `BarIconButton {
  // anchors.fill: parent }` below fills nothing — no error, just an
  // invisible widget. panels/tailscale, panels/monitor and
  // panels/network all set these two lines the same way; found by
  // grepping their Panel.qml for "implicitWidth" after the first install
  // rendered nothing.
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Popup-content colors, same idiom as panels/tailscale's own Panel.qml
  // (`foreground`/`dim` readonly properties computed once here instead of
  // repeating the `root.bar ? root.bar.foreground : Color.foreground`
  // ternary at every Text). `root.barForeground`, used on the bar icon
  // below, is inherited from the `Panel` base in qs.Ui and is a distinct
  // value from `foreground` here — the bar icon and the popup content are
  // allowed to use different theme colors in this shell.
  readonly property color foreground: root.bar ? root.bar.foreground : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.55)
  // Task 11 review, finding 3: the tailscale panel's own Panel.qml computes
  // this the same way instead of reaching for `Color.urgent` directly, so a
  // bar that overrides its urgent color still gets it here. Same reasoning
  // as `foreground`/`dim` above.
  readonly property color urgent: root.bar ? root.bar.urgent : Color.urgent

  // Task 10: the polled list and whether any entry is currently up. Kept
  // as plain QML state here (not inside Model.js) because `anyUp`
  // recomputing whenever `entries` changes is a QML property-binding
  // concern, while Model.js stays pure functions with no QML types, per
  // the task's own interface split.
  property var entries: []
  readonly property bool anyUp: Model.anyUp(entries)

  // Final review, F2: the real, per-code closed-error-set message a
  // `vpnctl up`/`down` failure carries (lib/json.sh's json_fail envelope,
  // {state:"failed", error, message}) used to be read *only* to decide
  // whether to reopen the token field, then discarded — the row's actual
  // rendered text comes from `entries`, which is populated solely by
  // `statusProcess` (`vpnctl status`), and `cmd_status`'s own envelope
  // carries no `error`/`message` keys at all (see bin/vpnctl's cmd_status):
  // a failed connect always read back as plain "disconnected" the moment
  // the very next poll landed, often within the same event-loop turn. The
  // closed error set and `Model.errorText` existed in this codebase with
  // no path that could ever actually display them. `lastFailure` is a map
  // from vpn id to {error, message}, written only by the up/down
  // `Process` handlers below: set on a real failure, cleared the moment
  // that same id's next action (`vpnctl up`/`down`) succeeds — "succeeds"
  // here meaning the command's own stdout is itself a status envelope from
  // `cmd_status`, i.e. literally "the next successful status for that
  // id", not a separate poll. A plain `statusProcess` poll does not
  // *overwrite* this map, so the message survives ordinary polling instead
  // of being wiped by the next tick — with one exception, added after the
  // re-review (see `adoptEntries` below): a poll that reports an id as
  // genuinely up clears that id's record. Without it a failure was
  // cleared only by a later successful up/down for the same id, and the
  // reviewer named the case that leaves behind: `vpn-up`'s interface wait
  // expires while the tunnel comes up a second later anyway, so the
  // connect reports a failure, the tunnel then works, and the row stays
  // red with a stale error for the rest of the session — over a live,
  // connected VPN, which is the one state a user is most likely to act
  // on. "It is up" is newer information than "connecting it failed", and
  // nothing else was ever going to deliver it.
  property var lastFailure: ({})

  // subtitleFor(entry) — Model.subtitle(entry), overridden by this row's
  // own lastFailure when one is on record. A plain object copy on every
  // write (not an in-place mutation) because QML's change notification for
  // a `var` property only fires on reassignment, never on a mutation of
  // the same object reference — every call site below follows this same
  // copy-then-reassign shape.
  function subtitleFor(entry) {
    if (!entry) return ""
    // A live state outranks a recorded failure. `adoptEntries` already
    // clears the record when a poll says "up", so this is the belt to
    // that braces: between the two, no row can show an old error text
    // while reporting itself connected.
    if (entry.state === "up" || entry.state === "connecting") return Model.subtitle(entry)
    var failure = entry.id ? root.lastFailure[entry.id] : undefined
    if (failure) return failure.message || Model.errorText(failure.error)
    return Model.subtitle(entry)
  }

  // urgentFor(entry) — whether this row should read as a problem. Shares
  // subtitleFor's rule rather than restating it: the two used to be
  // written out separately at three call sites, and a row could end up
  // coloured red while its subtitle said "connected".
  function urgentFor(entry) {
    if (!entry) return false
    if (entry.state === "up" || entry.state === "connecting") return false
    if (entry.state === "failed") return true
    return !!(entry.id && root.lastFailure[entry.id])
  }

  // adoptEntries(list) — the one place `entries` is assigned from a poll.
  // Clears the recorded failure of every id the poll reports as up, for
  // the reason set out on `lastFailure` above.
  function adoptEntries(list) {
    root.entries = list
    for (var i = 0; i < list.length; i++) {
      var e = list[i]
      if (e && e.id && e.state === "up") root.clearFailure(e.id)
    }
  }

  function recordFailure(id, error, message) {
    if (!id) return
    var next = Object.assign({}, root.lastFailure)
    next[id] = {error: error || "", message: message || ""}
    root.lastFailure = next
  }

  function clearFailure(id) {
    if (!id || root.lastFailure[id] === undefined) return
    var next = Object.assign({}, root.lastFailure)
    delete next[id]
    root.lastFailure = next
  }

  // Task 11: per-row and per-widget interaction state.
  //   tokenForId — id of the row currently expanded for token entry ("" if
  //     none). Set from exactly one place: the `awaiting-token` progress
  //     line on `upProcess`'s stderr, i.e. the moment the gateway has
  //     actually challenged and an SMS is on its way. A failure does not
  //     set it — see `submitToken` for why a field armed outside a live
  //     challenge can only waste the user's code.
  //   tokenText — the field's live text, mirrored into a plain property
  //     (rather than read via an id reference) so `connectVpn` can be
  //     called the same way from both Enter and the Connect button.
  //   busyId — id of the row with an up/down `Process` in flight. Rows
  //     read this to show "working…" instead of their real state/subtitle.
  //   lastUsedId — id of the VPN last *connected* via `connectVpn`
  //     (including the right-click toggle, which calls `activate` ->
  //     `connectVpn` too). Backs the bar icon's right-click toggle so it
  //     has something to act on without the popup being open.
  property string tokenForId: ""
  property string tokenText: ""
  property string busyId: ""
  property string lastUsedId: ""
  // Task 11 review round 1, finding 2: one shared `upProcess`/`downProcess`
  // pair means at most one up/down action may ever be in flight at a time —
  // otherwise a second click can fire `vpnctl down` for an id that is still
  // mid-`vpnctl up` (up to 180s), or overwrite `upProcess.vpnId`/`token`
  // while the first request is still running, misattributing its eventual
  // result to the wrong row. `connectVpn`/`disconnectVpn`/`activate`/
  // `toggleLastUsed` all check this before doing anything; the row
  // `MouseArea` and the token row also bind `enabled` to it, matching
  // `panels/network/Panel.qml:1679`'s own `enabled: !root.busy`.
  readonly property bool busy: busyId !== ""

  // Task 11 review round 1, finding 1: clears the token field and closes it
  // on every way the popup can close (bar-icon click, outside click via
  // `PopupCard.close()` -> `owner.close()`, IPC `hide`) — not just Escape
  // or a successful connect. Overriding `close()` is the same fix
  // `panels/network/Panel.qml:20-29` uses for its own passphrase prompt
  // (`close() { root.controller.hide(); cancelPasswordPrompt() }`), which
  // this file's own header cites as the reference for this exact flow but
  // had not actually copied this part of. The base `Panel.toggle()` and
  // `IpcHandler.hide()`/`toggle()` both call this same unqualified
  // `close()`, so every route reaches the override identically — proved
  // directly in `tests/qml/panel-functions.qml` (round 2: calling
  // `toggle()` while open, not `close()` by name, is what actually
  // exercises that dispatch). `Panel.closeForPopoutSwitch()` also funnels
  // through `close()` the same way (confirmed by reading its source: it's
  // `popoutSwitchClosing = true; close(); Qt.callLater(...)`), but this
  // widget never calls it (there's no popout-switching UI here) and it is
  // not covered by the harness — noted so a future reader trusts this
  // list and not an assumption.
  function close() {
    root.controller.hide()
    cancelTokenEntry()
  }

  // The typed text always goes; the field itself survives while the
  // gateway's challenge is still live. Closing the popup mid-challenge —
  // clicking away to read the SMS is the everyday way — used to wipe
  // tokenForId too, and nothing could ever set it again: the challenge
  // arrives once per connect, the row stayed busy (so clicks were
  // disabled) and read "working…", and the helper sat parked on its token
  // read until the action watchdog fired minutes later. Observed in
  // production, stuck on exactly that.
  function cancelTokenEntry() {
    root.tokenText = ""
    if (!challengeLive()) root.tokenForId = ""
  }

  // Unconditional: for the paths where the connect that owned the
  // challenge is over (its result landed, the watchdog killed it, it never
  // started), so the field must go regardless.
  function endTokenEntry() {
    root.tokenForId = ""
    root.tokenText = ""
  }

  function challengeLive() {
    return root.tokenForId !== ""
        && upProcess.running
        && upProcess.vpnId === root.tokenForId
        && root.busyId === root.tokenForId
  }

  // Task 11 review round 1, finding 3: shares the same clear-both step as
  // `cancelTokenEntry()`'s own fields so a freshly opened field never
  // starts pre-filled with a stale token from an earlier session — the gap
  // `toggleLastUsed()` had (it set `tokenForId` but not `tokenText`) while
  // `activate()` did not.
  function openTokenEntry(id) {
    root.tokenForId = id
    root.tokenText = ""
  }

  // Defensive backstop, same idiom as `panels/network/Panel.qml`'s own
  // `onPasswordSsidChanged`: guarantees `tokenForId === ""` implies
  // `tokenText === ""` even if some future change clears `tokenForId`
  // directly instead of through `cancelTokenEntry()`.
  onTokenForIdChanged: {
    if (tokenForId === "") { root.tokenText = ""; return }
    // The challenge opens its field in a popup that has usually been open
    // for seconds — long past KeyboardPanel's 75ms Exclusive prime, so the
    // surface is on OnDemand focus and the compositor may have handed the
    // keyboard to whatever the mouse drifted over while the user read the
    // SMS (seen live: the first digits of the code went elsewhere). Prime
    // again, exactly as KeyboardPanel does on open, so the field has the
    // keyboard the moment it appears. focusTarget only covers a reopen.
    if (popup.open) {
      popup.focusPrimed = false
      popup.beginFocusPrime()
    }
  }
  // For tests/qml: the popup window, so the harness can see its focus state.
  readonly property alias popupWindow: popup

  // The tooltip names the first connected VPN and its address, or says
  // nothing is connected. Only one VPN is ever expected to be `up` at a
  // time in this project, so "first" is just "the" in practice.
  readonly property string tooltipText: {
    for (var i = 0; i < entries.length; i++)
      if (entries[i] && entries[i].state === "up")
        return entries[i].name + (entries[i].address ? " — " + entries[i].address : "")
    return "No VPN connected"
  }

  // Task 11 review round 2, item 3: `id` must be a real, non-empty id —
  // without this, `entryFor(undefined)` would match an id-less row (the
  // `vpnctl status` failure envelope from finding 4) by coincidence, since
  // `entries[i].id === undefined` is true for it. `activate()`'s own
  // `!entry.id` guard already caught that downstream, but only by luck of
  // check ordering, not because this function refused to hand back a
  // match that was never a real id to begin with.
  function entryFor(id) {
    if (!id) return null
    for (var i = 0; i < entries.length; i++) if (entries[i] && entries[i].id === id) return entries[i]
    return null
  }

  // Task 11 review round 3, item 1 (Important), revised in round 4 after
  // the reviewer's own probe went one reassignment deeper than mine and
  // broke the fix: a generation number, bumped on every launch *and*
  // every watchdog fire.
  //
  // Round 3's fix queued the generation each launch was given
  // (`pendingUpGenerations.push`) and shifted the oldest one off on each
  // completion, on the assumption that queue length tracks the number of
  // real completions still to come. It does not. Probed one level deeper
  // than round 3 did (launch A, queue B behind it while A is still alive,
  // then queue C *before B ever starts*): Quickshell doesn't just defer
  // B, it silently *drops* it — reassigning `command`/`running = true`
  // again while something is still only queued (not yet actually running)
  // overwrites that queued intent with no trace and no event of its own.
  // B's `onStarted` never fires, and the queue entry round 3's fix pushed
  // for B's launch has therefore no completion to ever be shifted off by.
  // Every completion after that point reads one slot *behind* where it
  // should: C's own genuine result shifts B's queue entry, compares
  // unequal to the current generation, and gets wrongly discarded as
  // stale — `busyId` never clears, and the only way out left is another
  // full `actionWatchdogIntervalMs` cycle. (The reviewer also proved the
  // failure is one-directional: generations are strictly monotonic, so a
  // *stale* result can never be mistaken for current — only a *current*
  // one can be wrongly treated as stale, as here. Worth keeping on
  // record: this bug can desync the UI, it cannot misattribute data.)
  //
  // The fix drops queue-counting entirely and anchors to the one signal
  // Quickshell actually guarantees fires exactly once per real child that
  // *actually starts* (confirmed with the same probe, carried one level
  // deeper: `onStarted` never fires for a silently-dropped command like
  // B's — only for A and C): `upProcess`/`downProcess` each get their own
  // `activeGeneration`, set from `root.actionGeneration`'s *current*
  // value inside `onStarted`, not whatever `connectVpn`/`disconnectVpn`
  // intended when they were first called. Because Quickshell always
  // starts whichever command was *most recently* requested (reassigning
  // always overwrites, never queues more than one deep — confirmed by the
  // same probe), and `onStarted` for one real child always fires strictly
  // after the previous real child's own completion is fully processed
  // (also confirmed: `onStreamFinished` -> `onExited` ->
  // `runningChanged(false)` -> `runningChanged(true)` -> `onStarted`, in
  // that order, nothing else able to run in between), whatever
  // `root.actionGeneration` holds at the moment `onStarted` fires is
  // necessarily the generation of the launch that is *actually* about to
  // run — never an intermediate one that got silently dropped, and never
  // a future one that hasn't been requested yet. No counting required:
  // `activeGeneration` just always tells the truth about which generation
  // is genuinely in flight right now, and `onStreamFinished` only has to
  // compare it to the current `root.actionGeneration` once.
  property int actionGeneration: 0

  // vpnctl up/down child processes. The token travels on upProcess's stdin
  // only — never in `command` (argv), never in an environment variable —
  // matching panels/network's own `enterpriseConnect` Process for its
  // 802.1X secret.
  Process {
    id: upProcess
    stdinEnabled: true
    // Everything this process says that was not a progress line. vpnctl's
    // final object is the last thing it prints, so this ends up holding
    // exactly what the old StdioCollector's `text` did — see the
    // SplitParser below for why the output has to be read line by line
    // now instead of collected whole.
    property string lastOutput: ""
    // The id this invocation is connecting. Needed because a genuine
    // failure from `vpnctl up` (lib/json.sh's json_fail envelope,
    // {state:"failed", error, message}) carries no id of its own —
    // json_fail is shared with config-level errors that never had one
    // vpn to name, so it has nothing to give here. Model.parseEntries
    // (Task 11 review, finding 1) now accepts that id-less envelope
    // instead of silently discarding a real failure to `[]`, but *which*
    // row it belongs to still has to come from here, the one place that
    // knows which id this very process was launched for. Safe to read
    // here: by the time the generation check below passes, `onStarted`
    // (which always fires before `onStreamFinished` for the same real
    // child — see `actionGeneration`'s own comment) already confirmed
    // this is *this* invocation's own completion, not a later one's.
    property string vpnId: ""
    // Task 11 review round 4: captured once, in `onStarted`, from
    // whatever `root.actionGeneration` holds at the moment this real
    // child actually begins — see `actionGeneration`'s own comment for
    // why that moment, not launch-request time, is the only one that's
    // always correct.
    property int activeGeneration: -1
    onStarted: {
      activeGeneration = root.actionGeneration
    }
    // Final review, F3: a command Quickshell's own `Process` could not
    // start at all (the executable not found on PATH — unconfigured,
    // moved, or a checkout the install-time wrapper's baked-in absolute
    // path no longer resolves — see install.sh's own "bin/vpnctl on PATH"
    // comment) flips `running` straight back to `false` with no `onStarted`
    // ever firing (confirmed directly against Quickshell 0.3.1: a QProcess
    // that fails to start never emits "started", only "runningChanged").
    // Every recovery path above (`onStreamFinished`, `actionWatchdog`)
    // keys off a real process's own completion or the watchdog's bound —
    // neither ever runs here, so without this the row stayed stuck on
    // "working…" for the full 240s `actionWatchdogIntervalMs`, the one
    // case that watchdog's own comment calls out as "comfortably above"
    // every real `vpnctl` bound, not a bound on launch failure itself.
    //
    // `activeGeneration === -1` (its untouched initial value, never
    // written anywhere except `onStarted` above) is deliberately the
    // *only* signal used here, not a separate per-launch flag reset at
    // request time. A flag reset in `connectVpn` looked simpler and was
    // tried first, but it reintroduced exactly the bug class
    // `actionGeneration`'s own long comment above warns about: with
    // "late"/"late2" in `tests/qml/panel-functions.qml` (a real child that
    // ignores SIGTERM and stays genuinely alive after the watchdog
    // requests its death), a *second* `connectVpn` can run — and reset
    // such a flag — while that first, stale child is still alive on this
    // same shared `upProcess`; when it finally exits for real, the reset
    // flag made its own, stale `runningChanged(false)` misread as "the new
    // request never started" and cleared `busyId` while the new request
    // was still genuinely in flight (caught by the stale-generation race
    // tests going red). `activeGeneration` is written *only* by a real
    // `onStarted`, never reset by a request, so it carries no such
    // ambiguity — the cost is that this guard only ever fires once per
    // `upProcess`'s whole lifetime (the very first launch this QML
    // instance ever makes): once any process has started for real even
    // once, `activeGeneration` leaves `-1` forever and this branch goes
    // permanently dormant. That still covers the scenario this finding is
    // actually about — `vpnctl` unresolvable on `PATH` from the start, or
    // a checkout missing before the widget ever connects anything — since
    // in that case `onStarted` never fires on *any* attempt, so
    // `activeGeneration` never leaves `-1` either; it does not cover a
    // checkout that goes missing *after* at least one successful connect,
    // which still recovers via the existing 240s `actionWatchdog` instead.
    onRunningChanged: {
      if (upProcess.running) return
      if (upProcess.activeGeneration !== -1) return
      if (root.busyId !== upProcess.vpnId) return
      actionWatchdog.stop()
      root.actionGeneration++
      root.busyId = ""
      // No token field here, and none on any other failure path — see
      // `submitToken` for why a code typed outside a live challenge is
      // worthless under SMS 2FA. The row becomes clickable again, which
      // is the retry affordance; the next connect opens its own field
      // when the gateway actually asks.
    }
    // The gateway's challenge arrives on stderr, line by line, while
    // `vpnctl up` is still running: stdout carries exactly one JSON
    // object (the final result) and nothing else, which is bin/vpnctl's
    // own documented contract and what the collector below depends on.
    stderr: SplitParser {
      splitMarker: "\n"
      onRead: function(line) {
        if (String(line).indexOf('"awaiting-token"') === -1) return
        // The gateway has challenged, so the SMS is on its way and a code
        // now exists to be typed. This is the only moment at which asking
        // for one makes sense.
        if (upProcess.activeGeneration !== root.actionGeneration) return
        root.openTokenEntry(upProcess.vpnId)
      }
    }

    stdout: StdioCollector {
      onStreamFinished: {
        upProcess.lastOutput = this.text
        upProcess.handleResult()
      }
    }

    // The completion path, unchanged from when it lived inline in the
    // collector above — lifted into a named function only so the
    // collector stays one readable line.
    function handleResult() {
        // Task 11 review round 3/4, item 1: if the generation captured
        // when *this* real child actually started no longer matches the
        // current one, a watchdog fire or a new launch has happened
        // since — this is a late result for an attempt the UI has
        // already moved on from, and must not touch `busyId` or the
        // watchdog, both of which may now belong to a different, still-
        // genuinely-running attempt.
        if (upProcess.activeGeneration !== root.actionGeneration) return
        // Task 11 review round 2, item 1: stop the watchdog before doing
        // anything else — a real, current result arrived, so the bound
        // that exists only to recover from one that never arrives no
        // longer applies to *this* request.
        actionWatchdog.stop()
        var id = upProcess.vpnId
        root.busyId = ""
        // The connect that owned any challenge is over, so its field goes
        // with it — cancelTokenEntry() deliberately keeps a live one.
        if (root.tokenForId === id) root.endTokenEntry()
        var result = Model.parseEntries(upProcess.lastOutput)
        if (result.length > 0 && result[0].state === "failed") {
          // Final review, F2: record the real failure (error + message)
          // so the row's subtitle can show it — see `root.lastFailure`'s
          // own comment for why it must not simply be discarded. This
          // record is now the *only* thing a failure produces: the token
          // field it used to reopen alongside it is gone, since under SMS
          // 2FA that field could only ever invite the user to spend a code
          // on a challenge that had already ended.
          var failedId = result[0].id || id
          root.recordFailure(failedId, result[0].error, result[0].message)
        } else if (result.length > 0) {
          // A genuine success: `cmd_up`'s own stdout on this path is
          // `cmd_status`'s envelope, i.e. "the next successful status for
          // this id" — root.lastFailure's own documented clearing point.
          root.clearFailure(result[0].id || id)
          if (result[0].state === "up") autoCloseTimer.restart()
        }
        statusProcess.running = true
        // Final review, F4: this site used to set `statusProcess.running`
        // without arming `pollWatchdog` — the other two sites that do
        // (`actionWatchdog`'s own recovery, `refreshTimer`'s normal tick)
        // already treat this as load-bearing. `refreshTimer` itself skips
        // every tick while `statusProcess.running` is true, so an
        // unguarded status call that then hangs (bin/vpnctl's own
        // `systemctl`/`ip` calls carried no `timeout` until this same
        // review round) would have stopped polling permanently, with
        // `pollWatchdog` never having been told to recover it.
        pollWatchdog.restart()
    }
  }

  Process {
    id: downProcess
    // Final review, F2: `cmd_down`'s own failure path (lib/json.sh's
    // json_fail envelope) is exactly as id-less as `cmd_up`'s — this
    // property is `upProcess.vpnId`'s own twin, set by `disconnectVpn`,
    // needed for the same reason: Model.parseEntries' id-less failure
    // object has no id of its own to key `root.lastFailure` by.
    property string vpnId: ""
    // Task 11 review round 4: same mechanism as `upProcess.activeGeneration`
    // — no stdin to write here (`cmd_down` never reads one), but still
    // needs its own `onStarted` purely to capture which generation is
    // genuinely running.
    property int activeGeneration: -1
    onStarted: activeGeneration = root.actionGeneration
    // Final review, F3: same recovery, and the same reasoning for anchoring
    // to `activeGeneration === -1` rather than a request-reset flag, as
    // `upProcess.onRunningChanged` above — `vpn-down`'s own absolute-path
    // wrapper is exactly as reachable through a moved/missing checkout as
    // `vpn-up`'s.
    onRunningChanged: {
      if (downProcess.running) return
      if (downProcess.activeGeneration !== -1) return
      if (root.busyId !== downProcess.vpnId) return
      actionWatchdog.stop()
      root.actionGeneration++
      root.busyId = ""
    }
    stdout: StdioCollector {
      onStreamFinished: {
        if (downProcess.activeGeneration !== root.actionGeneration) return
        actionWatchdog.stop()
        var id = downProcess.vpnId
        root.busyId = ""
        var result = Model.parseEntries(this.text)
        if (result.length > 0 && result[0].state === "failed") {
          var failedId = result[0].id || id
          root.recordFailure(failedId, result[0].error, result[0].message)
        } else if (result.length > 0) {
          root.clearFailure(result[0].id || id)
        }
        statusProcess.running = true
        // Final review, F4: see the matching comment on upProcess's own
        // onStreamFinished above — this is the second of the two
        // previously-unguarded sites.
        pollWatchdog.restart()
      }
    }
  }

  // Task 11 review round 2, item 1 (Important): neither `upProcess` nor
  // `downProcess` had a bound, unlike `statusProcess`'s own
  // `pollWatchdog` — a `vpnctl`/helper that never exits left `busyId` set
  // forever, which (after round 1's own fix) disables every row, the
  // token field and the right-click toggle with no way out short of
  // restarting the shell. One shared watchdog covers both: they can never
  // run at once (the `busy` guard below), and `bin/vpnctl`'s own worst
  // case is `up`'s — `secret-tool`'s 10s bound plus the helper call's own
  // `timeout` wrapper, which is `helper_timeout` in bin/vpnctl: 420s,
  // since the two-phase connect put a human reading an SMS (vpn-up's
  // 180s `TOKEN_WAIT_SECS`) *inside* that call. (`down`'s own worst case
  // is far lower: one 30s-bounded helper call.)
  //
  // This number tracked the pre-two-phase budget of 220s for a while
  // after that stopped being true, which made the watchdog a hazard
  // rather than a backstop: at 240s it could fire on, and kill, a
  // connect that was still legitimately waiting for a code the user was
  // in the middle of typing. tests/harness.bats now asserts this stays
  // above bin/vpnctl's own ceiling, since nothing else owns the pair.
  // 450s sits 30s above that 420s figure — not a literal hard cap on the
  // whole command (`cmd_up`'s success path runs an un-timed `cmd_status`
  // after the helper's own `timeout` returns, negligible in practice but
  // worth being precise about), just comfortably above it, so the panel never
  // gives up on a `vpnctl` invocation that hasn't given up on itself yet.
  // What this actually guards against (Task 11 review round 3, item 2:
  // `sudo -n` never prompts, by definition, so "stuck on a prompt" was
  // simply wrong) is the helper itself — or something it calls —
  // wedging in an uninterruptible (D-state) syscall, or a `timeout`
  // whose own signal never reaches a misbehaving grandchild process; both
  // leave `vpnctl`'s own direct child alive and its stdout open well past
  // every bound `bin/vpnctl` places on itself. On fire: stop whichever of
  // the two processes is still running (`running = false`, Quickshell's
  // own way to kill a `Process`), clear `busyId` so the widget is
  // interactive again — which is the whole "ready to retry" affordance,
  // rather than leaving the row silently stuck on "working…" forever. No
  // token field is opened here, for the same reason no failure path opens
  // one any more (see `submitToken`); a stuck connect's own `lastFailure`
  // record, when it eventually produces one, is what the row renders.
  //
  // Task 11 review round 3, item 1: also bumps `actionGeneration` —
  // `running = false` is a request, not a guarantee (see the comment on
  // `actionGeneration` above for the probe that confirmed this): if the
  // stuck child ignores it, its eventual, genuinely-late result must not
  // be mistaken for belonging to whatever the user starts next.
  //
  // Exposed as a property, not a literal on the Timer, so
  // `tests/qml/panel-functions.qml` can shorten it and actually prove a
  // stuck `vpnctl` recovers (per the review's own ask) without a real test
  // run waiting four minutes — the same reasoning as `bin/vpnctl`'s own
  // `OMARCHY_VPN_TOKEN_READ_TIMEOUT_SECS` test override.
  property int actionWatchdogIntervalMs: 450000

  // After a successful connect the popup has done its job: it closes on
  // its own, after a short pause so the row can be seen going up. Not
  // instantly, and not at all if something new started in the meantime
  // (another connect/disconnect, or a token field open for a challenge).
  property int autoCloseDelayMs: 1500

  Timer {
    id: autoCloseTimer
    interval: root.autoCloseDelayMs
    repeat: false
    onTriggered: if (root.opened && !root.busy && root.tokenForId === "") root.close()
  }

  Timer {
    id: actionWatchdog
    interval: root.actionWatchdogIntervalMs
    repeat: false
    onTriggered: {
      if (!root.busy) return
      root.actionGeneration++
      root.endTokenEntry()
      if (upProcess.running) upProcess.running = false
      if (downProcess.running) downProcess.running = false
      root.busyId = ""
      // Deliberately no token field, same as every other failure path —
      // see `submitToken`. Clearing `busyId` above is the whole recovery:
      // the row is interactive again and a click starts a fresh connect,
      // which is the only thing that can produce a code worth typing.
      if (!statusProcess.running) {
        statusProcess.running = true
        pollWatchdog.restart()
      }
    }
  }

  // Task 11 review round 1, finding 2: the `root.busy` check here is the
  // final safety net — every caller (`activate`, `toggleLastUsed`, the
  // token field's Enter/Connect) already checks it too, but a launcher
  // that double-checks is cheap and this is the one place that actually
  // touches the shared `upProcess`.
  // No `token` parameter: it was dead weight from the one-phase design
  // and the one call site that still passed something real — submitToken's
  // no-process branch — was silently throwing that code away. Removing it
  // is what makes that impossible to repeat.
  function connectVpn(entry) {
    if (root.busy) return
    if (!entry || !entry.id) return
    // Task 11 review round 3/4, item 1: this launch's own generation,
    // claimed before touching anything else. `upProcess.activeGeneration`
    // itself is set later, in `onStarted` — not here — since this moment
    // is only a *request*; see `actionGeneration`'s own comment for why
    // only the real start, not the request, is ever safe to anchor to.
    root.actionGeneration++
    root.busyId = entry.id
    root.lastUsedId = entry.id
    cancelTokenEntry()
    upProcess.vpnId = entry.id
    upProcess.lastOutput = ""
    upProcess.command = ["vpnctl", "up", entry.id]
    upProcess.running = true
    actionWatchdog.restart()
  }

  function disconnectVpn(entry) {
    if (root.busy) return
    if (!entry || !entry.id) return
    root.actionGeneration++
    root.busyId = entry.id
    downProcess.vpnId = entry.id
    downProcess.command = ["vpnctl", "down", entry.id]
    downProcess.running = true
    actionWatchdog.restart()
  }

  // Task 11 review round 1, finding 7: an empty token is only rejected
  // when the VPN actually needs one — for a token-less VPN an empty
  // submission is exactly the connect a plain click already makes, not a
  // mistake to block. Rejecting client-side avoids round-tripping an
  // empty line to `secret-tool`/`sudo`/the helper only to have it come
  // back as a `bad-token`/timeout failure it never needed to attempt.
  function submitToken(entry) {
    if (!entry) return
    if (entry.needsToken && root.tokenText.trim() === "") return
    // The usual case: the connection is already in flight and parked on
    // the gateway's challenge, so the token goes down the stdin of the
    // process that is waiting for it. Starting a second `vpnctl up` here
    // — which is what this function used to do, because the token was a
    // launch argument — would leave the first one waiting for a token
    // that never comes and fail them both.
    if (upProcess.running && upProcess.vpnId === entry.id) {
      upProcess.write(root.tokenText + "\n")
      root.tokenForId = ""
      root.tokenText = ""
      return
    }
    // Nothing is waiting for this code. Under SMS 2FA that makes it
    // worthless: the gateway only sends a code once a connect has got as
    // far as the password, so a code typed with no connect in flight
    // belongs to a challenge that is already over.
    //
    // This branch used to call `connectVpn(entry, root.tokenText)` — and
    // `connectVpn`'s `token` argument has been dead since the two-phase
    // connect landed, so what actually happened was: the code was
    // dropped, the field was cleared, a fresh connect started, a fresh
    // SMS went out, and the row said "working…" with no hint that the
    // thing the user had just typed was gone. That is what "stuck
    // connecting after entering the correct token" was.
    //
    // A VPN that needs a token therefore gets no silent reconnect: the
    // field closes, the recorded failure stays on the row, and a click
    // starts the next attempt deliberately. One that needs no token has
    // no code to lose, so submitting is simply the connect it always was.
    cancelTokenEntry()
    if (!entry.needsToken) connectVpn(entry)
  }

  // A row click means: disconnect if up, cancel if connecting, otherwise
  // ask for the token when the VPN needs one and connect straight away
  // when not.
  //
  // Task 11 review round 1: guards at the top for finding 2 (no action
  // while another is already in flight — the row's own `MouseArea.enabled`
  // already blocks the click that would reach here, but `toggleLastUsed()`
  // reaches this function too and isn't behind that same `enabled`
  // binding) and finding 4 (an id-less entry — the `vpnctl status` poll's
  // own failure envelope, e.g. a transiently invalid `vpns.json`, renders
  // as exactly one such row — must never reach `connectVpn`/`disconnectVpn`
  // at all: there is nothing to disconnect, and connecting would run
  // `vpnctl up undefined` and poison `lastUsedId` with a non-id).
  function activate(entry) {
    if (root.busy) return
    if (!entry || !entry.id) return
    if (entry.state === "up" || entry.state === "connecting") return disconnectVpn(entry)
    // Two-phase connect: even a VPN that needs a token starts here with no
    // token at all. A FortiGate that sends its code by SMS only sends it
    // once it has the password, so at this moment there is nothing the
    // user could type — the field opens later, when vpnctl reports that
    // the gateway has actually challenged. (The first version of this
    // widget asked first and connected after, which could never have
    // worked for SMS 2FA and did not.)
    connectVpn(entry)
  }

  // Right-click on the bar icon: toggle the last VPN used, or the first
  // configured one if nothing has been used yet this session. A VPN that
  // needs a token cannot be raised from a right-click alone — there is
  // nowhere to type it — so this opens the popup on that row instead of
  // failing silently.
  //
  // Task 11 review round 1, finding 2: guarded the same way `activate()`
  // is — this function reaches `connectVpn`/`disconnectVpn` without ever
  // going through the row `MouseArea`'s `enabled: !root.busy`, since it's
  // wired to the bar icon's right-click instead.
  function toggleLastUsed() {
    if (root.busy) return
    // Task 11 review round 2, item 3: `entries[0]` itself can be `null`
    // (a `{"vpns":[null]}` payload — not reachable from today's `vpnctl`,
    // same caveat as the Repeater's own null guard, but this reads
    // `entries[0].id` before `entryFor`'s own `entries[i] &&` guard ever
    // gets a chance to protect it) — guarded here rather than trusted.
    var id = lastUsedId !== "" ? lastUsedId : (entries.length > 0 && entries[0] ? entries[0].id : "")
    var entry = entryFor(id)
    if (!entry || !entry.id) return
    // A token-needing VPN opens the popup as well as acting, so the user
    // can see the field when the gateway asks for a code. It no longer
    // opens that field *here*: under the two-phase connect there is
    // nothing to type until a connect has reached the challenge, and an
    // empty field waiting on nothing is exactly what `submitToken` had to
    // grow a guard against.
    if (entry.state !== "up" && entry.needsToken) root.open()
    root.activate(entry)
  }

  // Polls `vpnctl status`. The `!statusProcess.running` guard in
  // refreshTimer below is what stops a slow or hung vpnctl from stacking
  // up overlapping polls — the next tick simply skips firing a new one
  // while the last is still in flight, the same guard panels/tailscale's
  // own Service.qml uses before every one of its Process launches.
  Process {
    id: statusProcess
    command: ["vpnctl", "status"]
    stdout: StdioCollector {
      onStreamFinished: root.adoptEntries(Model.parseEntries(this.text))
    }
  }

  // Final review, F4: test-only observability — see `pollWatchdogRunning`
  // below. `tests/qml/panel-functions.qml` needs to tell whether a status
  // call the fix is supposed to have bounded is still genuinely in flight.
  readonly property alias statusProcessRunning: statusProcess.running

  // Same reasoning as panels/tailscale's `pollWatchdog`: cmd_status itself
  // never shells out to anything slow (no secret-tool, no sudo — see
  // bin/vpnctl), so this should never fire, but a systemctl call wedged on
  // a degraded system must not be allowed to silently stop every future
  // poll forever just because `statusProcess.running` would otherwise
  // never go back to false on its own.
  //
  // Final review, F4: interval exposed as a property, the same idiom as
  // `actionWatchdogIntervalMs` below, so a test can shorten it and prove a
  // genuinely hung `vpnctl status` actually gets bounded — rather than
  // merely checking `pollWatchdogRunning` in isolation, which is live for
  // most of this file's own test run regardless of any single site
  // (`refreshTimer`'s own tick restarts it constantly too), and so proves
  // nothing about any one specific call site on its own.
  property int pollWatchdogIntervalMs: 15000

  Timer {
    id: pollWatchdog
    interval: root.pollWatchdogIntervalMs
    repeat: false
    onTriggered: if (statusProcess.running) statusProcess.running = false
  }

  // Final review, F4: test-only observability, the same idiom as
  // `actionWatchdogIntervalMs` below — `pollWatchdog` itself has no
  // externally meaningful state beyond "is it currently armed", and
  // `tests/qml/panel-functions.qml` needs to read exactly that to prove
  // the two previously-unguarded `statusProcess.running = true` sites
  // (upProcess/downProcess's own onStreamFinished) now arm it, without
  // waiting out a real poll cycle or the watchdog's own interval.
  readonly property alias pollWatchdogRunning: pollWatchdog.running

  // Two poll intervals (brief, Task 10): refreshIntervalSec while the
  // popup is open, idleRefreshIntervalSec while it's closed, both read
  // through the manifest schema via the Panel base's own setting().
  Timer {
    id: refreshTimer
    interval: 1000 * (root.opened
      ? root.setting("refreshIntervalSec", 5)
      : root.setting("idleRefreshIntervalSec", 30))
    running: true
    repeat: true
    triggeredOnStart: true
    // Task 11 review round 1, finding 6: reassigning `root.entries` on
    // every tick tears down and recreates every `Repeater` delegate,
    // including a focused token `TextField` mid-type — it would lose
    // keystrokes or jump the cursor every `refreshIntervalSec` (5s by
    // default). Chose "don't poll while a token field is open" over
    // "diff old vs. new entries and skip reassigning when nothing
    // changed": diffing would still let a real external state change (the
    // VPN going down from somewhere else, say) silently rewrite entries
    // out from under the open field and the row it belongs to, and it adds
    // a full deep-equality pass to every tick for a case — typing a code —
    // that lasts at most a few seconds. Pausing is simpler, costs nothing
    // while idle, and the field closing (Escape, Connect, a result coming
    // back) always leaves this same Timer running, so the very next tick
    // picks the poll back up with no extra wiring needed.
    onTriggered: if (!statusProcess.running && root.tokenForId === "") {
      statusProcess.running = true
      pollWatchdog.restart()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // nf-fa-shield (U+F132). A placeholder glyph: Tasks 10/11 may swap it
    // for a state-dependent icon (connected/disconnected/error) the way
    // panels/tailscale does with TailscaleIcon.
    text: ""
    // Built-in WidgetButton property: drops opacity to 0.45 when true —
    // the "full brightness when active" idiom panels/tailscale uses for
    // its own bar icon (there via a color swap on a dedicated icon
    // component; here via `dimmed`, since this shield glyph has no
    // separate connected/disconnected variant yet).
    dimmed: !root.anyUp
    // Built-in WidgetButton property, read by its own internal MouseArea
    // (onEntered/onExited -> bar.showTooltip) — the same mechanism
    // bar/widgets/Microphone.qml and SystemUpdate.qml use for their own
    // bar-icon tooltips. No separate PanelToolTip needed.
    tooltipText: root.tooltipText
    // Branching on WidgetButton's own `pressed(button)` signal is exactly
    // how panels/tailscale's bar button tells left from right click; see
    // this file's header comment for why that beats adding a second
    // MouseArea here.
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) root.toggleLastUsed()
      else root.toggle()
    }
  }

  // KeyboardPanel, not PopupCard. PopupCard is an xdg-popup of the bar's
  // layer surface, and the bar never takes keyboard focus: an xdg-popup
  // only gets keys when a click happens to route focus through its parent,
  // so the token field rendered but would not take input — "sometimes",
  // depending on what had focus when the challenge arrived. KeyboardPanel
  // is the shell's own answer to that (a layer-shell surface that primes
  // Exclusive focus on open, then settles on OnDemand), and the reference
  // this file follows, panels/network, uses it for its inline passphrase
  // field for exactly this reason.
  property Item tokenFieldItem: null

  KeyboardPanel {
    id: popup
    anchorItem: button
    bar: root.bar
    owner: root
    open: root.opened
    // On open the panel forces focus onto this. With a challenge live that
    // has to be the field itself: its own onVisibleChanged does not fire
    // when the popup reopens over a row that was already expanded.
    focusTarget: root.tokenFieldItem && root.tokenFieldItem.visible ? root.tokenFieldItem : focusRoot
    contentWidth: popup.fittedContentWidth(Style.space(280))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    FocusScope {
      id: focusRoot
      width: parent.width
      height: column.implicitHeight
      Keys.onEscapePressed: root.close()

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      PanelSectionHeader {
        text: "VPN"
        foreground: root.foreground
        fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
      }

      Text {
        textFormat: Text.PlainText
        visible: root.entries.length === 0
        text: "No VPNs configured yet."
        color: root.foreground
        font.family: root.bar ? root.bar.fontFamily : Style.font.family
        font.pixelSize: Style.font.body
      }

      Repeater {
        model: root.entries
        // Task 11 review, finding 2: `{"vpns":[null]}` is not reachable
        // today (cmd_list/cmd_status always build real objects), but this
        // delegate now dereferences modelData in several more places than
        // Task 10's read-only row did, so every one of them is guarded
        // against a null element rather than trusting the shape by eye.
        delegate: Column {
          width: column.width
          spacing: Style.space(4)

          // Fix: the row MouseArea used to sit inside this Row with
          // `anchors.fill: parent`. A Row is a positioner: it lays out
          // every visible child, and Qt refuses horizontal anchors on
          // items inside one ("Cannot specify left/right/horizontalCenter
          // anchors for items inside Row"), so the MouseArea got no
          // geometry and no row was ever clickable. Wrapping the content
          // in an Item gives the MouseArea a real parent to fill.
          Item {
            width: column.width
            // Same shape as the tailscale panel's own AuthRow
            // (`implicitHeight: row.implicitHeight + Style.spacing.rowPaddingX`):
            // the bare text height is ~15px, too thin a click target for a
            // row whose whole purpose is being clicked.
            height: rowContent.implicitHeight + Style.spacing.rowPaddingX

            Row {
              id: rowContent
              anchors.verticalCenter: parent.verticalCenter
              width: column.width
              spacing: Style.space(8)
              Text {
                textFormat: Text.PlainText
                text: modelData ? Model.stateGlyph(modelData.state) : Model.stateGlyph(undefined)
                // Final review, F2: a row with a recorded lastFailure reads
                // just as urgent as one whose polled state is itself
                // "failed" — see root.subtitleFor's own comment for why the
                // two are usually not the same thing (cmd_status's own
                // envelope never carries "failed" for an ordinary down VPN).
                color: root.urgentFor(modelData) ? root.urgent : root.foreground
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.body
              }
              Text {
                textFormat: Text.PlainText
                // Found while QML-testing finding 4: the id-less failure
                // envelope (`vpnctl status`'s own `{state:"failed",...}`,
                // e.g. from a transiently invalid vpns.json) has no `.name`
                // either, and `modelData ? modelData.name : ""` only guarded
                // against `modelData` itself being null — `undefined` still
                // reached this binding and QML logged "Unable to assign
                // [undefined] to QString". Harmless (not a crash), but
                // cheap to close now that the same row is already being
                // special-cased for finding 4.
                text: modelData ? (modelData.name || "") : ""
                color: root.foreground
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.body
              }
              Text {
                textFormat: Text.PlainText
                // "working…" is right for a connect the user cannot help
              // with; once the gateway has challenged, the honest status
              // is that it is waiting for them, not for the network.
              text: modelData && root.tokenForId === modelData.id
                      ? "enter the code"
                      : (modelData && root.busyId === modelData.id ? "working…" : root.subtitleFor(modelData))
                color: root.urgentFor(modelData) ? root.urgent : root.dim
                font.family: root.bar ? root.bar.fontFamily : Style.font.family
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
                width: Math.max(0, column.width - Style.space(60))
              }
            }

            // Click: disconnect if up/connecting, open the token field if
            // the VPN needs one and is down, otherwise connect straight
            // away. See root.activate().
            //
            // Task 11 review round 1: `enabled` covers both finding 2 (no
            // action while another is in flight, same idiom as
            // `panels/network/Panel.qml:1679`'s `enabled: !root.busy`) and
            // finding 4 (a row with no `id` — the shape `vpnctl status`'s
            // own id-less failure envelope renders as, e.g. from a
            // transiently invalid `vpns.json` — is made non-actionable
            // here rather than relying on `activate()`'s own guard alone,
            // so it never even looks clickable).
            MouseArea {
              anchors.fill: parent
              // hoverEnabled + cursorShape is the first-party idiom
              // (Ui/CursorSurface users such as the tailscale panel's
              // AuthRow): it also makes "is this row even receiving
              // input?" answerable by eye, which the first real install
              // needed and the QML harness cannot show.
              hoverEnabled: true
              cursorShape: root.busy ? Qt.ArrowCursor : Qt.PointingHandCursor
              enabled: !root.busy && !!modelData && !!modelData.id
              onClicked: if (modelData) root.activate(modelData)
            }
          }

          Row {
            visible: !!modelData && root.tokenForId === modelData.id
            // Task 11 review round 1, finding 2 disabled this whole row
            // while an action was in flight, on the reasoning that no
            // second action should start mid-flight. The two-phase
            // connect inverts that: the moment this field matters is
            // precisely while `vpnctl up` is still running and parked on
            // the gateway's challenge, so `enabled: !root.busy` would
            // grey out the one control the user is being asked to use.
            // The guard that finding 2 was really about — never starting
            // a *second* connect — lives in submitToken, which writes to
            // the running process instead of launching anything.
            enabled: !root.busy || root.busyId === (modelData ? modelData.id : "")
            width: column.width
            spacing: Style.space(8)
            TextField {
              id: tokenField
              // Task 11 review round 1, finding 5: deliberately not
              // `password: true`, breaking with this codebase's own
              // masking convention elsewhere (`panels/network`'s inline
              // passphrase field) — the token is single-use and consumed
              // within seconds of being typed, so masking it only adds
              // typing errors for no real secrecy benefit. Noted here as
              // a deliberate, reviewed departure, not an oversight.
              password: false
              placeholderText: "token"
              foreground: root.foreground
              font.family: root.bar ? root.bar.fontFamily : Style.font.family
              font.pixelSize: Style.font.body
              horizontalPadding: Style.spacing.controlGap
              verticalPadding: Style.spacing.controlPaddingY
              text: root.tokenText
              onTextChanged: root.tokenText = text
              onAccepted: root.submitToken(modelData)
              Keys.onEscapePressed: root.cancelTokenEntry()
              // Same idiom as panels/network's own inline passphrase field:
              // grab focus as soon as the row becomes visible, and again if
              // the delegate is recreated while already visible (a poll
              // landing mid-type never steals focus since `visible` itself
              // doesn't change, but a fresh instance after a model reset
              // would otherwise sit unfocused).
              onVisibleChanged: if (visible) {
                root.tokenFieldItem = tokenField
                Qt.callLater(forceActiveFocus)
              }
              Component.onCompleted: if (visible) {
                root.tokenFieldItem = tokenField
                Qt.callLater(forceActiveFocus)
              }
              Component.onDestruction: if (root.tokenFieldItem === tokenField) root.tokenFieldItem = null
            }
            Button {
              text: "Connect"
              foreground: root.foreground
              fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
              onClicked: root.submitToken(modelData)
            }
          }
        }
      }
    }
    }
  }
}
