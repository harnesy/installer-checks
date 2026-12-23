#!/bin/sh
# Pictures of the macOS Installer's pages with harnsy's package, light and dark.
# Nothing is judged here; check.sh runs before it and leaves the second version.
#
#   sh mac/pages.sh <packages> <report>
set -u
dir=$(cd "${1:?the folder of the packages}" && pwd) || exit 1
mkdir -p "${2:?the folder of the report}/pages" && out=$(cd "$2/pages" && pwd) || exit 1
exec >"$out/log.txt" 2>&1
log="$HOME/Library/Logs/harnsy-installer.log"
dark() { osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $1"; }
# press <button>: by its name (Return presses nothing here); fails when it is not there
press() { osascript -e 'tell application "Installer" to activate' -e "tell application \"System Events\" to tell process \"Installer\" to click (first button of window 1 whose name is \"$1\")" >/dev/null; }
there() { osascript -e "tell application \"System Events\" to tell process \"Installer\" to exists (first button of window 1 whose name is \"$1\")" 2>/dev/null | grep -q true; }
for mode in light dark; do
    if [ $mode = dark ]; then dark true; else dark false; fi
    rm -f "$log"
    open "$dir/2.pkg"
    sleep 8
    osascript -e 'tell application "Installer" to activate'
    sleep 1
    screencapture -x "$out/$mode-1-first.png"
    k=2
    while [ $k -lt 6 ] && ! there Close; do
        if there Install; then press Install; break; fi
        press Continue || break
        sleep 3
        screencapture -x "$out/$mode-$k-next.png"
        k=$((k + 1))
    done
    i=0
    while ! there Close && [ $i -lt 40 ]; do sleep 3; i=$((i + 1)); done
    sleep 2
    osascript -e 'tell application "Installer" to activate'
    sleep 1
    screencapture -x "$out/$mode-9-last.png"
    tail -3 "$log"
    killall Installer 2>/dev/null
    sleep 2
done
exit 0
