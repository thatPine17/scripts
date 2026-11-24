#!/bin/bash
# Interactive OpenCode session reviewer (OpenCode 2.x).
#
# One searchable fzf list of all root sessions. Every read and write goes
# through the OpenCode API (`opencode api ...`); the SQLite DB is never touched.
#
# Usage: review_sessions.sh [--stale]
#   --stale   start with only empty sessions and sessions whose directory is gone
#
# Keys: enter open | tab mark | ctrl-r rename | ctrl-v move | ctrl-d delete |
#       ctrl-a archive | ctrl-s sort | ctrl-f stale filter | esc quit

set -uo pipefail

SELF="$(readlink -f "$0")"
LIMIT=2000

DIM=$'\033[2m'; RED=$'\033[31m'; CYAN=$'\033[36m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'

api() { opencode api "$@"; }

pause() { read -r -n 1 -s -p "${1:-Press any key...}" _ </dev/tty; echo; }

short() { local d="$1"; printf '%s' "${d/#$HOME/\~}"; }

rel_age() {
    local diff=$(( $(date +%s) - $1 / 1000 ))
    if   (( diff < 60 ));      then echo "now"
    elif (( diff < 3600 ));    then echo "$((diff / 60))m ago"
    elif (( diff < 86400 ));   then echo "$((diff / 3600))h ago"
    elif (( diff < 604800 ));  then echo "$((diff / 86400))d ago"
    elif (( diff < 2592000 )); then echo "$((diff / 604800))w ago"
    else                            echo "$((diff / 2592000))mo ago"
    fi
}

# jq lookup of one field of a cached session. Usage: field ID '.title'
field() { jq -r --arg id "$1" ".[] | select(.id == \$id) | $2" "$RS_TMP/list.json"; }

# ── fzf callbacks ────────────────────────────────────────────────────────────

cmd_list() {
    local sort filter raw
    sort=$(<"$RS_TMP/sort"); filter=$(<"$RS_TMP/filter")
    raw=$(api session.list --param limit="$LIMIT" --param parentID=null --param archived=false) \
        || { echo -e "x\tFailed to list sessions: is the OpenCode service running?"; return; }
    jq '.data' <<<"$raw" >"$RS_TMP/list.json"
    local n; n=$(jq length "$RS_TMP/list.json")
    (( n >= LIMIT )) && echo "WARNING: hit the $LIMIT session limit" >"$RS_TMP/msg"

    jq -r --arg sort "$sort" '
        .
        | (if $sort == "dir"
           then sort_by([.location.directory, -.time.updated])
           else sort_by(-.time.updated) end)[]
        | [ .id, .time.updated, .location.directory,
            ((.title // "") | gsub("[\t\n\r]"; " ") | if . == "" then "(untitled)" else . end),
            ((.tokens.input + .tokens.output) | tostring) ]
        | @tsv' "$RS_TMP/list.json" |
    while IFS=$'\t' read -r id upd dir title tok; do
        local missing="" empty="" style="" tag=""
        [[ -d "$dir" ]] || missing=1
        [[ "$tok" == "0" ]] && empty=1
        if [[ "$filter" == "stale" && -z "$missing" && -z "$empty" ]]; then continue; fi
        [[ -n "$empty" ]] && style="$DIM"
        [[ -n "$missing" ]] && tag="  ${RED}[dir missing]${RESET}"
        printf '%s\t%s%-8s  %-55.55s  %s%s%s\n' \
            "$id" "$style" "$(rel_age "$upd")" "$title" "$(short "$dir")" "$RESET" "$tag"
    done
}

cmd_header() {
    local sort filter line msg=""
    sort=$(<"$RS_TMP/sort"); filter=$(<"$RS_TMP/filter")
    line="sort: $sort | filter: $filter"
    if [[ -s "$RS_TMP/msg" ]]; then msg=$'\n'"$(<"$RS_TMP/msg")"; : >"$RS_TMP/msg"; fi
    printf 'enter open | tab mark | ctrl-r rename | ctrl-v move | ctrl-d delete | ctrl-a archive\nctrl-s sort | ctrl-f stale filter | esc quit   [%s]%s' "$line" "$msg"
}

cmd_preview() {
    local id="$1" cache="$RS_TMP/prev-$1"
    [[ "$id" == "x" ]] && return
    field "$id" '
        "Title:    \(.title // "(untitled)")",
        "Dir:      \(.location.directory)",
        "Agent:    \(.agent // "-")  \(.model.id // "")",
        "Tokens:   in \(.tokens.input) / out \(.tokens.output)",
        "Cost:     $\(.cost)",
        "Created:  \(.time.created / 1000 | strflocaltime("%Y-%m-%d %H:%M"))",
        "Updated:  \(.time.updated / 1000 | strflocaltime("%Y-%m-%d %H:%M"))",
        "ID:       \(.id)"'
    [[ -d "$(field "$id" '.location.directory')" ]] || echo "${RED}Directory no longer exists${RESET}"
    echo; echo "${CYAN}First message${RESET}"
    if [[ ! -f "$cache" ]]; then
        api session.message.list --param sessionID="$id" --param limit=20 --param order=asc 2>/dev/null |
            jq -r '[.data[] | select(.type == "user")][0].text // "(none)"' | head -n 25 >"$cache"
    fi
    cat "$cache"
}

cmd_open() {
    local id="$1" dir
    dir=$(field "$id" '.location.directory')
    if [[ ! -d "$dir" ]]; then
        echo "Cannot open: directory missing. Use ctrl-v to move it." >"$RS_TMP/msg"; return
    fi
    ( cd "$dir" && WAYLAND_DISPLAY=wayland-0 setsid -f kitty --class opencode -e opencode -s "$id" >/dev/null 2>&1 )
    echo "Opened: $(field "$id" '.title')" >"$RS_TMP/msg"
}

cmd_rename() {
    local id="$1" cur new
    cur=$(field "$id" '.title // ""')
    read -e -r -i "$cur" -p "New title: " new </dev/tty
    [[ -z "$new" || "$new" == "$cur" ]] && return
    if api session.update --param sessionID="$id" -d "$(jq -nc --arg t "$new" '{title: $t}')" >/dev/null; then
        echo "Renamed." >"$RS_TMP/msg"
    else
        pause "Rename failed. Press any key..."
    fi
}

cmd_move() {
    local id="$1" cur new
    cur=$(field "$id" '.location.directory')
    echo "Session: $(field "$id" '.title')"
    read -e -r -i "$cur" -p "New directory: " new </dev/tty
    new="${new/#\~/$HOME}"
    [[ -z "$new" || "$new" == "$cur" ]] && return
    if [[ ! -d "$new" ]]; then pause "Directory does not exist: $new. Press any key..."; return; fi
    if api session.move --param sessionID="$id" -d "$(jq -nc --arg d "$new" '{directory: $d}')" >/dev/null; then
        echo "Moved." >"$RS_TMP/msg"
    else
        pause "Move failed. Press any key..."
    fi
}

cmd_delete() {
    local id ok=0 fail=0 ans
    echo "${RED}Delete ${#} session(s)?${RESET}"
    for id in "$@"; do echo "  - $(field "$id" '.title // "(untitled)"')  ($(short "$(field "$id" '.location.directory')"))"; done
    read -r -n 1 -p "[y/N] " ans </dev/tty; echo
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "Canceled." >"$RS_TMP/msg"; return; }
    for id in "$@"; do
        if api session.remove --param sessionID="$id" >/dev/null 2>&1; then ((ok++)); else ((fail++)); fi
    done
    echo "Deleted $ok, failed $fail." >"$RS_TMP/msg"
}

cmd_archive() {
    local id ok=0 ans
    echo "${YELLOW}Archive ${#} session(s)?${RESET}"
    for id in "$@"; do echo "  - $(field "$id" '.title // "(untitled)"')  ($(short "$(field "$id" '.location.directory')"))"; done
    read -r -n 1 -p "[y/N] " ans </dev/tty; echo
    [[ "$ans" == "y" || "$ans" == "Y" ]] || { echo "Canceled." >"$RS_TMP/msg"; return; }
    for id in "$@"; do
        api session.update --param sessionID="$id" -d '{"archived":true}' >/dev/null 2>&1 && ((ok++))
    done
    echo "Archived $ok." >"$RS_TMP/msg"
}

cmd_toggle() {
    case "$1" in
        sort)   [[ $(<"$RS_TMP/sort") == recent ]] && echo dir >"$RS_TMP/sort" || echo recent >"$RS_TMP/sort" ;;
        filter) [[ $(<"$RS_TMP/filter") == all ]] && echo stale >"$RS_TMP/filter" || echo all >"$RS_TMP/filter" ;;
    esac
}

# ── entry point ──────────────────────────────────────────────────────────────

if [[ "${1:-}" == --cb ]]; then
    shift; cb="$1"; shift
    "cmd_$cb" "$@"
    exit 0
fi

for dep in opencode jq fzf; do
    command -v "$dep" >/dev/null || { echo "Missing dependency: $dep" >&2; exit 1; }
done

mkdir -p /tmp/opencode
RS_TMP=$(mktemp -d /tmp/opencode/review-XXXXXX)
trap 'rm -rf "$RS_TMP"' EXIT
export RS_TMP
echo recent >"$RS_TMP/sort"
[[ "${1:-}" == --stale ]] && echo stale >"$RS_TMP/filter" || echo all >"$RS_TMP/filter"
: >"$RS_TMP/msg"

cb() { printf '%s --cb' "$SELF"; }
RELOAD="reload($(cb) list)+transform-header($(cb) header)"

"$SELF" --cb list | fzf \
    --ansi --multi --reverse --no-mouse --cycle \
    --delimiter=$'\t' --with-nth=2 \
    --prompt='sessions> ' \
    --header="$("$SELF" --cb header)" \
    --preview="$(cb) preview {1}" --preview-window='right:45%:wrap' \
    --bind "enter:execute-silent($(cb) open {1})+transform-header($(cb) header)" \
    --bind "ctrl-r:execute($(cb) rename {1})+$RELOAD" \
    --bind "ctrl-v:execute($(cb) move {1})+$RELOAD" \
    --bind "ctrl-d:execute($(cb) delete {+1})+$RELOAD" \
    --bind "ctrl-a:execute($(cb) archive {+1})+$RELOAD" \
    --bind "ctrl-s:execute-silent($(cb) toggle sort)+$RELOAD" \
    --bind "ctrl-f:execute-silent($(cb) toggle filter)+$RELOAD"
