#!/bin/bash
# uninstall-app.sh - find a Mac app's leftover files and, if you ask, move them
# into a holding folder in your home directory.
#
# It never deletes anything. You look through the holding folder, then put it
# in the Trash yourself. To undo, move an item back to its original path
# (the holding folder keeps the same folder structure).
#
# Usage:
#   bash uninstall-app.sh "/Applications/Some App.app"         list only (dry run)
#   bash uninstall-app.sh --move "/Applications/Some App.app"  move what was found
#   bash uninstall-app.sh --move --include-related "/Applications/Some App.app"
#                                                              also move "possibly related" items
#   bash uninstall-app.sh --id com.example.app --name "Some App"
#                                                              app itself is already gone
#
# Written for the bash that ships with macOS (3.2). No dependencies.

set -u
shopt -s nocasematch

MOVE=0
INCLUDE_RELATED=0
APP=""
BID=""
NAME=""

die() { echo "Error: $*" >&2; exit 1; }

usage() {
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case "$1" in
    --move) MOVE=1 ;;
    --include-related) INCLUDE_RELATED=1 ;;
    --id)   [ $# -ge 2 ] || die "--id needs a value"; shift; BID="$1" ;;
    --name) [ $# -ge 2 ] || die "--name needs a value"; shift; NAME="$1" ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1 (try --help)" ;;
    *)  APP="$1" ;;
  esac
  shift
done

[ -n "$APP" ] || [ -n "$BID" ] || { usage; exit 2; }

# ---------------------------------------------------------------- identify app

if [ -n "$APP" ]; then
  APP="${APP%/}"
  [ -d "$APP" ] || die "not found: $APP"
  case "$APP" in
    *.app) ;;
    *) die "expected a path ending in .app" ;;
  esac
  APP="$(cd "$(dirname "$APP")" && pwd -P)/$(basename "$APP")"
  case "$APP" in
    /System/*) die "refusing to touch apps inside /System" ;;
  esac
  if [ -z "$BID" ]; then
    BID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist" 2>/dev/null || true)"
    if [ -z "$BID" ]; then
      BID="$(mdls -name kMDItemCFBundleIdentifier -raw "$APP" 2>/dev/null || true)"
      [ "$BID" = "(null)" ] && BID=""
    fi
  fi
  [ -n "$NAME" ] || NAME="$(basename "$APP" .app)"
fi

[ -n "$BID" ] || die "could not read the app's bundle identifier; pass it with --id"
[[ "$BID" =~ ^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$ ]] || die "bundle identifier looks wrong: $BID"
[ "${#BID}" -ge 5 ] || die "bundle identifier too short to match safely: $BID"
case "$BID" in
  com.apple.*) die "refusing to remove Apple's own apps ($BID)" ;;
esac

# Name matching is only used when the name is long enough to be distinctive.
NAME_OK=""
[ "${#NAME}" -ge 3 ] && NAME_OK=1

# Developer prefix, e.g. com.cleverfiles from com.cleverfiles.DiskDrill.
VENDOR=""
IFS='.' read -r p1 p2 p3 p4 <<EOF
$BID
EOF
if [ -n "${p3:-}" ]; then
  VENDOR="$p1.$p2"
  case "$VENDOR" in
    com.github|io.github|org.github|net.sourceforge|com.gitlab|io.gitlab)
      if [ -n "${p4:-}" ]; then VENDOR="$p1.$p2.$p3"; else VENDOR=""; fi ;;
  esac
fi

# ------------------------------------------------------------------- scanning

FOUND=()
RELATED=()
UNREADABLE=()

scan_dir() {   # $1 = folder, $2 = "name" if matching by app name is allowed here
  local dir="$1" mode="${2:-}" entry base
  [ -d "$dir" ] || return 0
  if ! ls "$dir" >/dev/null 2>&1; then
    UNREADABLE+=("$dir")
    return 0
  fi
  for entry in "$dir"/*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    base="${entry##*/}"
    if [[ "$base" == "$BID" || "$base" == "$BID".* || "$base" == *."$BID" || "$base" == *."$BID".* ]]; then
      FOUND+=("$entry")
    elif [ "$mode" = "name" ] && [ -n "$NAME_OK" ] && [[ "$base" == "$NAME" || "$base" == "$NAME".* ]]; then
      FOUND+=("$entry")
    elif [ "$mode" = "reports" ] && [ -n "$NAME_OK" ] && [[ "$base" == "$NAME"[_-]20[0-9][0-9]-* ]]; then
      FOUND+=("$entry")
    elif [[ "$base" == *"$BID"* ]]; then
      RELATED+=("$entry")
    elif [ -n "$VENDOR" ] && [[ "$base" == "$VENDOR".* || "$base" == *."$VENDOR".* ]]; then
      RELATED+=("$entry")
    fi
  done
}

[ -n "$APP" ] && FOUND+=("$APP")

L="$HOME/Library"
scan_dir "$L/Application Support" name
scan_dir "$L/Application Support/CrashReporter"
scan_dir "$L/Application Scripts"
scan_dir "$L/Caches" name
scan_dir "$L/Containers"
scan_dir "$L/Group Containers"
scan_dir "$L/Cookies"
scan_dir "$L/HTTPStorages"
scan_dir "$L/LaunchAgents"
scan_dir "$L/Logs" name
scan_dir "$L/Logs/DiagnosticReports" reports
scan_dir "$L/PreferencePanes" name
scan_dir "$L/Preferences"
scan_dir "$L/Preferences/ByHost"
scan_dir "$L/Saved Application State"
scan_dir "$L/WebKit"

scan_dir "/Library/Application Support" name
scan_dir "/Library/Caches" name
scan_dir "/Library/Extensions"
scan_dir "/Library/LaunchAgents"
scan_dir "/Library/LaunchDaemons"
scan_dir "/Library/Logs" name
scan_dir "/Library/Logs/DiagnosticReports" reports
scan_dir "/Library/Preferences"
scan_dir "/Library/PrivilegedHelperTools"
scan_dir "/private/var/db/receipts"

for key in DARWIN_USER_CACHE_DIR DARWIN_USER_TEMP_DIR; do
  d="$(getconf "$key" 2>/dev/null || true)"
  [ -n "$d" ] && scan_dir "${d%/}"
done

# -------------------------------------------------------------------- report

show() {   # print one path with its size
  local size
  size="$(du -sh "$1" 2>/dev/null | cut -f1)"
  printf '  %6s  %s\n' "${size:--}" "$1"
}

echo
echo "App name:          ${NAME:-(not given)}"
echo "Bundle identifier: $BID"
echo

if [ "${#FOUND[@]}" -eq 0 ]; then
  echo "Found nothing that clearly belongs to this app."
else
  echo "Belongs to this app (${#FOUND[@]}):"
  for f in "${FOUND[@]}"; do show "$f"; done
fi

if [ "${#RELATED[@]}" -gt 0 ]; then
  echo
  echo "Possibly related - same developer or a similar identifier (${#RELATED[@]}):"
  for f in "${RELATED[@]}"; do show "$f"; done
  if [ "$INCLUDE_RELATED" -eq 0 ]; then
    echo "  (left alone unless you add --include-related; check these are not another app's)"
  fi
fi

if [ "${#UNREADABLE[@]}" -gt 0 ]; then
  echo
  echo "Could not look inside (macOS privacy protection):"
  for f in "${UNREADABLE[@]}"; do echo "          $f"; done
fi

TO_MOVE=()
[ "${#FOUND[@]}" -gt 0 ] && TO_MOVE=("${FOUND[@]}")
if [ "$INCLUDE_RELATED" -eq 1 ] && [ "${#RELATED[@]}" -gt 0 ]; then
  TO_MOVE+=("${RELATED[@]}")
fi

echo
if [ "$MOVE" -eq 0 ]; then
  echo "Dry run: nothing was changed. Add --move to move the items listed above."
  exit 0
fi
[ "${#TO_MOVE[@]}" -gt 0 ] || { echo "Nothing to move."; exit 0; }

# ---------------------------------------------------------------------- move

if [ -n "$APP" ] && pgrep -f "$APP/Contents/" >/dev/null 2>&1; then
  die "$NAME is still running. Quit it first, then run this again."
fi

SAFE_NAME="$(printf '%s' "${NAME:-$BID}" | tr '/:' '--')"
HOLD="$HOME/Uninstalled Apps/$SAFE_NAME $(date +%Y-%m-%d_%H%M%S)"

printf 'Move %d item(s) to "%s"? Type yes to continue: ' "${#TO_MOVE[@]}" "$HOLD"
read -r answer
[[ "$answer" == "yes" ]] || { echo "Cancelled. Nothing was changed."; exit 0; }

mkdir -p "$HOLD" || die "could not create $HOLD"
MANIFEST="$HOLD/moved-items.txt"
echo "Original locations of the items in this folder:" > "$MANIFEST"

# Stop background helpers before moving their launch files.
if command -v launchctl >/dev/null 2>&1; then
  for f in "${TO_MOVE[@]}"; do
    case "$f" in
      "$HOME"/Library/LaunchAgents/*.plist|/Library/LaunchAgents/*.plist)
        launchctl bootout "gui/$(id -u)" "$f" >/dev/null 2>&1 || true ;;
    esac
  done
fi

NEED_ADMIN=()
MOVED=0

move_one() {   # $1 = path, $2 = "sudo" or empty
  local src="$1" dest="$HOLD$1"
  mkdir -p "$(dirname "$dest")" || return 1
  if [ "${2:-}" = "sudo" ]; then
    sudo mv "$src" "$dest" 2>/dev/null
  else
    mv "$src" "$dest" 2>/dev/null
  fi
}

for f in "${TO_MOVE[@]}"; do
  if move_one "$f"; then
    echo "$f" >> "$MANIFEST"
    MOVED=$((MOVED + 1))
  else
    NEED_ADMIN+=("$f")
  fi
done

FAILED=()
if [ "${#NEED_ADMIN[@]}" -gt 0 ]; then
  echo
  echo "${#NEED_ADMIN[@]} item(s) could not be moved with your normal rights:"
  for f in "${NEED_ADMIN[@]}"; do echo "  $f"; done
  printf 'Retry these as administrator (sudo will ask for your Mac password)? Type yes: '
  read -r answer
  if [[ "$answer" == "yes" ]]; then
    for f in "${NEED_ADMIN[@]}"; do
      case "$f" in
        /Library/LaunchDaemons/*.plist)
          sudo launchctl bootout system "$f" >/dev/null 2>&1 || true ;;
      esac
      if move_one "$f" sudo; then
        echo "$f" >> "$MANIFEST"
        MOVED=$((MOVED + 1))
      else
        FAILED+=("$f")
      fi
    done
  else
    FAILED=("${NEED_ADMIN[@]}")
  fi
fi

echo
echo "Moved $MOVED item(s) to:"
echo "  $HOLD"

if [ "${#FAILED[@]}" -gt 0 ]; then
  echo
  echo "Still in place (macOS blocked the move, or you declined):"
  for f in "${FAILED[@]}"; do echo "  $f"; done
  echo "You can drag these to the Trash in Finder (Go > Go to Folder, paste the path)."
fi

cat <<EOF

Next steps:
  - Check the holding folder, then drag it to the Trash when you are satisfied.
  - Restart the Mac so any helper that was still loaded stops.
  - Optional: clear the app's privacy permissions with
        tccutil reset All $BID
  - If the app installed a system extension, check with
        systemextensionsctl list
    Those are removed by macOS itself, not by moving files.
EOF
