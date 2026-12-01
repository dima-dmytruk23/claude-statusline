#!/usr/bin/env bash
# Installs claude-statusline into one Claude Code configuration directory: ~/.claude, or
# $CLAUDE_CONFIG_DIR when it is set. Run it again from the clone for every other configuration
# directory you use.
#
# It does two things, and both are safe to repeat:
#   1. links <config dir>/statusline.sh to statusline.sh in this clone, so `git pull` updates it;
#   2. sets the statusLine key in <config dir>/settings.json and keeps every other key.
# It copies settings.json to settings.json.bak.<timestamp> before it changes the file.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install.sh [--tz ZONE] [--refresh SECONDS]
       ./install.sh --uninstall

  --tz ZONE          show the clock and the five-hour reset in ZONE, for example Europe/Kyiv
                     (default: the time zone of the machine)
  --refresh SECONDS  also redraw the line every SECONDS, so the clock moves (default: 15)
  --uninstall        remove the statusLine key and the link that this script made

Set CLAUDE_CONFIG_DIR to install into a configuration directory other than ~/.claude.
EOF
}

die() {
  printf 'install.sh: %s\n' "$*" >&2
  exit 1
}

tz=""
refresh=15
uninstall=0
while [ $# -gt 0 ]; do
  case $1 in
    --tz) [ $# -ge 2 ] || die "--tz needs a zone"; tz=$2; shift 2 ;;
    --tz=*) tz=${1#--tz=}; shift ;;
    --refresh) [ $# -ge 2 ] || die "--refresh needs a number"; refresh=$2; shift 2 ;;
    --refresh=*) refresh=${1#--refresh=}; shift ;;
    --uninstall) uninstall=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
done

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
    '(.statusLine.command // "") | contains($link)' "$settings" >/dev/null; then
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

command=""
if [ -n "$tz" ]; then
  command="STATUSLINE_TZ=$(quote "$tz") "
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
  printf '%s already has this status line\n' "$settings"
  exit 0
fi
if [ -n "$previous" ]; then
  printf 'Replacing the previous statusLine: %s\n' "$previous"
fi
# shellcheck disable=SC2016 # $line is a jq variable, not a shell one
write_settings '.statusLine = $line' --argjson line "$wanted"
printf 'Done. A new Claude Code session shows the line.\n'
