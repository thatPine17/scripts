#!/bin/bash

shopt -s expand_aliases

if [ -f "$HOME/.bashrc" ]; then
    source "$HOME/.bashrc"
fi
DB_PATH="$HOME/.local/share/opencode/opencode.db"

DIM="\033[2m"
YELLOW="\033[33m"
RED="\033[31m"
CYAN="\033[36m"
GREEN="\033[32m"
BOLD="\033[1m"
RESET="\033[0m"

opened=0
deleted=0
skipped=0

QUERY="SELECT id, coalesce(title,''), directory, coalesce(summary_files,0), coalesce(summary_additions,0), coalesce(summary_deletions,0), time_updated FROM session WHERE directory NOT LIKE '%/target/%' AND title NOT LIKE '%(@%subagent)%' ORDER BY directory, time_updated DESC;"

FILTER="directory NOT LIKE '%/target/%' AND title NOT LIKE '%(@%subagent)%'"

reload_rows() {
    mapfile -t rows < <(sqlite3 "$DB_PATH" "$QUERY")
    total=${#rows[@]}
    prev_dir=""
}

reload_rows
idx=0

while (( idx >= 0 && idx < total )); do
    IFS='|' read -r id title dir files additions deletions time_updated <<< "${rows[$idx]}"

    exists=$(sqlite3 "$DB_PATH" "SELECT 1 FROM session WHERE id = '$id';" 2>/dev/null)
    if [[ -z "$exists" ]]; then
        ((idx++))
        continue
    fi

    if [[ "$dir" != "$prev_dir" ]]; then
        escaped_dir=$(echo "$dir" | sed "s/'/''/g")
        count_in_dir=$(sqlite3 "$DB_PATH" "SELECT COUNT(*) FROM session WHERE directory = '$escaped_dir' AND $FILTER;")
        prev_dir="$dir"
    fi

    while true; do
        style=""
        status_line=""

        if [[ ! -d "$dir" ]]; then
            style="$RED"
            status_line="  Status:   ${RED}dir not found${RESET}"
        elif [[ "$files" -eq 0 ]]; then
            style="$DIM"
        fi

        if [[ -z "$title" ]]; then
            title_display="${style}${YELLOW}(no title)${RESET}"
        else
            title_display="${style}${title}${RESET}"
        fi

        now=$(date +%s 2>/dev/null)
        updated_sec=$((time_updated / 1000))
        diff=$((now - updated_sec))

        if ((diff < 60)); then rel="just now"
        elif ((diff < 3600)); then rel="$((diff / 60)) min ago"
        elif ((diff < 86400)); then rel="$((diff / 3600)) hr ago"
        elif ((diff < 604800)); then rel="$((diff / 86400)) days ago"
        elif ((diff < 2419200)); then rel="$((diff / 604800)) weeks ago"
        else rel="$((diff / 2419200)) months ago"
        fi

        abs=$(date -d "@$updated_sec" "+%Y-%m-%d %H:%M" 2>/dev/null)

        if [[ "$files" -gt 0 ]]; then
            changes=" (+${additions}/-${deletions})"
        else
            changes=""
        fi

        short_dir="${dir/#$HOME/\~}"

        clear
        echo -e "${CYAN}── 📂 ${short_dir} (${count_in_dir} session$([[ "$count_in_dir" -ne 1 ]] && echo s)) ──${RESET}"
        echo
        echo -e "${CYAN}────────────────────────────────────────────────────────${RESET}"
        echo -e "  ${BOLD}Session $((idx + 1))/${total}${RESET}"
        echo -e "${CYAN}────────────────────────────────────────────────────────${RESET}"
        echo -e "  ${BOLD}Title:${RESET}    $title_display"
        echo -e "  ${BOLD}Dir:${RESET}      ${style}${short_dir}${RESET}"
        echo -e "  ${BOLD}Files:${RESET}    ${style}${files} changed${changes}${RESET}"
        echo -e "  ${BOLD}Updated:${RESET}  ${style}${rel}  (${abs})${RESET}"
        [[ -n "$status_line" ]] && echo -e "$status_line"
        echo -e "${CYAN}────────────────────────────────────────────────────────${RESET}"
        echo -e "  ${BOLD}[o]${RESET} Open  ${BOLD}[d]${RESET} Delete  ${BOLD}[r]${RESET} Rename  ${BOLD}[m]${RESET} Move  ${BOLD}[g]${RESET} Skip dir  ${BOLD}[l]${RESET} List  ${BOLD}[b]${RESET} Back  ${BOLD}[s]${RESET} Skip  ${BOLD}[q]${RESET} Quit"

        read -n 1 key < /dev/tty
        echo

        case "$key" in
            o)
                echo -e "${GREEN}Opened in new window — press ${BOLD}s${RESET}${GREEN} to continue${RESET}"
                opk "$dir" -s "$id"
                ((opened++))
                ;;
            d)
                echo -e "${RED}Delete this session? [y/N]${RESET}"
                read -n 1 confirm < /dev/tty
                echo
                if [[ "$confirm" == "y" || "$confirm" == "Y" ]]; then
                    opencode session delete "$id" 2>/dev/null
                    echo -e "${GREEN}Deleted.${RESET}"
                    ((deleted++))
                    reload_rows
                else
                    echo "Canceled."
                fi
                break
                ;;
            r)
                echo -e "${YELLOW}New title:${RESET} "
                read -r new_title < /dev/tty
                escaped=$(echo "$new_title" | sed "s/'/''/g")
                sqlite3 "$DB_PATH" "UPDATE session SET title = '$escaped' WHERE id = '$id';"
                reload_rows
                IFS='|' read -r id title dir files additions deletions time_updated <<< "${rows[$idx]:-}"
                echo -e "${GREEN}Renamed.${RESET}"
                sleep 0.5
                ;;
            m)
                echo -e "${YELLOW}New directory:${RESET} ${dir%/*}/"
                read -r new_dir < /dev/tty
                if [[ -n "$new_dir" ]]; then
                    escaped=$(echo "$new_dir" | sed "s/'/''/g")
                    sqlite3 "$DB_PATH" "UPDATE session SET directory = '$escaped' WHERE id = '$id';"
                    reload_rows
                    IFS='|' read -r id title dir files additions deletions time_updated <<< "${rows[$idx]:-}"
                    echo -e "${GREEN}Moved.${RESET}"
                    sleep 0.5
                else
                    echo "Canceled."
                    sleep 0.5
                fi
                ;;
            g)
                current_dir="$dir"
                while (( idx < total )); do
                    ((idx++))
                    if (( idx >= total )); then
                        break
                    fi
                    IFS='|' read -r _ _ d _ _ _ _ <<< "${rows[$idx]}"
                    if [[ "$d" != "$current_dir" ]]; then
                        break
                    fi
                done
                break
                ;;
            l)
                echo
                declare -a dirs=() counts=()
                prev=""
                for ((i = 0; i < total; i++)); do
                    IFS='|' read -r _ _ d _ _ _ _ <<< "${rows[$i]}"
                    if [[ "$d" != "$prev" ]]; then
                        dirs+=("$d")
                        counts+=(0)
                    fi
                    counts[-1]=$((counts[-1] + 1))
                    prev="$d"
                done
                for ((i = 0; i < ${#dirs[@]}; i++)); do
                    n=$((i + 1))
                    d="${dirs[$i]}"
                    sd="${d/#$HOME/\~}"
                    c="${counts[$i]}"
                    if [[ ! -d "$d" ]]; then
                        echo -e "$(printf '%4d' $n)${DIM} | ${sd} ${RED}(dir not found)${RESET}"
                    else
                        echo -e "$(printf '%4d' $n) | ${sd}  (${c} session$([[ "$c" -ne 1 ]] && echo s))"
                    fi
                done
                echo
                echo -e "${YELLOW}Jump to directory:${RESET} "
                read -r num < /dev/tty
                if [[ "$num" =~ ^[0-9]+$ ]] && (( num >= 1 && num <= ${#dirs[@]} )); then
                    target="${dirs[$((num - 1))]}"
                    for ((i = 0; i < total; i++)); do
                        IFS='|' read -r _ _ d _ _ _ _ <<< "${rows[$i]}"
                        if [[ "$d" == "$target" ]]; then
                            idx="$i"
                            break
                        fi
                    done
                    IFS='|' read -r id title dir files additions deletions time_updated <<< "${rows[$idx]}"
                    prev_dir=""
                fi
                ;;
            b)
                if (( idx > 0 )); then
                    ((idx--))
                fi
                break
                ;;
            s)
                ((idx++))
                ((skipped++))
                break
                ;;
            q)
                echo
                break 2
                ;;
        esac
    done
done

clear
echo -e "${CYAN}────────────────────────────────────────────────────────${RESET}"
echo -e "  ${BOLD}Done.${RESET}"
echo -e "  Reviewed: ${total}  |  ${GREEN}Opened: ${opened}${RESET}  ${RED}Deleted: ${deleted}${RESET}  Skipped: ${skipped}"
echo -e "${CYAN}────────────────────────────────────────────────────────${RESET}"
