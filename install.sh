#!/usr/bin/env bash
# Installs claude-statusline into one Claude Code configuration directory: ~/.claude, or
# $CLAUDE_CONFIG_DIR when it is set. Run it again from the clone for every other configuration
# directory you use.
#
# It does two things, and both are safe to repeat:
#   1. links <config dir>/statusline.sh to statusline.sh in this clone, so `git pull` updates it;
#   2. sets the statusLine key in <config dir>/settings.json and keeps every other key.
# It copies settings.json to settings.json.bak.<timestamp> before it changes the file.
#
# On a terminal it asks which segments to show. A run again without options keeps the segments,
# the time zone and the refresh interval that the previous run set.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install.sh [--show LIST | --ask] [--tz ZONE] [--refresh SECONDS]
       ./install.sh --uninstall

  --show LIST        the segments to show, comma-separated, for example branch,worktree,ctx
                     (on a terminal without --show, the installer asks)
  --ask              ask which segments to show, also when the input is not a terminal
  --tz ZONE          show the clock and the five-hour reset in ZONE, for example Europe/Kyiv;
                     "local" uses the time zone of the machine (the default)
  --refresh SECONDS  also redraw the line every SECONDS, so the clock moves (default: 15)
  --uninstall        remove the statusLine key and the link that this script made

Without an option, a run again keeps what the previous run of this script set.
Set CLAUDE_CONFIG_DIR to install into a configuration directory other than ~/.claude.
EOF
}

die() {
  printf 'install.sh: %s\n' "$*" >&2
  exit 1
}

tz="" tz_set=0
show="" show_set=0
refresh=15 refresh_set=0
ask=0
uninstall=0
while [ $# -gt 0 ]; do
  case $1 in
    --show) [ $# -ge 2 ] || die "--show needs a list"; show=$2; show_set=1; shift 2 ;;
    --show=*) show=${1#--show=}; show_set=1; shift ;;
    --ask) ask=1; shift ;;
    --tz) [ $# -ge 2 ] || die "--tz needs a zone"; tz=$2; tz_set=1; shift 2 ;;
    --tz=*) tz=${1#--tz=}; tz_set=1; shift ;;
    --refresh) [ $# -ge 2 ] || die "--refresh needs a number"; refresh=$2; refresh_set=1; shift 2 ;;
    --refresh=*) refresh=${1#--refresh=}; refresh_set=1; shift ;;
    --uninstall) uninstall=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done
[ "$show_set" -eq 1 ] && [ "$ask" -eq 1 ] && die "use --show or --ask, not both"

for tool in bash git jq; do
  command -v "$tool" >/dev/null 2>&1 || die "this status line needs $tool; install it first"
done

repo=$(cd "$(dirname "$0")" && pwd -P)
config_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
link=$config_dir/statusline.sh
settings=$config_dir/settings.json
stamp=$(date +%Y%m%d%H%M%S)

# quote VALUE: VALUE as one single-quoted shell word.
quote() {
  printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

# write_settings FILTER [jq args...]: applies FILTER to settings.json in place, after a backup.
# The new content goes through `>`, so the file keeps its mode, and a symlinked settings.json
# (for example from a dotfiles repository) keeps its link.
write_settings() {
  local filter=$1 tmp
  shift
  cp -p "$settings" "$settings.bak.$stamp"
  tmp=$(mktemp "${TMPDIR:-/tmp}/claude-statusline.XXXXXX")
  if ! jq "$@" "$filter" "$settings" >"$tmp"; then
    rm -f "$tmp"
    die "could not update $settings; it is unchanged"
  fi
  cat "$tmp" >"$settings"
  rm -f "$tmp"
  printf 'Updated %s (backup: %s)\n' "$settings" "$settings.bak.$stamp"
}

if [ -f "$settings" ]; then
  jq empty "$settings" >/dev/null 2>&1 || die "$settings is not valid JSON; fix it first"
fi

if [ "$uninstall" -eq 1 ]; then
  if [ -f "$settings" ] && jq -e --arg link "$link" \
    '(.statusLine.command? // "") | contains($link)' "$settings" >/dev/null; then
    write_settings 'del(.statusLine)'
  elif [ -f "$settings" ]; then
    printf 'Left %s alone: its statusLine is not the one this script set\n' "$settings"
  fi
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$repo/statusline.sh" ]; then
    rm "$link"
    printf 'Removed %s\n' "$link"
  fi
  exit 0
fi

# The segments come from the script itself, so the menu cannot miss one.
catalog=$(bash "$repo/statusline.sh" --list)
names=$(printf '%s\n' "$catalog" | awk '{ print $1 }')
default_show=$(printf '%s\n' "$catalog" | awk '$2 == "on" { print $1 }' | paste -sd, -)

# parse_show INPUT: the segments that INPUT names, by number or by name, comma-separated and in
# the order of the catalog. Prints the reason and fails when INPUT names an unknown segment.
parse_show() {
  local token name candidate i chosen="" result=""
  set -f
  for token in $(printf '%s' "$1" | tr ',' ' '); do
    name="" i=0
    while read -r candidate; do
      i=$((i + 1))
      if [ "$token" = "$i" ] || [ "$token" = "$candidate" ]; then
        name=$candidate
      fi
    done <<EOF
$names
EOF
    if [ -z "$name" ]; then
      set +f
      printf "unknown segment '%s'; choose from: %s\n" "$token" "$(printf '%s' "$names" | paste -sd' ' -)" >&2
      return 1
    fi
    chosen="$chosen,$name,"
  done
  set +f
  while read -r candidate; do
    case $chosen in *",$candidate,"*) result="${result:+$result,}$candidate" ;; esac
  done <<EOF
$names
EOF
  if [ -z "$result" ]; then
    printf 'choose at least one segment\n' >&2
    return 1
  fi
  printf '%s' "$result"
}

# ask_show CURRENT: shows the menu on stderr and prints the answer. Enter keeps CURRENT.
ask_show() {
  local current=$1 answer name sample mark i=0
  {
    printf 'Choose what the status line shows. [x] marks the current choice.\n'
    while read -r name _ sample; do
      i=$((i + 1))
      case ",$current," in *",$name,"*) mark='[x]' ;; *) mark='[ ]' ;; esac
      printf '  %s %d) %-9s %s\n' "$mark" "$i" "$name" "$sample"
    done <<EOF
$catalog
EOF
  } >&2
  while :; do
    printf 'Type numbers or names, separated by spaces. Press Enter to keep [x]: ' >&2
    answer=""
    if ! IFS= read -r answer; then
      printf '\n' >&2
      if [ -z "$answer" ]; then
        printf '%s' "$current"
        return 0
      fi
      parse_show "$answer"
      return
    fi
    if [ -z "$answer" ]; then
      printf '%s' "$current"
      return 0
    fi
    parse_show "$answer" && return 0
    [ -t 0 ] || return 1
  done
}

# What the previous run of this script set, when the current statusLine is ours.
previous_command=""
previous_refresh=""
if [ -f "$settings" ]; then
  previous_command=$(jq -r --arg link "$link" \
    '(.statusLine.command? // "") | select(contains($link))' "$settings")
  if [ -n "$previous_command" ]; then
    previous_refresh=$(jq -r '.statusLine.refreshInterval? // empty' "$settings")
  fi
fi
from_previous() {
  printf '%s' "$previous_command" | sed -n "s/.*$1='\([^']*\)'.*/\1/p"
}
[ "$tz_set" -eq 1 ] || tz=$(from_previous STATUSLINE_TZ)
[ "$show_set" -eq 1 ] || show=$(from_previous STATUSLINE_SHOW)
[ "$refresh_set" -eq 1 ] || refresh=${previous_refresh:-15}

if [ "$show_set" -eq 1 ]; then
  show=$(parse_show "$show") || exit 1
elif [ "$ask" -eq 1 ] || { [ -t 0 ] && [ -t 2 ]; }; then
  show=$(ask_show "${show:-$default_show}") || exit 1
fi
show=${show:-$default_show}

[ "$tz" = local ] && tz=""
case $refresh in
  '' | *[!0-9]* | 0) die "--refresh takes a whole number of seconds above 0, not '$refresh'" ;;
esac
if [ -n "$tz" ] && [ ! -e "/usr/share/zoneinfo/$tz" ]; then
  die "unknown time zone '$tz'; use a name from /usr/share/zoneinfo, for example Europe/Kyiv"
fi

mkdir -p "$config_dir"

# A file at the link's place that is not our link is moved aside, never overwritten.
if [ -e "$link" ] && [ ! -L "$link" ]; then
  mv "$link" "$link.bak.$stamp"
  printf 'Moved the existing %s to %s\n' "$link" "$link.bak.$stamp"
fi
ln -sfn "$repo/statusline.sh" "$link"
printf 'Linked %s -> %s\n' "$link" "$repo/statusline.sh"

command="STATUSLINE_SHOW=$(quote "$show") "
if [ -n "$tz" ]; then
  command="${command}STATUSLINE_TZ=$(quote "$tz") "
fi
# A session under another configuration directory reads its account from there. The variable
# is written into the command, so the line does not depend on Claude Code passing it on.
if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
  command="${command}CLAUDE_CONFIG_DIR=$(quote "$config_dir") "
fi
command="${command}bash $(quote "$link")"

if [ ! -f "$settings" ]; then
  printf '{}\n' >"$settings"
fi

previous=$(jq -c '.statusLine // empty' "$settings")
wanted=$(jq -cn --arg command "$command" --argjson refresh "$refresh" \
  '{type: "command", command: $command, refreshInterval: $refresh}')
if [ "$previous" = "$wanted" ]; then
  printf '%s already has this status line. It shows: %s\n' "$settings" "$show"
  exit 0
fi
if [ -n "$previous" ]; then
  printf 'Replacing the previous statusLine: %s\n' "$previous"
fi
# shellcheck disable=SC2016 # $line is a jq variable, not a shell one
write_settings '.statusLine = $line' --argjson line "$wanted"
printf 'Done. The line shows: %s. A new Claude Code session shows it.\n' "$show"
