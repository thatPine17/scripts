#!/bin/bash
# Interactive OpenCode session reviewer (OpenCode 2.x).
#
# One searchable fzf list of all root sessions. Every read and write goes
# through the OpenCode API (`opencode api ...`); the SQLite DB is never touched.
# Everything, including prompts and confirmations, happens inside the fzf screen:
# rename and move use the search box as the input line, delete and archive ask
# y/n in the footer.
#
# Usage: review_sessions.sh [--stale]
#   --stale   start with only empty sessions and sessions whose directory is gone
#
# Keys: enter open | tab mark | ctrl-r rename | ctrl-v move | ctrl-d delete |
#       ctrl-a archive | ctrl-s sort | ctrl-f stale filter | esc quit

set -uo pipefail

SELF="$(readlink -f "$0")"
LIMIT=2000

DIM=$'\033[2m'; RED=$'\033[31m'; CYAN=$'\033[36m'; RESET=$'\033[0m'

api() { opencode api "$@"; }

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
        (if $sort == "dir"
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

cmd_prompt() {
    case "$(<"$RS_TMP/mode")" in
        rename)  printf 'new title> ' ;;
        move)    printf 'new directory> ' ;;
        delete)  printf 'confirm delete> ' ;;
        archive) printf 'confirm archive> ' ;;
        *)       printf 'sessions [%s, %s]> ' "$(<"$RS_TMP/sort")" "$(<"$RS_TMP/filter")" ;;
    esac
}

# Footer: confirmation question, mode hint, or the last result message. Single line.
cmd_footer() {
    local mode n first
    mode=$(<"$RS_TMP/mode")
    case "$mode" in
        delete|archive)
            n=$(wc -l <"$RS_TMP/target")
            first=$(field "$(head -n 1 "$RS_TMP/target")" '.title // "(untitled)"')
            (( n > 1 )) && first="$first (+$((n - 1)) more)"
            printf '%s "%s"? [y/N]' "${mode^}" "$first" ;;
        rename) printf 'Edit the title in the search box. enter saves, esc cancels.' ;;
        move)   printf 'Edit the directory in the search box. enter saves, esc cancels.' ;;
        *)      if [[ -s "$RS_TMP/msg" ]]; then head -n 1 "$RS_TMP/msg"; : >"$RS_TMP/msg"; fi ;;
    esac
}

cmd_curtitle() { field "$(<"$RS_TMP/target")" '.title // ""'; }
cmd_curdir()   { field "$(<"$RS_TMP/target")" '.location.directory'; }
cmd_prevq()    { cat "$RS_TMP/prevq"; }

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
    echo "Opened: $(field "$id" '.title // "(untitled)"')" >"$RS_TMP/msg"
}

cmd_toggle() {
    case "$1" in
        sort)   [[ $(<"$RS_TMP/sort") == recent ]] && echo dir >"$RS_TMP/sort" || echo recent >"$RS_TMP/sort" ;;
        filter) [[ $(<"$RS_TMP/filter") == all ]] && echo stale >"$RS_TMP/filter" || echo all >"$RS_TMP/filter" ;;
    esac
}

# ── actions (target ids live in $RS_TMP/target, one per line) ────────────────

do_rename() {
    local id new="$1"
    id=$(<"$RS_TMP/target")
    if [[ -z "$new" || "$new" == "$(field "$id" '.title // ""')" ]]; then echo "Rename canceled." >"$RS_TMP/msg"; return; fi
    if api session.update --param sessionID="$id" -d "$(jq -nc --arg t "$new" '{title: $t}')" >/dev/null 2>&1; then
        echo "Renamed." >"$RS_TMP/msg"
    else
        echo "Rename failed." >"$RS_TMP/msg"
    fi
}

# Returns 1 (with a message) if the input is invalid, so the input mode stays open.
do_move() {
    local id new="$1"
    id=$(<"$RS_TMP/target")
    new="${new/#\~/$HOME}"
    if [[ -z "$new" || "$new" == "$(field "$id" '.location.directory')" ]]; then echo "Move canceled." >"$RS_TMP/msg"; return 0; fi
    if [[ ! -d "$new" ]]; then echo "Not a directory: $new" >"$RS_TMP/msg"; return 1; fi
    if api session.move --param sessionID="$id" -d "$(jq -nc --arg d "$new" '{directory: $d}')" >/dev/null 2>&1; then
        echo "Moved." >"$RS_TMP/msg"
    else
        echo "Move failed." >"$RS_TMP/msg"
    fi
}

do_delete() {
    local id ok=0 fail=0
    while read -r id; do
        if api session.remove --param sessionID="$id" >/dev/null 2>&1; then ((ok++)); else ((fail++)); fi
    done <"$RS_TMP/target"
    echo "Deleted $ok, failed $fail." >"$RS_TMP/msg"
}

do_archive() {
    local id ok=0 fail=0
    while read -r id; do
        if api session.update --param sessionID="$id" -d '{"archived":true}' >/dev/null 2>&1; then ((ok++)); else ((fail++)); fi
    done <"$RS_TMP/target"
    echo "Archived $ok, failed $fail." >"$RS_TMP/msg"
}

# ── key dispatcher ───────────────────────────────────────────────────────────
# Called from fzf as `transform(...)`; prints fzf actions to perform.
# Usage: cmd_key KEY CURRENT_ID [SELECTED_IDS...]   (the query is in $FZF_QUERY)
# Modes: normal | rename | move | delete | archive (state in $RS_TMP/mode)

cmd_key() {
    local key="$1" cur="$2"; shift 2
    local mode; mode=$(<"$RS_TMP/mode")
    local refresh="transform-prompt($SELF --cb prompt)+transform-footer($SELF --cb footer)"
    local reload="reload($SELF --cb list)"
    local leave_input="enable-search+transform-query($SELF --cb prevq)"

    case "$mode:$key" in
        normal:enter)
            [[ -n "$cur" ]] && cmd_open "$cur"
            echo "$refresh" ;;
        normal:rename|normal:move)
            [[ -z "$cur" ]] && { echo "$refresh"; return; }
            echo "$cur" >"$RS_TMP/target"; printf '%s' "$FZF_QUERY" >"$RS_TMP/prevq"; echo "$key" >"$RS_TMP/mode"
            local getter=curtitle; [[ "$key" == move ]] && getter=curdir
            echo "disable-search+transform-query($SELF --cb $getter)+$refresh" ;;
        normal:delete|normal:archive)
            [[ -z "$cur" ]] && { echo "$refresh"; return; }
            printf '%s\n' "$@" >"$RS_TMP/target"; echo "$key" >"$RS_TMP/mode"
            echo "$refresh" ;;
        normal:esc) echo abort ;;
        normal:y|normal:n) echo "put($key)" ;;

        rename:enter)
            do_rename "$FZF_QUERY"; echo normal >"$RS_TMP/mode"
            echo "$leave_input+$reload+$refresh" ;;
        move:enter)
            if do_move "$FZF_QUERY"; then
                echo normal >"$RS_TMP/mode"; echo "$leave_input+$reload+$refresh"
            else
                echo "$refresh"
            fi ;;
        rename:esc|move:esc)
            echo normal >"$RS_TMP/mode"; echo "Canceled." >"$RS_TMP/msg"
            echo "$leave_input+$refresh" ;;
        rename:y|rename:n|move:y|move:n) echo "put($key)" ;;
        rename:*|move:*) : ;;

        delete:y|archive:y)
            "do_$mode"; echo normal >"$RS_TMP/mode"
            echo "$reload+$refresh" ;;
        delete:*|archive:*)
            echo normal >"$RS_TMP/mode"; echo "Canceled." >"$RS_TMP/msg"
            echo "$refresh" ;;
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
echo normal >"$RS_TMP/mode"
: >"$RS_TMP/msg"; : >"$RS_TMP/target"; : >"$RS_TMP/prevq"

cb() { printf '%s --cb' "$SELF"; }
REFRESH="transform-prompt($(cb) prompt)+transform-footer($(cb) footer)"
RELOAD="reload($(cb) list)+$REFRESH"
key() { printf 'transform(%s key %s {1} {+1})' "$(cb)" "$1"; }

"$SELF" --cb list | fzf \
    --ansi --multi --reverse --no-mouse --cycle --track --id-nth=1 \
    --delimiter=$'\t' --with-nth=2 \
    --prompt="$("$SELF" --cb prompt)" \
    --header=$'enter open | tab mark | esc quit\n^r rename | ^v move | ^d delete\n^a archive | ^s sort | ^f stale filter' \
    --preview="$(cb) preview {1}" --preview-window='right:45%:wrap' \
    --bind "enter:$(key enter)" \
    --bind "esc:$(key esc)" \
    --bind "y:$(key y)" \
    --bind "n:$(key n)" \
    --bind "ctrl-r:$(key rename)" \
    --bind "ctrl-v:$(key move)" \
    --bind "ctrl-d:$(key delete)" \
    --bind "ctrl-a:$(key archive)" \
    --bind "ctrl-s:execute-silent($(cb) toggle sort)+$RELOAD" \
    --bind "ctrl-f:execute-silent($(cb) toggle filter)+$RELOAD"
