#!/usr/bin/env bash
# claude-statusline: a status line for Claude Code.
#
#   user@host:~/p/app (branch* #714) [wt name] │ you@example.com │ Opus 5.5 │ effort xhigh │ ctx 12% ...
#
# Claude Code runs this command and sends the session data as JSON on stdin
# (https://code.claude.com/docs/en/statusline). A segment is left out whenever its data is
# absent. It is never printed as 0 or as a blank.
#
# The script stays portable on purpose: bash 3.2 (the /bin/bash of macOS), GNU, BSD and BusyBox
# date, git 2.15 or later (2.31 for the worktree segment), and jq. That is why it has no mapfile,
# no $'\u...' escapes and no associative arrays.
#
# Environment:
#   STATUSLINE_SHOW    the segments to show, comma-separated (default: the ones marked "on" below)
#   STATUSLINE_TZ      time zone of the clock and of the five-hour reset (default: the machine's)
#   CLAUDE_CONFIG_DIR  Claude Code's configuration directory; the account email is read from it
#
# `statusline.sh --list` prints the catalog below. install.sh builds its menu from it, so a new
# segment needs a line here and nowhere else in the installer.

CATALOG='dir      on  user@host:~/p/app
branch   on  (main)
dirty    off (main*)
pr       on  (main #714)
worktree off [wt wt-x]
email    on  you@example.com
model    off Opus 5.5
effort   off effort xhigh
ctx      on  ctx 123k/1M (12%)
5h       on  5h 40% ↻23:20
wk       on  wk 21%
clock    on  20:50'

if [ "${1:-}" = "--list" ]; then
  printf '%s\n' "$CATALOG"
  exit 0
fi

default_show=""
while read -r name state _; do
  [ "$state" = on ] && default_show="${default_show:+$default_show,}$name"
done <<EOF
$CATALOG
EOF
show=${STATUSLINE_SHOW:-$default_show}

# on NAME: whether the segment NAME is chosen.
on() {
  case ",$show," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

input=$(cat)

# jq.exe on Windows ends its lines with CRLF. Every jq read goes through here, so no value keeps
# a carriage return: one would hide the branch (git -C gets "dir\r") and break the line apart.
jq_lines() {
  jq "$@" | tr -d '\r'
}

SEP='│'
RESETS='↻'

# The usage fields come straight from the documented input; nothing is derived or guessed.
# shellcheck disable=SC2016 # the $names are jq variables, not shell ones
fields=$(printf '%s' "$input" | jq_lines -r '
  def humanize:
    if . == null then null
    elif . >= 1000000 then
      (./1000000) as $v
      | if ($v - ($v|floor)) < 0.05 then ($v|floor|tostring) + "M"
        else (($v*10|floor)/10|tostring) + "M" end
    elif . >= 1000 then
      ((./1000) | floor | tostring) + "k"
    else
      (.|tostring)
    end;

  def pct:
    if . == null then null else ((. + 0.5) | floor | tostring) + "%" end;

  (.workspace.current_dir // .cwd // "") as $cwd
  | (.context_window // {}) as $cw
  | (if ($cw.total_input_tokens != null and $cw.context_window_size != null) then
       "ctx " + ($cw.total_input_tokens | humanize) + "/" + ($cw.context_window_size | humanize)
         + (if $cw.used_percentage != null then " (" + ($cw.used_percentage | pct) + ")" else "" end)
     else null end) as $ctx
  | ((.rate_limits.five_hour) // null) as $fh
  | (if $fh != null and $fh.used_percentage != null then "5h " + ($fh.used_percentage | pct) else null end) as $five
  | ((.rate_limits.seven_day) // null) as $wk
  | (if $wk != null and $wk.used_percentage != null then "wk " + ($wk.used_percentage | pct) else null end) as $week
  | (.model.display_name // .model.id // "") as $model
  | (.effort.level // null | if type == "string" and . != "" then "effort " + . else "" end) as $effort
  | $cwd,
    $model,
    $effort,
    ($ctx // ""),
    ($cw.used_percentage // null | if type == "number" then ((. + 0.5) | floor | tostring) else "" end),
    ($five // ""),
    (($fh.resets_at // null) | if type == "number" then (floor | tostring) else "" end),
    ($week // ""),
    (.pr.number // null | if type == "number" then tostring elif type == "string" then . else "" end)
' 2>/dev/null) || fields=""

{
  IFS= read -r cwd
  IFS= read -r model
  IFS= read -r effort
  IFS= read -r ctx
  IFS= read -r ctx_pct
  IFS= read -r five
  IFS= read -r five_reset
  IFS= read -r week
  IFS= read -r pr
} <<EOF
$fields
EOF

# Every time on the line uses one time zone: STATUSLINE_TZ when it is set, else the machine's.
tzdate() {
  if [ -n "${STATUSLINE_TZ:-}" ]; then
    TZ=$STATUSLINE_TZ date "$@"
  else
    date "$@"
  fi
}

# at FORMAT EPOCH: GNU and BusyBox date take -d @EPOCH, BSD date (macOS) takes -r EPOCH.
at() {
  if date -d @0 +%s >/dev/null 2>&1; then
    tzdate -d "@$2" "+$1"
  else
    tzdate -r "$2" "+$1"
  fi
}

case $five_reset in
  '' | *[!0-9]*) ;;
  *) [ -n "$five" ] && five="$five $RESETS$(at %H:%M "$five_reset")" ;;
esac

if [ -z "$cwd" ]; then
  cwd=$(pwd)
fi

# Claude Code on Windows can send a Windows path (C:\Users\...). Git Bash's cygpath turns it into
# the /c/Users/... form that $HOME uses, so the ~ abbreviation below still matches.
case $cwd in
  [A-Za-z]:[\\/]*)
    if command -v cygpath >/dev/null 2>&1; then
      cwd=$(cygpath -u "$cwd")
    fi
    ;;
esac

# The first group says where the session works. Its parts stand side by side, like a prompt.
where=""
beside() {
  where="${where:+$where }$1"
}

if on dir; then
  # The same abbreviation that bash's \w performs: $HOME, and only a whole $HOME, becomes ~.
  case $cwd in
    "$HOME") dir='~' ;;
    "$HOME"/*) dir="~${cwd#"$HOME"}" ;;
    *) dir=$cwd ;;
  esac
  # Every directory but the last shrinks to its first character, as fish shows it: ~/w/a/app.
  # A hidden directory keeps its dot and one more character. A name that starts with another
  # character than an ASCII letter, digit, _ or - stays whole: one byte of it is not a character.
  short="" rest=$dir
  while [ "${rest#*/}" != "$rest" ]; do
    part=${rest%%/*}
    rest=${rest#*/}
    case $part in
      .?*) part=${part:0:2} ;;
      [A-Za-z0-9_-]*) part=${part:0:1} ;;
    esac
    short="$short$part/"
  done
  dir=$short$rest
  # The short host name. `hostname -s` would do it, but the hostname of Git Bash has no -s.
  host=$(hostname 2>/dev/null)
  host=${host%%.*}
  # The same chroot indicator that Debian's ~/.bashrc computes.
  chroot_part=""
  if [ -r /etc/debian_chroot ]; then
    chroot_part="($(cat /etc/debian_chroot))"
  fi
  beside "$(printf '%s\033[01;32m%s@%s\033[00m:\033[01;34m%s\033[00m' \
    "$chroot_part" "$(whoami)" "$host" "$dir")"
fi

branch=""
if on branch; then
  # The branch, or the short commit when HEAD is detached. Nothing outside a repository.
  # --no-optional-locks: the line runs on every refresh and must never take the index lock.
  branch=$(git --no-optional-locks -C "$cwd" symbolic-ref --quiet --short HEAD 2>/dev/null \
    || git --no-optional-locks -C "$cwd" rev-parse --short HEAD 2>/dev/null)
fi
if [ -n "$branch" ]; then
  # A * marks changes to tracked files. It costs one `git status` per refresh, so it is off by
  # default. Untracked files do not count: listing them is the slow part of `git status`.
  if on dirty && [ -n "$(git --no-optional-locks -C "$cwd" status --porcelain \
    --untracked-files=no 2>/dev/null | head -n 1)" ]; then
    branch="$branch*"
  fi
  # Claude Code sends the number of the pull request of the branch, so this costs nothing.
  if on pr && [ -n "$pr" ]; then
    branch="$branch #$pr"
  fi
  beside "$(printf '\033[01;33m(%s)\033[00m' "$branch")"
elif on pr && [ -n "$pr" ]; then
  beside "$(printf '\033[01;33m#%s\033[00m' "$pr")"
fi

if on worktree; then
  # A linked worktree: its git dir is not the repository's common git dir. The name is the
  # worktree's own directory, the one `git worktree list` prints. The main checkout prints nothing.
  gitdirs=$(git --no-optional-locks -C "$cwd" rev-parse --path-format=absolute \
    --git-dir --git-common-dir --show-toplevel 2>/dev/null) || gitdirs=""
  {
    IFS= read -r git_dir
    IFS= read -r common_dir
    IFS= read -r toplevel
  } <<EOF
$gitdirs
EOF
  if [ -n "$toplevel" ] && [ "$git_dir" != "$common_dir" ]; then
    beside "$(printf '\033[01;35m[wt %s]\033[00m' "${toplevel##*/}")"
  fi
fi

email=""
if on email; then
  # The account of the session. The input does not carry it, so it is read from Claude Code's
  # global configuration file: ~/.claude.json, or $CLAUDE_CONFIG_DIR/.claude.json when the
  # session runs under another configuration directory. Left out when nobody logged in.
  if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
    account_file=$CLAUDE_CONFIG_DIR/.claude.json
  else
    account_file=$HOME/.claude.json
  fi
  email=$(jq_lines -r '.oauthAccount.emailAddress // empty' "$account_file" 2>/dev/null)
  [ -n "$email" ] && email=$(printf '\033[36m%s\033[00m' "$email")
fi

on model || model=""
on effort || effort=""
on ctx || ctx=""
# The context turns yellow from 50% and red from 80%, the time to think about /compact.
case $ctx_pct in
  '' | *[!0-9]*) ;;
  *)
    if [ -n "$ctx" ]; then
      if [ "$ctx_pct" -ge 80 ]; then
        color=31
      elif [ "$ctx_pct" -ge 50 ]; then
        color=33
      else
        color=32
      fi
      ctx=$(printf '\033[%sm%s\033[00m' "$color" "$ctx")
    fi
    ;;
esac
on 5h || five=""
on wk || week=""
clock=""
on clock && clock=$(tzdate +%H:%M)

parts=()
for part in "$where" "$email" "$model" "$effort" "$ctx" "$five" "$week" "$clock"; do
  [ -n "$part" ] && parts+=("$part")
done
[ "${#parts[@]}" -eq 0 ] && exit 0

# The line wraps between segments when it would not fit the terminal: Claude Code cuts off what
# does not fit. It passes the width in COLUMNS, and STATUSLINE_WIDTH overrides it. Five columns
# stay free, as ccstatusline keeps them. Without a width the line never wraps.
width=${STATUSLINE_WIDTH:-${COLUMNS:-0}}
case $width in
  '' | *[!0-9]*) width=0 ;;
esac
if [ "$width" -le 5 ]; then
  out=${parts[0]}
  for part in "${parts[@]:1}"; do
    out="$out $SEP $part"
  done
  printf '%s' "$out"
  exit 0
fi

# The visible width of each part: no color codes, and one column per character. In the C locale
# every byte counts, so the UTF-8 continuation bytes (octal 200-277) are dropped before counting.
esc=$(printf '\033')
widths=$(printf '%s\n' "${parts[@]}" | LC_ALL=C sed "s/${esc}\[[0-9;]*m//g" \
  | LC_ALL=C tr -d '\200-\277' | LC_ALL=C awk '{ print length($0) }')
budget=$((width - 5))
out="" used=0 i=0
while read -r n; do
  part=${parts[$i]}
  if [ "$i" -eq 0 ]; then
    out=$part used=$n
  elif [ $((used + 3 + n)) -gt "$budget" ]; then
    out="$out
$part"
    used=$n
  else
    out="$out $SEP $part"
    used=$((used + 3 + n))
  fi
  i=$((i + 1))
done <<EOF
$widths
EOF
printf '%s' "$out"
