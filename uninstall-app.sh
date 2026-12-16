#!/bin/bash
# uninstall-app.sh - find a Mac app's leftover files and, if you ask, remove
# them in a way you can undo.
#
# Nothing is deleted permanently. Depending on the option, items go to the
# Trash or into a holding folder in your home directory.
#
# Usage:
#   bash uninstall-app.sh "/Applications/Some App.app"
#       Lists what it found, then asks what to do: send it to the Trash, move
#       it to a holding folder, or quit. Nothing changes until you say yes.
#
# Options:
#   --trash             send the items to the Trash (skips the first question)
#   --move              move them to ~/Uninstalled Apps instead, easy to undo
#   -n, --dry-run       only list what was found; ask nothing, change nothing
#   -y, --yes           answer yes to "Move N items?" and to retrying as admin
#   --include-related   also remove "possibly related" items without asking
#   --id ID --name NAME the app itself is already gone: give its bundle ID
#   --restore FOLDER    put back what --move put in FOLDER
#   -h, --help          show this help
#
# Questions take y or n (or the whole word); Return picks the default, shown
# in capitals, which is always the choice that changes nothing.
#
# --trash uses the trash command built into macOS 15 and later. If that is
# missing or fails, it asks Finder instead, and macOS then asks once whether
# Terminal may control Finder.
# Run it as your normal user, not with sudo: it asks for admin rights itself
# when an item needs them.
# Written for the bash that ships with macOS (3.2). No dependencies.

set -u
shopt -s nocasematch

MODE=""            # "", "trash" or "move"
INCLUDE_RELATED=0
APP=""
BID=""
NAME=""
RESTORE=""
DRY_RUN=""
ASSUME_YES=""

# Questions about what to remove are only asked when someone is at the keyboard.
INTERACTIVE=""
[ -t 0 ] && INTERACTIVE=1

die() { echo "Error: $*" >&2; exit 1; }

usage() {   # print the comment block at the top of this file
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

set_mode() {
  [ -z "$MODE" ] || [ "$MODE" = "$1" ] || die "use either --trash or --move, not both"
  MODE="$1"
}

set_app() {
  [ -z "$APP" ] || die "give one app at a time (got \"$APP\" and \"$1\")"
  APP="$1"
}

REPLY_KEY=""
ask() {   # $1 = question, $2 = answers as "key:word ...", $3 = default key; sets REPLY_KEY
  local answer pair keys
  while :; do
    printf '%s ' "$1"
    answer=""
    if ! read -r answer && [ -z "$answer" ]; then
      echo                      # no more input: take the default, which changes nothing
      REPLY_KEY="$3"
      return 0
    fi
    if [ -z "$answer" ]; then
      REPLY_KEY="$3"
      return 0
    fi
    keys=""
    for pair in $2; do
      if [[ "$answer" == "${pair%%:*}" || "$answer" == "${pair#*:}" ]]; then
        REPLY_KEY="${pair%%:*}"
        return 0
      fi
      keys="$keys${keys:+, }${pair%%:*}"
    done
    echo "  Please answer one of: $keys (or press Return for the default)."
  done
}

ask_yn() {   # $1 = question; true for yes. The default is no.
  ask "$1 [y/N]" "y:yes n:no" n
  [ "$REPLY_KEY" = y ]
}

confirm() {   # like ask_yn, but --yes answers it
  [ -n "$ASSUME_YES" ] && return 0
  ask_yn "$1"
}

cancel() { echo "Cancelled. Nothing was changed."; exit 0; }

while [ $# -gt 0 ]; do
  case "$1" in
    --trash) set_mode trash ;;
    --move)  set_mode move ;;
    --include-related) INCLUDE_RELATED=1 ;;
    -n|--dry-run) DRY_RUN=1 ;;
    -y|--yes) ASSUME_YES=1 ;;
    --id)   [ $# -ge 2 ] || die "--id needs a value"; shift; BID="$1" ;;
    --name) [ $# -ge 2 ] || die "--name needs a value"; shift; NAME="$1" ;;
    --restore) [ $# -ge 2 ] || die "--restore needs a folder"; shift; RESTORE="$1" ;;
    -h|--help) usage; exit 0 ;;
    --) shift
        [ $# -le 1 ] || die "give one app at a time"
        [ $# -eq 0 ] || set_app "$1"
        break ;;
    -*) die "unknown option: $1 (try --help)" ;;
    *)  set_app "$1" ;;
  esac
  shift
done

[ -z "$DRY_RUN" ] || [ -z "$MODE" ] || die "--dry-run changes nothing, so it can't go with --$MODE"

[ "$(id -u)" -ne 0 ] \
  || die "run this as your normal user, not with sudo. It asks for admin rights itself when it needs them."

# -------------------------------------------------------------------- restore

if [ -n "$RESTORE" ]; then
  [ -z "$MODE$APP$BID$NAME$DRY_RUN" ] && [ "$INCLUDE_RELATED" -eq 0 ] \
    || die "--restore takes only the holding folder (and --yes), no other options"
  HOLD="${RESTORE%/}"
  MANIFEST="$HOLD/moved-items.txt"
  [ -f "$MANIFEST" ] || die "no moved-items.txt in \"$HOLD\". Is this a folder made by --move?"

  ITEMS=()
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      */../*|*/..) die "unexpected path in $MANIFEST: $line" ;;
      /*) ITEMS+=("$line") ;;
    esac
  done < "$MANIFEST"
  [ "${#ITEMS[@]}" -gt 0 ] || die "$MANIFEST lists no items"

  echo
  echo "Items to put back (${#ITEMS[@]}):"
  for f in "${ITEMS[@]}"; do echo "  $f"; done
  echo
  confirm "Put these back where they were?" || cancel

  restore_one() {   # $1 = original path, $2 = "sudo" or empty; sets MOVE_ERR when it fails
    local dest="$1" src="$HOLD$1" run=""
    [ "${2:-}" = "sudo" ] && run="sudo"
    MOVE_ERR=""
    if [ ! -e "$src" ] && [ ! -L "$src" ]; then
      MOVE_ERR="no longer in the holding folder"; return 1
    fi
    if [ -e "$dest" ] || [ -L "$dest" ]; then
      MOVE_ERR="something already exists there; left both alone"; return 1
    fi
    MOVE_ERR="$($run mkdir -p "$(dirname "$dest")" 2>&1 && $run mv "$src" "$dest" 2>&1)"
  }

  RESTORED=0
  ALREADY=0
  NEED_ADMIN=()
  FAILED=()
  for f in "${ITEMS[@]}"; do
    if [ ! -e "$HOLD$f" ] && [ ! -L "$HOLD$f" ] && { [ -e "$f" ] || [ -L "$f" ]; }; then
      ALREADY=$((ALREADY + 1))   # put back by an earlier run
    elif restore_one "$f"; then
      RESTORED=$((RESTORED + 1))
    elif [ -e "$HOLD$f" ] && [ ! -e "$f" ]; then
      NEED_ADMIN+=("$f")
    else
      FAILED+=("$f")
      echo "  Not put back: $f"
      echo "    $MOVE_ERR"
    fi
  done

  if [ "${#NEED_ADMIN[@]}" -gt 0 ]; then
    echo
    echo "${#NEED_ADMIN[@]} item(s) need administrator rights to put back:"
    for f in "${NEED_ADMIN[@]}"; do echo "  $f"; done
    if confirm "Put these back as administrator (sudo will ask for your Mac password)?" \
        && sudo -v; then
      for f in "${NEED_ADMIN[@]}"; do
        if restore_one "$f" sudo; then
          RESTORED=$((RESTORED + 1))
        else
          FAILED+=("$f")
          echo "  Not put back: $f"
          printf '%s\n' "${MOVE_ERR:-(no message)}" | sed 's/^/    /'
        fi
      done
    else
      FAILED+=("${NEED_ADMIN[@]}")
    fi
  fi

  echo
  echo "Put back $RESTORED item(s)."
  [ "$ALREADY" -eq 0 ] || echo "$ALREADY item(s) were already back in place."
  if [ "${#FAILED[@]}" -gt 0 ]; then
    echo "Still in the holding folder (${#FAILED[@]}):"
    for f in "${FAILED[@]}"; do echo "  $HOLD$f"; done
    exit 1
  fi
  echo "Log out and back in (or restart) so any restored background helpers start again."
  echo "The holding folder now holds only empty folders and the list; you can trash it."
  exit 0
fi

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

# A two-part identifier such as com.example is often a developer prefix
# (a mistyped --id) rather than one app, so names that only start with it
# are listed as possibly related instead of as belonging to the app.
SHORT_BID=""
case "$BID" in *.*.*) ;; *) SHORT_BID=1 ;; esac

# Name matching is only used when the name is long enough to be distinctive.
NAME_OK=""
[ "${#NAME}" -ge 3 ] && NAME_OK=1

# Developer prefix, e.g. com.cleverfiles from com.cleverfiles.DiskDrill.
# Prefixes that many unrelated apps share go one level deeper, or not at all.
VENDOR=""
IFS='.' read -r p1 p2 p3 p4 <<EOF
$BID
EOF
if [ -n "${p3:-}" ]; then
  VENDOR="$p1.$p2"
  case "$VENDOR" in
    com.github|io.github|org.github|net.sourceforge|com.gitlab|io.gitlab|com.electron|com.todesktop)
      if [ -n "${p4:-}" ]; then VENDOR="$p1.$p2.$p3"; else VENDOR=""; fi ;;
  esac
fi

# ------------------------------------------------------------------- scanning

FOUND=()
RELATED=()
UNREADABLE=()
PKG_IDS=()
RECEIPTS="/private/var/db/receipts"

note_pkg() {   # remember an installer package ID from a receipt file name
  local id="$1" p
  id="${id%.bom}"; id="${id%.plist}"
  if [ "${#PKG_IDS[@]}" -gt 0 ]; then
    for p in "${PKG_IDS[@]}"; do [ "$p" = "$id" ] && return 0; done
  fi
  PKG_IDS+=("$id")
}

scan_dir() {   # $1 = folder, $2 = "name" or "reports" to also match by app name
  local dir="$1" mode="${2:-}" entry base kind
  [ -d "$dir" ] || return 0
  if ! ls "$dir" >/dev/null 2>&1; then
    UNREADABLE+=("$dir")
    return 0
  fi
  for entry in "$dir"/*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    base="${entry##*/}"
    kind=""
    if [[ "$base" == "$BID" || "$base" == *."$BID" ]]; then
      kind=found
    elif [[ "$base" == "$BID".* || "$base" == *."$BID".* ]]; then
      if [ -z "$SHORT_BID" ] || [[ "$base" == "$BID".plist || "$base" == "$BID".savedState ]]; then
        kind=found
      else
        kind=related
      fi
    elif [ "$mode" = "name" ] && [ -n "$NAME_OK" ] && [[ "$base" == "$NAME" || "$base" == "$NAME".* ]]; then
      kind=found
    elif [ "$mode" = "reports" ] && [ -n "$NAME_OK" ] && [[ "$base" == "$NAME"[_-]20[0-9][0-9]-* ]]; then
      kind=found
    elif [[ "$base" == *"$BID"* ]]; then
      kind=related
    elif [ -n "$VENDOR" ] && [[ "$base" == "$VENDOR".* || "$base" == *."$VENDOR".* ]]; then
      kind=related
    fi
    case "$kind" in
      found)   FOUND+=("$entry") ;;
      related) RELATED+=("$entry") ;;
      *) continue ;;
    esac
    [ "$dir" = "$RECEIPTS" ] && note_pkg "$base"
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
scan_dir "$L/Internet Plug-Ins" name
scan_dir "$L/LaunchAgents"
scan_dir "$L/Logs" name
scan_dir "$L/Logs/DiagnosticReports" reports
scan_dir "$L/PreferencePanes" name
scan_dir "$L/Preferences"
scan_dir "$L/Preferences/ByHost"
scan_dir "$L/QuickLook" name
scan_dir "$L/Saved Application State"
scan_dir "$L/Services" name
scan_dir "$L/Spotlight" name
scan_dir "$L/WebKit"

scan_dir "/Library/Application Support" name
scan_dir "/Library/Caches" name
scan_dir "/Library/Extensions"
scan_dir "/Library/Internet Plug-Ins" name
scan_dir "/Library/LaunchAgents"
scan_dir "/Library/LaunchDaemons"
scan_dir "/Library/Logs" name
scan_dir "/Library/Logs/DiagnosticReports" reports
scan_dir "/Library/PreferencePanes" name
scan_dir "/Library/Preferences"
scan_dir "/Library/PrivilegedHelperTools"
scan_dir "/Library/QuickLook" name
scan_dir "/Library/Spotlight" name
scan_dir "$RECEIPTS"

for key in DARWIN_USER_CACHE_DIR DARWIN_USER_TEMP_DIR; do
  d="$(getconf "$key" 2>/dev/null || true)"
  [ -n "$d" ] && scan_dir "${d%/}"
done

# -------------------------------------------------------------------- report

human_size() {   # $1 = size in KB
  awk -v k="$1" 'BEGIN {
    if (k < 1024) printf "%dK", k
    else if (k < 1048576) printf "%.1fM", k / 1024
    else printf "%.1fG", k / 1048576
  }'
}

SHOW_KB=0
show() {   # print one path with its size; leaves the size in KB in SHOW_KB
  local kb
  kb="$(du -sk "$1" 2>/dev/null | cut -f1)"
  SHOW_KB="${kb:-0}"
  if [ -n "$kb" ]; then
    printf '  %6s  %s\n' "$(human_size "$kb")" "$1"
  else
    printf '  %6s  %s\n' "-" "$1"
  fi
}

echo
echo "App name:          ${NAME:-(not given)}"
echo "Bundle identifier: $BID"
echo

# Every item found, in the order shown, with its size, whether it is only
# "possibly related" (1) and whether it is currently picked for removal (1).
ALL=()
ALL_KB=()
ALL_REL=()
SELECTED=()
add_item() {   # $1 = path, $2 = related (0/1), $3 = selected (0/1); size from SHOW_KB
  ALL+=("$1"); ALL_KB+=("$SHOW_KB"); ALL_REL+=("$2"); SELECTED+=("$3")
}

if [ "${#FOUND[@]}" -eq 0 ]; then
  echo "Found nothing that clearly belongs to this app."
else
  echo "Belongs to this app (${#FOUND[@]}):"
  for f in "${FOUND[@]}"; do show "$f"; add_item "$f" 0 1; done
fi

if [ "${#RELATED[@]}" -gt 0 ]; then
  echo
  echo "Possibly related - same developer or a similar identifier (${#RELATED[@]}):"
  for f in "${RELATED[@]}"; do show "$f"; add_item "$f" 1 "$INCLUDE_RELATED"; done
  if [ "$INCLUDE_RELATED" -eq 1 ]; then
    echo "  (these go too, because you gave --include-related)"
  elif [ -n "$INTERACTIVE" ] && [ -z "$DRY_RUN" ]; then
    echo "  (you will be asked about these; check they are not another app's)"
  else
    echo "  (left alone unless you add --include-related; check these are not another app's)"
  fi
fi

if [ "${#UNREADABLE[@]}" -gt 0 ]; then
  echo
  echo "Could not look inside (macOS privacy protection):"
  for f in "${UNREADABLE[@]}"; do echo "          $f"; done
fi

if [ "${#PKG_IDS[@]}" -gt 0 ]; then
  echo
  echo "Installed with an installer package, which may have put files in other places"
  echo "too (for example /usr/local). To see the list, run this before removing anything:"
  for p in "${PKG_IDS[@]}"; do echo "          pkgutil --files $p"; done
fi

TO_MOVE=()
TOTAL_KB=0
collect() {   # fill TO_MOVE and TOTAL_KB from the items picked in SELECTED
  local i=0
  TO_MOVE=()
  TOTAL_KB=0
  while [ "$i" -lt "${#ALL[@]}" ]; do
    if [ "${SELECTED[$i]}" = 1 ]; then
      TO_MOVE+=("${ALL[$i]}")
      TOTAL_KB=$((TOTAL_KB + ${ALL_KB[$i]}))
    fi
    i=$((i + 1))
  done
}
collect

echo
if [ -n "$DRY_RUN" ] || { [ -z "$MODE" ] && [ -z "$INTERACTIVE" ]; }; then
  if [ "${#TO_MOVE[@]}" -gt 0 ]; then
    echo "Would remove ${#TO_MOVE[@]} item(s), about $(human_size "$TOTAL_KB")."
  fi
  echo "Dry run: nothing was changed. To remove these, run this again in Terminal"
  echo "without --dry-run and answer its questions, or add --trash or --move."
  exit 0
fi
[ "${#ALL[@]}" -gt 0 ] || { echo "Nothing to remove."; exit 0; }

# -------------------------------------------------------------------- helpers

app_running() {   # is any process running from inside the app bundle?
  local pattern
  # pgrep takes a regular expression: escape the path so characters such as
  # + ( ) in an app's name are matched literally.
  pattern="$(printf '%s' "$APP/Contents/" | sed 's/[][\\.*^$+?(){}|]/\\&/g')"
  pgrep -f "$pattern" >/dev/null 2>&1
}

if [ -n "$APP" ] && app_running; then
  die "$NAME is still running. Quit it first, then run this again."
fi

review() {   # $1 = "related" or "picked": ask about each such item, one at a time
  local i=0 n=0 count=0 rest="" which="$1"
  in_review() {
    if [ "$which" = related ]; then [ "${ALL_REL[$1]}" = 1 ]; else [ "${SELECTED[$1]}" = 1 ]; fi
  }
  while [ "$i" -lt "${#ALL[@]}" ]; do in_review "$i" && count=$((count + 1)); i=$((i + 1)); done
  echo
  echo "For each item: y = remove it, n = keep it, a = remove it and all the rest,"
  echo "s = keep it and skip the rest, q = quit without changing anything."
  i=0
  while [ "$i" -lt "${#ALL[@]}" ]; do
    if in_review "$i"; then
      n=$((n + 1))
      if [ -n "$rest" ]; then
        SELECTED[i]=$rest
      else
        echo
        printf '  %6s  %s\n' "$(human_size "${ALL_KB[$i]}")" "${ALL[$i]}"
        ask "  Remove this one? ($n of $count) [y/N/a/s/q]" "y:yes n:no a:all s:skip q:quit" n
        case "$REPLY_KEY" in
          y) SELECTED[i]=1 ;;
          n) SELECTED[i]=0 ;;
          a) SELECTED[i]=1; rest=1 ;;
          s) SELECTED[i]=0; rest=0 ;;
          q) cancel ;;
        esac
      fi
    fi
    i=$((i + 1))
  done
}

# ------------------------------------------------------------------ questions

if [ -z "$MODE" ]; then
  echo "What would you like to do?"
  echo "  t  send the items to the Trash"
  echo "  m  move them to a holding folder in your home folder (easy to undo)"
  echo "  q  quit; nothing is changed"
  ask "Choose [t/m/Q]" "t:trash m:move q:quit" q
  case "$REPLY_KEY" in
    t) MODE=trash ;;
    m) MODE=move ;;
    *) cancel ;;
  esac
fi

if [ "$MODE" = "trash" ]; then
  [ -x /usr/bin/trash ] || command -v osascript >/dev/null 2>&1 \
    || die "the Trash needs macOS (neither /usr/bin/trash nor osascript found)"
fi

related_count=0
for r in "${ALL_REL[@]}"; do [ "$r" = 1 ] && related_count=$((related_count + 1)); done
if [ "$INCLUDE_RELATED" -eq 0 ] && [ "$related_count" -gt 0 ] && [ -n "$INTERACTIVE" ]; then
  echo
  ask "Also remove the $related_count possibly related item(s)? [y]es, [N]o, [r]eview each one" \
    "y:yes n:no r:review" n
  case "$REPLY_KEY" in
    y) i=0; while [ "$i" -lt "${#ALL[@]}" ]; do
         [ "${ALL_REL[$i]}" = 1 ] && SELECTED[i]=1
         i=$((i + 1))
       done ;;
    r) review related ;;
  esac
fi

collect
[ "${#TO_MOVE[@]}" -gt 0 ] || { echo "Nothing picked. Nothing was changed."; exit 0; }

if [ "$MODE" = "move" ]; then
  SAFE_NAME="$(printf '%s' "${NAME:-$BID}" | tr '/:' '--')"
  HOLD_ROOT="$HOME/Uninstalled Apps"
  HOLD="$HOLD_ROOT/$SAFE_NAME $(date +%Y-%m-%d_%H%M%S)"
  WHERE="to \"$HOLD\""
else
  WHERE="to the Trash"
fi

if [ -z "$ASSUME_YES" ]; then
  echo
  ask "Move ${#TO_MOVE[@]} item(s), about $(human_size "$TOTAL_KB"), $WHERE? [y]es, [N]o, [r]eview each one" \
    "y:yes n:no r:review" n
  case "$REPLY_KEY" in
    n) cancel ;;
    r) review picked
       collect
       [ "${#TO_MOVE[@]}" -gt 0 ] || { echo "Nothing picked. Nothing was changed."; exit 0; }
       echo
       ask_yn "Move these ${#TO_MOVE[@]} item(s), about $(human_size "$TOTAL_KB"), $WHERE?" || cancel ;;
  esac
fi

stop_agents() {   # stop the app's per-user background helpers before removing their launch files
  local f
  command -v launchctl >/dev/null 2>&1 || return 0
  for f in "${TO_MOVE[@]}"; do
    case "$f" in
      "$HOME"/Library/LaunchAgents/*.plist|/Library/LaunchAgents/*.plist)
        launchctl bootout "gui/$(id -u)" "$f" >/dev/null 2>&1 || true ;;
    esac
  done
}

next_steps() {   # $1 = first line of advice, specific to the mode
  cat <<EOF

Next steps:
  - $1
  - Restart the Mac so any helper that was still loaded stops.
  - Optional: clear the app's privacy permissions with
        tccutil reset All $BID
  - If the app installed a system extension, check with
        systemextensionsctl list
    Those are removed by macOS itself, not by moving files.
EOF
}

# ------------------------------------------------------------- trash (Finder)

trash_one() {   # move one item to the Trash; error text goes to stderr
  local out
  # macOS 15 and later ship a trash command. Try it first: it needs no Finder permission.
  if [ -x /usr/bin/trash ]; then
    if out="$(/usr/bin/trash "$1" 2>&1)"; then
      return 0
    fi
    echo "trash command: ${out:-failed with no message}" >&2
  fi
  # Otherwise, or if that failed, ask Finder to do it.
  if command -v osascript >/dev/null 2>&1; then
    if out="$(osascript \
        -e 'on run argv' \
        -e 'set target to (POSIX file (item 1 of argv)) as alias' \
        -e 'tell application "Finder" to delete target' \
        -e 'end run' \
        "$1" 2>&1)"; then
      return 0
    fi
    echo "Finder: ${out:-failed with no message}" >&2
  fi
  return 1
}

if [ "$MODE" = "trash" ]; then
  stop_agents

  TRASHED=0
  FAILED=()
  DENIED=0
  for f in "${TO_MOVE[@]}"; do
    if err="$(trash_one "$f" 2>&1 >/dev/null)"; then
      TRASHED=$((TRASHED + 1))
    else
      FAILED+=("$f")
      case "$err" in *-1743*) DENIED=1 ;; esac
      echo "  Could not trash: $f"
      printf '%s\n' "${err:-(no message)}" | sed 's/^/    /'
    fi
  done

  echo
  echo "Sent $TRASHED item(s) to the Trash."

  if [ "${#FAILED[@]}" -gt 0 ]; then
    echo
    echo "Still in place (${#FAILED[@]}):"
    for f in "${FAILED[@]}"; do echo "  $f"; done
    if [ "$DENIED" -eq 1 ]; then
      echo "Terminal is not allowed to control Finder. Turn it on in System Settings >"
      echo "Privacy & Security > Automation > Terminal > Finder, then run this again."
    else
      echo "You can drag these to the Trash in Finder (Go > Go to Folder, paste the path),"
      echo "or run this again with --move."
    fi
  fi

  if [ "$TRASHED" -gt 0 ]; then
    next_steps "Open the Trash to check the items, then empty it."
  fi
  [ "${#FAILED[@]}" -eq 0 ] || exit 1
  exit 0
fi

# ------------------------------------------------------ move (holding folder)

mkdir -p "$HOLD" || die "could not create $HOLD"
MANIFEST="$HOLD/moved-items.txt"
echo "Original locations of the items in this folder:" > "$MANIFEST"

stop_agents

NEED_ADMIN=()
NEED_ADMIN_ERR=()
MOVED=0

move_one() {   # $1 = path, $2 = "sudo" or empty; sets MOVE_ERR when it fails
  local src="$1" dest="$HOLD$1" parent run=""
  [ "${2:-}" = "sudo" ] && run="sudo"
  parent="$(dirname "$dest")"
  MOVE_ERR=""
  mkdir -p "$parent" || { MOVE_ERR="could not create $parent"; return 1; }
  MOVE_ERR="$($run mv "$src" "$dest" 2>&1)" && return 0
  rmdir -p "$parent" 2>/dev/null   # leave no empty folders behind for items that stayed
  return 1
}

for f in "${TO_MOVE[@]}"; do
  if move_one "$f"; then
    echo "$f" >> "$MANIFEST"
    MOVED=$((MOVED + 1))
  else
    NEED_ADMIN+=("$f")
    NEED_ADMIN_ERR+=("${MOVE_ERR:-(no message)}")
  fi
done

FAILED=()
if [ "${#NEED_ADMIN[@]}" -gt 0 ]; then
  echo
  echo "${#NEED_ADMIN[@]} item(s) could not be moved with your normal rights:"
  i=0
  while [ "$i" -lt "${#NEED_ADMIN[@]}" ]; do
    echo "  ${NEED_ADMIN[$i]}"
    printf '%s\n' "${NEED_ADMIN_ERR[$i]}" | sed 's/^/    /'
    i=$((i + 1))
  done
  if confirm "Retry these as administrator (sudo will ask for your Mac password)?" \
      && sudo -v; then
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
        echo "  Could not move: $f"
        printf '%s\n' "${MOVE_ERR:-(no message)}" | sed 's/^/    /'
      fi
    done
  else
    FAILED=("${NEED_ADMIN[@]}")
  fi
fi

echo
if [ "$MOVED" -eq 0 ]; then
  # Take away the empty holding folder this run made; it holds nothing but the list.
  rm -f "$MANIFEST"
  rmdir "$HOLD" "$HOLD_ROOT" 2>/dev/null
  echo "Moved nothing."
else
  echo "Moved $MOVED item(s) to:"
  echo "  $HOLD"
fi

if [ "${#FAILED[@]}" -gt 0 ]; then
  echo
  echo "Still in place (macOS blocked the move, or you declined):"
  for f in "${FAILED[@]}"; do echo "  $f"; done
  echo "You can drag these to the Trash in Finder (Go > Go to Folder, paste the path)."
fi

if [ "$MOVED" -gt 0 ]; then
  next_steps "Check the holding folder, then drag it to the Trash when you are satisfied.
    To undo instead, run:
        bash \"$0\" --restore \"$HOLD\""
fi
[ "${#FAILED[@]}" -eq 0 ] || exit 1
exit 0
