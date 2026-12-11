#!/bin/bash
# Pure-function tests for stream-move: no PipeWire access, pw-metadata is stubbed.
set -u
PLUGIN=$(cd "$(dirname "$0")/.." && pwd)
STREAM_MOVE_NO_MAIN=1 source "$PLUGIN/stream-move"
fail=0
sink_class_ok "Audio/Sink"   || { echo "FAIL: Audio/Sink rejected"; fail=1; }
sink_class_ok "Audio/Duplex" || { echo "FAIL: Audio/Duplex rejected"; fail=1; }
sink_class_ok "Audio/Source" && { echo "FAIL: Audio/Source accepted"; fail=1; }
sink_class_ok ""             && { echo "FAIL: empty class accepted"; fail=1; }

# Stale write: the stream vanished between the check and the write -> the
# key written for the dead id must be deleted again.
calls=()
pw-metadata() { calls+=("$*"); }
node_class() { echo ""; }   # stream already gone when re-checked
pin_stream 4242 9048
printf '%s\n' "${calls[@]}" | grep -q -- "-n default -d 4242 target.object" || { echo "FAIL: stale pin not cleaned up; calls: ${calls[*]}"; fail=1; }

# Live stream: no cleanup delete after the write.
calls=()
node_class() { echo "Stream/Output/Audio"; }
pin_stream 4242 9048
printf '%s\n' "${calls[@]}" | grep -q -- "-d 4242 target.object" && { echo "FAIL: live pin was deleted; calls: ${calls[*]}"; fail=1; }
printf '%s\n' "${calls[@]}" | grep -q -- "-n default 4242 target.object 9048 Spa:Id" || { echo "FAIL: pin not written; calls: ${calls[*]}"; fail=1; }

[ $fail -eq 0 ] && echo PASS
exit $fail
