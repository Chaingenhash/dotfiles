// plugin/Model.js — pure functions, no QML types, so they stay testable by
// eye (and, if Task 11 adds a JS test runner, by a real test).
//
// vpnctl always prints one JSON object on stdout, on every path, on both
// `list`/`status` (success: {vpns:[...]}) and total failure (no vpns array
// at all: {state:"failed", error, message} — see lib/json.sh's json_fail).
// A crashed helper or a hung pipe could still hand this file something
// that isn't JSON at all, so parseEntries() must never throw into a QML
// binding: anything it can't make sense of becomes an empty list, which
// Panel.qml already renders as "No VPNs configured yet." — the same
// harmless shape as a config with zero vpns.

function parseEntries(text) {
  var parsed
  try {
    parsed = JSON.parse(text)
  } catch (e) {
    return []
  }
  if (parsed && Array.isArray(parsed.vpns)) return parsed.vpns
  // `vpnctl up`/`down` can also report a single result object directly
  // instead of wrapping it in {vpns:[...]}: the "already $state" refusal in
  // cmd_up is keyed by id, but a genuine failure from fail_as/die_internal
  // (bad-token, auth-failed, cert-mismatch, ...) is lib/json.sh's json_fail
  // envelope, {state:"failed", error, message}, with no id at all — json_fail
  // is shared with config-level errors that never had a single vpn to name,
  // so it has no id to give. Both shapes are accepted as a one-entry list
  // here (Task 11 review, finding 1): before this, the id check alone
  // rejected the id-less failure envelope and a real `vpnctl up` failure
  // silently became `[]`, indistinguishable from a crashed helper — exactly
  // the outcome the closed error set exists to prevent. Accepting it here
  // doesn't by itself know *which* row the id-less failure belongs to; the
  // caller (Panel.qml's upProcess/downProcess handlers) knows that from the
  // id it just launched the command for, and fills it in before using the
  // result to key a row.
  if (parsed && typeof parsed.id === "string") return [parsed]
  if (parsed && parsed.state === "failed") return [parsed]
  return []
}

// errorText(code) — a generic, code-only fallback for the closed error set
// { no-password, auth-failed, bad-token, cert-mismatch, unreachable,
// not-authorized, internal }. Only used when an entry carries no
// `.message` of its own: classify_failure in bin/vpnctl folds a helper's
// merely-malformed stored password into the same "no-password" code as a
// genuinely empty keyring entry (there is no way to tell them apart from
// the helper's exit alone), so "save the password in the keyring" would be
// wrong advice for the former — subtitle() below always prefers the
// helper's own `.message` (its real first line) over this canned text, and
// only falls back to this when no message is present. The code itself is
// still meant for picking an icon or a colour, never for the label text.
function errorText(code) {
  switch (code) {
    case "no-password": return "save the password in the keyring"
    case "auth-failed": return "invalid or expired token"
    case "bad-token": return "token has invalid characters"
    case "cert-mismatch": return "the gateway certificate changed"
    case "unreachable": return "gateway unreachable"
    case "not-authorized": return "run install.sh"
    default: return "failed"
  }
}

function stateGlyph(state) {
  switch (state) {
    case "up": return "●"
    case "connecting": return "◐"
    case "failed": return "✕"
    default: return "○"
  }
}

// subtitle(entry) — the row's second line of text. For a failed entry,
// `.message` (the helper's real first line, when the entry carries one) is
// shown in preference to the generic errorText(.error) fallback; `.error`
// itself is for Panel.qml's colour/glyph choice, never for this text — see
// the note on errorText() above.
function subtitle(entry) {
  if (!entry) return ""
  if (entry.state === "up") return entry.address || "connected"
  if (entry.state === "connecting") return "connecting…"
  if (entry.state === "failed") return entry.message || errorText(entry.error)
  return "disconnected"
}

function anyUp(entries) {
  if (!Array.isArray(entries)) return false
  for (var i = 0; i < entries.length; i++) {
    if (entries[i] && entries[i].state === "up") return true
  }
  return false
}
