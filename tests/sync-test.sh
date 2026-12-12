#!/bin/sh
# check and wait_for evaluate their conditions later, so these stay in single quotes
# shellcheck disable=SC2016,SC2034
# Changes a notes folder the way sync tools and other programs do while xfce4-notes runs,
# then checks that every tab followed and that no text was lost.
# usage: tests/on-xvfb tests/sync-test.sh PATH/TO/xfce4-notes   (needs Xvfb, dbus-run-session,
# xfconf-query and xdotool; `meson test` runs it this way)
set -eu

# It types into windows: on a desktop the keys could reach other programs
case ${DISPLAY:-} in
    "" | :0 | :0.*)
        echo "sync-test.sh: run it through tests/on-xvfb, not on DISPLAY=${DISPLAY:-unset}" >&2
        exit 2
        ;;
esac

bin=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
notes=$work/notes
mkdir -p "$notes/notes" "$work/config/autostart" "$work/versions"
printf 'first\n' >"$notes/notes/alpha"
printf 'second\n' >"$notes/notes/beta"
printf 'third\n' >"$notes/notes/gamma"
printf 'fourth\n' >"$notes/notes/delta"

fail=0
check() {
    if eval "$2"; then
        echo "ok   $1"
    else
        echo "FAIL $1"
        fail=1
    fi
}

# Polls a shell condition for up to $2 seconds
wait_for() {
    i=0
    while ! eval "$1"; do
        i=$((i + 1))
        [ "$i" -le $(($2 * 10)) ] || return 1
        sleep 0.1
    done
}

export XDG_CONFIG_HOME="$work/config" XDG_DATA_HOME="$work/data" XDG_CACHE_HOME="$work/cache"
export NOTES_BIN="$bin" NOTES_DIR="$notes" NOTES_WORK="$work"
# The private bus may start a document portal, which mounts over $XDG_RUNTIME_DIR/doc: never the real one
mkdir -m 0700 "$work/run"
export XDG_RUNTIME_DIR="$work/run"

dbus-run-session -- sh -c '
    xfconf-query -c xfce4-panel -p /plugins/notes/global/notes-path -n -t string -s "$NOTES_DIR"
    xfconf-query -c xfce4-panel -p /plugins/notes/global/shortcut-added -n -t bool -s true
    "$NOTES_BIN" >"$NOTES_WORK/log" 2>&1 &
    echo $! >"$NOTES_WORK/pid"
    wait
' &
session=$!

# the title is the note's name; stock Xfce Notes puts the group's name and " - " before it
names='(^| - )(alpha|beta|gamma|delta)$'
wait_for '[ -s "$work/pid" ] && xdotool search --name "$names" >/dev/null 2>&1' 20
pid=$(cat "$work/pid")
win=$(xdotool search --name "$names" | head -n 1)
cd "$notes/notes"
settle() { sleep 0.6; }

# Plain rename over an existing note, like Syncthing without versioning
printf 'second, changed\n' >.syncthing.beta.tmp
mv .syncthing.beta.tmp beta
settle

# Syncthing with trash can or simple versioning: the old copy moves out first
printf 'third, changed\n' >.syncthing.gamma.tmp
mv gamma "$work/versions/gamma"
mv .syncthing.gamma.tmp gamma
settle

# Rename by another program keeps the tab
mv delta 'delta renamed'
settle

# New and deleted files
printf 'new\n' >epsilon
rm alpha
settle

# A new folder, and a nested one whose note arrives after the folder
mkdir -p "$notes/work/ideas"
settle
printf 'idea\n' >"$notes/work/ideas/one"
printf 'plan\n' >"$notes/work/plan"
settle

# Typing, and another program writing the same note before the save
xdotool windowactivate --sync "$win" 2>/dev/null || xdotool windowfocus --sync "$win"
xdotool key ctrl+End
title=$(xdotool getwindowname "$win" | sed 's/.* - //')
xdotool type --delay 20 'typed here'
printf 'written elsewhere\n' >".syncthing.$title.tmp"
mv ".syncthing.$title.tmp" "$title"
sleep 1.5

kill -TERM "$pid"
wait "$session" || true
rc=$work/config/xfce4/notes/xfce4-notes.rc
tabs=$(sed -n '/^\[notes\]/,/^\[/s/^TabsOrder=//p' "$rc")

check 'renamed-over note reloads' 'grep -qx "second, changed" beta'
check 'note replaced through versioning reloads' 'grep -qx "third, changed" gamma'
check 'note replaced through versioning keeps its tab' 'echo "$tabs" | grep -q "gamma;"'
check 'renamed note keeps its tab' 'echo "$tabs" | grep -q "delta renamed;" && ! echo "$tabs" | grep -q "delta;"'
check 'new file gets a tab' 'echo "$tabs" | grep -q "epsilon;"'
check 'deleted file loses its tab' '! echo "$tabs" | grep -q "alpha;"'
check 'new folder opens a window' 'grep -qx "\[work\]" "$rc"'
check 'nested folder opens a window' 'grep -qx "\[work/ideas\]" "$rc"'
check 'typed text is saved' 'grep -q "typed here" "$title"'
check 'the other program'"'"'s text is kept' 'grep -lx "written elsewhere" ./* | grep -q "conflict"'
check 'no warnings' '! grep -E "^\(xfce4-notes:[0-9]+\).*(WARNING|CRITICAL)" "$work/log" | grep -v -e "Status Icon" -e "autostart" -e "gtk.css" -e "icon" >/dev/null'

[ "$fail" = 0 ] || {
    echo "--- rc"
    cat "$rc"
    echo "--- files"
    ls -la
    echo "--- log"
    cat "$work/log"
}
exit "$fail"
