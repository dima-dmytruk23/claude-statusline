#!/usr/bin/env bash
# Installs claude-statusline into one Claude Code configuration directory: ~/.claude, or
# $CLAUDE_CONFIG_DIR when it is set. Run it again from the clone for every other configuration
# directory you use.
#
# It sets the statusLine key in <config dir>/settings.json and keeps every other key. The command
# runs statusline.sh straight from this clone, so `git pull` updates the line. The installer copies
# settings.json to settings.json.bak.<timestamp> before it changes the file, and it is safe to run
# again. (There is no link into the configuration directory: Git Bash on Windows makes a copy for
# `ln -s` unless Windows allows symbolic links, and a copy would never see a pull.)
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
  --uninstall        remove the statusLine key that this script set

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

# jq.exe on Windows ends its lines with CRLF. The installer compares and stores what jq prints,
# so it reads every jq result without carriage returns.
jq() {
  command jq "$@" | tr -d '\r'
}

repo=$(cd "$(dirname "$0")" && pwd -P)
script=$repo/statusline.sh
config_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
settings=$config_dir/settings.json
# The first versions ran the line through this link. It is still recognised as ours, and it is
# removed, so an older install moves to the clone path on its next run.
old_link=$config_dir/statusline.sh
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

# The statusLine command, when this script set it; nothing otherwise. The paths are compared here
# and not in jq: Git Bash rewrites a path argument for jq.exe into the C:/... form, so a path
# given to jq with --arg would never match the /c/... path inside the stored command.
our_command() {
  local command
  [ -f "$settings" ] || return 0
  command=$(jq -r '.statusLine.command? // ""' "$settings")
  case $command in
    *"$script"* | *"$old_link"*) printf '%s' "$command" ;;
  esac
}

# remove_old_link: removes the link of an older version, and only when it points into this clone.
remove_old_link() {
  if [ -L "$old_link" ] && [ "$(readlink "$old_link")" = "$script" ]; then
    rm "$old_link"
    printf 'Removed the old link %s\n' "$old_link"
  fi
}

if [ "$uninstall" -eq 1 ]; then
  if [ -n "$(our_command)" ]; then
    write_settings 'del(.statusLine)'
  elif [ -f "$settings" ]; then
    printf 'Left %s alone: its statusLine is not the one this script set\n' "$settings"
  fi
  remove_old_link
  exit 0
fi

# The segments come from the script itself, so the menu cannot miss one.
catalog=$(bash "$script" --list)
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
previous_command=$(our_command)
previous_refresh=""
if [ -n "$previous_command" ]; then
  previous_refresh=$(jq -r '.statusLine.refreshInterval? // empty' "$settings")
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
if [ -n "$tz" ]; then
  # Git Bash on Windows has no time zone database, and its date ignores a zone it cannot find.
  [ -d /usr/share/zoneinfo ] \
    || die "this machine has no /usr/share/zoneinfo, so --tz cannot work here; leave it out, and the line shows the time of the system"
  [ -e "/usr/share/zoneinfo/$tz" ] \
    || die "unknown time zone '$tz'; use a name from /usr/share/zoneinfo, for example Europe/Kyiv"
fi

mkdir -p "$config_dir"

command="STATUSLINE_SHOW=$(quote "$show") "
if [ -n "$tz" ]; then
  command="${command}STATUSLINE_TZ=$(quote "$tz") "
fi
# A session under another configuration directory reads its account from there. The variable
# is written into the command, so the line does not depend on Claude Code passing it on.
if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
  command="${command}CLAUDE_CONFIG_DIR=$(quote "$config_dir") "
fi
command="${command}bash $(quote "$script")"

if [ ! -f "$settings" ]; then
  printf '{}\n' >"$settings"
fi

previous=$(jq -c '.statusLine // empty' "$settings")
# Git Bash leaves this argument alone: it starts with STATUSLINE_SHOW=', not with a path.
wanted=$(jq -cn --arg command "$command" --argjson refresh "$refresh" \
  '{type: "command", command: $command, refreshInterval: $refresh}')
if [ "$previous" = "$wanted" ]; then
  printf '%s already has this status line. It shows: %s\n' "$settings" "$show"
  remove_old_link
  exit 0
fi
if [ -n "$previous" ]; then
  printf 'Replacing the previous statusLine: %s\n' "$previous"
fi
# shellcheck disable=SC2016 # $line is a jq variable, not a shell one
write_settings '.statusLine = $line' --argjson line "$wanted"
remove_old_link
printf 'Done. The line shows: %s. A new Claude Code session shows it.\n' "$show"
