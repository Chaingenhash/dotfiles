#!/bin/bash
# WARNING: live test. Needs a running PipeWire with at least one playback
# stream and two sinks, and it re-routes the first playback stream while it
# runs (audio will jump between outputs for a second). Any pin that stream
# already had is saved first and restored at the end.
set -u
PLUGIN=$(cd "$(dirname "$0")/.." && pwd)
stream=$(pw-dump | jq -r '[.[] | select(.info.props."media.class"=="Stream/Output/Audio")][0].id')
sinks=($(pw-dump | jq -r '.[] | select(.info.props."media.class"=="Audio/Sink") | .id'))
fail=0
prior=$(pw-metadata -n default "$stream" target.object 2>/dev/null | sed -n "s/.*value:'\([^']*\)'.*/\1/p")
restore_prior() {
  if [[ -n $prior && $prior != "-1" ]]; then
    pw-metadata -n default "$stream" target.object "$prior" Spa:Id >/dev/null
  else
    pw-metadata -n default -d "$stream" target.object >/dev/null 2>&1
  fi
}
trap restore_prior EXIT
"$PLUGIN/stream-move" "$stream" "${sinks[1]}" || fail=1
sleep 0.5
serial=$(pw-dump "${sinks[1]}" | jq -r --argjson id "${sinks[1]}" '.[] | select(.id == $id) | .info.props."object.serial"')
pw-metadata -n default "$stream" target.object | grep -q "value:'$serial'" || { echo "FAIL: target.object not set"; fail=1; }
"$PLUGIN/stream-move" "$stream" default || fail=1
pw-metadata -n default "$stream" target.object 2>&1 | grep -q "value:" && { echo "FAIL: target.object still set after default"; fail=1; }
"$PLUGIN/stream-move" 999999 "${sinks[0]}" 2>/dev/null && { echo "FAIL: accepted bogus stream id"; fail=1; }
"$PLUGIN/stream-move" "$stream" 2>/dev/null && { echo "FAIL: accepted missing sink arg"; fail=1; }
[ $fail -eq 0 ] && echo PASS
exit $fail
