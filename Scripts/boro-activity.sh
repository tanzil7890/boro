#!/bin/bash
# Show a long-running command as a capsule beside the Boro pill.
#   Scripts/boro-activity.sh "npm test" npm test
# Needs the boro-hook helper (installed with Boro). Never changes the command's exit code.
HOOK="${BORO_HOOK:-/Applications/Boro.app/Contents/MacOS/boro-hook}"
LABEL="$1"; shift
ID="cmd$$"
send() { [ -x "$HOOK" ] && printf '%s' "$1" | "$HOOK" >/dev/null 2>&1; true; }
send "{\"hook_event_name\":\"BoroActivity\",\"action\":\"start\",\"id\":\"$ID\",\"text\":\"$LABEL\",\"symbol\":\"terminal\",\"tint\":\"green\",\"elapsed\":true,\"ttl\":7200}"
"$@"; RC=$?
send "{\"hook_event_name\":\"BoroActivity\",\"action\":\"end\",\"id\":\"$ID\"}"
exit $RC
