#!/bin/bash
# voxtype-record.sh - crash-safe voice-to-text (replacement for `voxtype record toggle`).
#
# Records audio to a WAV file in /tmp, transcribes it with `voxtype transcribe`
# and pastes the text. On success the WAV moves to $DONEDIR and is deleted
# after $KEEP_HOURS hours (in case the transcript was garbage). On failure the
# WAV stays in $RECDIR and can be re-processed with `retry`.
#
# Usage: voxtype-record.sh [toggle|start|stop|retry|status]
#   toggle   start recording, or stop + transcribe if already recording (default)
#   start    start recording
#   stop     stop recording and transcribe it
#   retry    transcribe every leftover recording in $RECDIR
#   status   print "recording" or "idle", and list leftover recordings

RECDIR=/tmp/voxtype-recordings
MAX_SECS=300
KEEP_HOURS=24 # how long successfully transcribed audio is kept in done/
DONEDIR="$RECDIR/done"
LAST="$RECDIR/last-transcript.txt"
NOTIFY_ID="x-canonical-private-synchronous:voxtype-record"

notify() { # notify <title> [body]
    notify-send -a voxtype -t 4000 -h "string:$NOTIFY_ID" "$1" "${2:-}" 2>/dev/null
}

recorder_running() {
    pgrep -xf "pw-record .*$RECDIR/rec-.*" >/dev/null
}

# The tray icon (~/.local/bin/voxtype-tray) reads this file: idle|recording|transcribing.
STATE_FILE="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/voxtype/state"

set_state() {
    [ -d "$(dirname "$STATE_FILE")" ] && printf '%s' "$1" >"$STATE_FILE"
}

# Derive the state from what is actually running, so overlapping
# recordings/transcriptions don't clobber each other.
refresh_state() {
    if recorder_running; then
        set_state recording
    elif pgrep -f "voxtype -q transcribe $RECDIR/" >/dev/null; then
        set_state transcribing
    else
        set_state idle
    fi
}

start() {
    if recorder_running; then
        echo "already recording" >&2
        return 1
    fi
    mkdir -p "$RECDIR"
    local file="$RECDIR/rec-$(date +%Y%m%d-%H%M%S).wav"
    set_state recording
    notify "🎙 Recording" "Press Alt+D again to stop (max $((MAX_SECS / 60)) min)"
    # Detached session: records, then transcribes however the recording ended
    # (manual stop or time limit).
    setsid -f "$0" __session "$file" >/dev/null 2>&1 </dev/null
}

stop() {
    if ! recorder_running; then
        echo "not recording" >&2
        return 1
    fi
    # SIGINT makes pw-record finalise the WAV header cleanly. The session
    # process then continues on to transcription.
    pkill -INT -xf "pw-record .*$RECDIR/rec-.*"
}

# Transcribe one file and keep the tray state in sync.
process() {
    recorder_running || set_state transcribing
    _process "$1"
    local rc=$?
    refresh_state
    return $rc
}

# Transcribe one file. On success the audio is parked in done/, on failure it stays.
_process() {
    local file="$1" out err text rc
    [ -s "$file" ] || { rm -f "$file"; return 0; } # zero-byte: nothing to lose
    notify "⏳ Transcribing…" "$(basename "$file")"

    err=$(mktemp "$RECDIR/err.XXXXXX")
    out=$(voxtype -q transcribe "$file" 2>"$err")
    rc=$?
    # Strip the status lines `voxtype transcribe` prints before the text.
    text=$(printf '%s\n' "$out" |
        grep -vE '^(Loading audio file|Audio format|Processing [0-9]+ samples)' |
        sed -e 's/\x1b\[[0-9;]*m//g' |
        sed '/./,$!d' |
        sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')

    if [ "$rc" -ne 0 ] || [ -z "$text" ]; then
        local why="exit code $rc"
        [ "$rc" -eq 0 ] && why="no text recognised"
        notify "⚠ Transcription failed – recording kept" "$file ($why)"
        echo "$(date -Is) FAILED ($why): $file" >>"$RECDIR/failures.log"
        tail -n 5 "$err" >>"$RECDIR/failures.log" 2>/dev/null
        rm -f "$err"
        return 1
    fi
    rm -f "$err"

    # Keep a copy of the text and leave it on the clipboard as a fallback in
    # case the paste lands nowhere useful.
    printf '%s\n' "$text" >"$LAST"
    printf '%s' "$text" | wl-copy
    sleep 0.15
    ydotool key 29:1 47:1 47:0 29:0 # Ctrl+V
    notify "✅ Transcribed" "${text:0:120}"

    # Success: text is safely saved. Don't delete the audio yet, since Whisper can
    # return plausible-looking garbage. Park it in done/ and prune old ones.
    mkdir -p "$DONEDIR"
    mv -f "$file" "$DONEDIR/"
    find "$DONEDIR" -name 'rec-*.wav' -mmin +$((KEEP_HOURS * 60)) -delete 2>/dev/null
}

session() {
    local file="$1"
    trap refresh_state EXIT # never leave the tray stuck on "recording"
    timeout -s INT "$MAX_SECS" pw-record --rate 16000 --channels 1 --format s16 "$file"
    process "$file"
}

retry() {
    mkdir -p "$RECDIR"
    local f n=0
    for f in "$RECDIR"/rec-*.wav; do
        [ -e "$f" ] || continue
        # Skip a recording that is still in progress.
        pgrep -xf "pw-record .*$f" >/dev/null && continue
        process "$f" && n=$((n + 1))
    done
    echo "recovered $n recording(s)"
}

status() {
    if recorder_running; then echo recording; else echo idle; fi
    ls -1 "$RECDIR"/rec-*.wav 2>/dev/null | sed 's/^/leftover: /'
}

case "${1:-toggle}" in
toggle) if recorder_running; then stop; else start; fi ;;
start) start ;;
stop) stop ;;
retry) retry ;;
status) status ;;
__session) session "$2" ;;
*)
    echo "usage: $0 [toggle|start|stop|retry|status]" >&2
    exit 2
    ;;
esac
