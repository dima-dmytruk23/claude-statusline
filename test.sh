#!/usr/bin/env bash
# Tests for statusline.sh and install.sh. Everything runs inside a temporary HOME, so the tests
# never touch your own ~/.claude.
#
#   ./test.sh                          # with the bash on PATH
#   STATUSLINE_BASH=/bin/bash ./test.sh  # with another bash, for example macOS's bash 3.2

set -u

sh=${STATUSLINE_BASH:-bash}
here=$(cd "$(dirname "$0")" && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/claude-statusline-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

export HOME=$tmp/home
mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR STATUSLINE_TZ STATUSLINE_SHOW STATUSLINE_WIDTH COLUMNS
git=(git -c user.name=test -c user.email=test@example.com -c init.defaultBranch=main)

esc=$(printf '\033')
strip() { sed "s/${esc}\[[0-9;]*m//g"; }

failures=0
ok() { printf 'ok    %s\n' "$1"; }
bad() {
  printf 'FAIL  %s\n      %s\n' "$1" "$2"
  failures=$((failures + 1))
}
has() { case $2 in *"$3"*) ok "$1" ;; *) bad "$1" "expected '$3' in: $2" ;; esac; }
lacks() { case $2 in *"$3"*) bad "$1" "did not expect '$3' in: $2" ;; *) ok "$1" ;; esac; }
same() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1" "expected '$3', got '$2'"; fi; }

# line DIR [JSON-TAIL]: the line for a session in DIR, with ANSI colors removed.
full='"model":{"id":"claude-opus-5-5","display_name":"Opus 5.5"},"effort":{"level":"xhigh"},"context_window":{"total_input_tokens":123456,"context_window_size":1000000,"used_percentage":12.3},"rate_limits":{"five_hour":{"used_percentage":40,"resets_at":1800000000},"seven_day":{"used_percentage":21}}'
line() {
  printf '{"workspace":{"current_dir":"%s"}%s}' "$1" "${2:+,$2}" \
    | STATUSLINE_TZ=UTC "$sh" "$here/statusline.sh" | strip
}

echo "# statusline.sh"

repo=$HOME/projects/app
mkdir -p "$repo"
"${git[@]}" -C "$repo" init -q
"${git[@]}" -C "$repo" commit -q --allow-empty -m init
"${git[@]}" -C "$repo" worktree add -q -b feature/x "$HOME/projects/wt-x"

out=$(line "$repo" "$full")
has "the branch of the main checkout" "$out" "(main)"
# shellcheck disable=SC2088 # the line prints a literal ~, as bash's \w does
has "the directory, with HOME as ~ and the parents shortened" "$out" "~/p/app"
has "context use" "$out" "ctx 123k/1M (12%)"
has "five-hour use and its reset in STATUSLINE_TZ" "$out" "5h 40% ↻08:00"
has "seven-day use" "$out" "wk 21%"

out=$(line "$HOME/projects/wt-x" "$full")
has "the branch of a linked worktree" "$out" "(feature/x)"
lacks "no worktree mark by default" "$out" "[wt"

"${git[@]}" -C "$repo" checkout -q --detach
short=$("${git[@]}" -C "$repo" rev-parse --short HEAD)
out=$(line "$repo")
has "the short commit when HEAD is detached" "$out" "($short)"

mkdir -p "$HOME/plain" "${HOME}2"
out=$(line "$HOME/plain")
lacks "no branch outside a repository" "$out" "(main)"
out=$(STATUSLINE_SHOW=dir line "${HOME}2")
lacks "a sibling of HOME gets no ~" "$out" "~"
has "a sibling of HOME keeps its own name" "$out" "/home2"

out=$(line "$HOME/plain" '"rate_limits":{"five_hour":{"resets_at":1800000000}}')
lacks "no five-hour segment without its percentage" "$out" "5h"

out=$(printf '{}' | "$sh" "$here/statusline.sh" | strip)
lacks "no usage segments for an empty input" "$out" "ctx"
printf 'not json' | "$sh" "$here/statusline.sh" >/dev/null
same "the exit status for an input that is not JSON" "$?" "0"

lacks "no email when nobody logged in" "$(line "$HOME/plain")" "example.com"
printf '{"oauthAccount":{"emailAddress":"first@example.com"}}' >"$HOME/.claude.json"
has "the email of the default account" "$(line "$HOME/plain")" "first@example.com"
mkdir -p "$tmp/second"
printf '{"oauthAccount":{"emailAddress":"second@example.com"}}' >"$tmp/second/.claude.json"
out=$(CLAUDE_CONFIG_DIR=$tmp/second line "$HOME/plain")
has "the email from CLAUDE_CONFIG_DIR" "$out" "second@example.com"
lacks "not the default account under CLAUDE_CONFIG_DIR" "$out" "first@example.com"

echo "# segments"

wt=$HOME/projects/wt-x
same "the branch and the worktree" "$(STATUSLINE_SHOW=branch,worktree line "$wt" "$full")" "(feature/x) [wt wt-x]"
same "the worktree only" "$(STATUSLINE_SHOW=worktree line "$wt" "$full")" "[wt wt-x]"
same "the branch only" "$(STATUSLINE_SHOW=branch line "$wt" "$full")" "(feature/x)"
same "no worktree mark in the main checkout" "$(STATUSLINE_SHOW=worktree line "$repo" "$full")" ""
same "the order of the catalog, not of the list" "$(STATUSLINE_SHOW=wk,ctx line "$wt" "$full")" "ctx 123k/1M (12%) │ wk 21%"
same "an unknown segment shows nothing" "$(STATUSLINE_SHOW=bogus line "$wt" "$full")" ""
same "the model and the effort" "$(STATUSLINE_SHOW=model,effort line "$wt" "$full")" "Opus 5.5 │ effort xhigh"
same "the model id without a display name" "$(STATUSLINE_SHOW=model,effort line "$wt" '"model":{"id":"claude-opus-5-5"}')" "claude-opus-5-5"
same "model and effort are off by default" "$(line "$HOME/plain" "$full" | grep -c 'Opus 5.5')" "0"

# Claude Code on Windows can send C:\... paths. A stand-in for Git Bash's cygpath maps one.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/cygpath" <<EOF
#!/bin/sh
[ "\$2" = 'C:\\Users\\me\\projects\\app' ] && echo "$repo"
EOF
chmod +x "$tmp/bin/cygpath"
# shellcheck disable=SC2088 # the line prints a literal ~, as bash's \w does
same "a Windows path goes through cygpath" "$(PATH=$tmp/bin:$PATH STATUSLINE_SHOW=dir line 'C:\\Users\\me\\projects\\app' | sed 's/.*://')" "~/p/app"

# shellcheck disable=SC2088 # the line prints a literal ~, as bash's \w does
{
  dirs() { STATUSLINE_SHOW=dir line "$1" | sed 's/.*://'; }
  same "a hidden parent keeps its dot and one character" "$(dirs "$HOME/.config/tool")" "~/.c/tool"
  same "the root stays /" "$(dirs /)" "/"
  same "a path outside HOME is shortened too" "$(dirs /usr/local/lib)" "/u/l/lib"
  same "a parent that starts with a non-ASCII character stays whole" "$(dirs "$HOME/проекты/app")" "~/проекты/app"
}

withpr=$full',"pr":{"number":714}'
same "the pull request beside the branch" "$(STATUSLINE_SHOW=branch,pr line "$wt" "$withpr")" "(feature/x #714)"
same "the pull request without the branch" "$(STATUSLINE_SHOW='pr' line "$wt" "$withpr")" "#714"
same "no pull request, no number" "$(STATUSLINE_SHOW=branch,pr line "$wt" "$full")" "(feature/x)"

"${git[@]}" -C "$wt" commit -q --allow-empty -m wt
printf 'a\n' >"$wt/tracked"
"${git[@]}" -C "$wt" add tracked
"${git[@]}" -C "$wt" commit -q -m tracked
same "no * on a clean branch" "$(STATUSLINE_SHOW=branch,dirty line "$wt")" "(feature/x)"
printf 'b\n' >"$wt/untracked"
same "no * for an untracked file" "$(STATUSLINE_SHOW=branch,dirty line "$wt")" "(feature/x)"
printf 'b\n' >>"$wt/tracked"
same "a * for a changed tracked file" "$(STATUSLINE_SHOW=branch,dirty line "$wt")" "(feature/x*)"
same "the * comes before the pull request" "$(STATUSLINE_SHOW=branch,dirty,pr line "$wt" "$withpr")" "(feature/x* #714)"
same "no * when dirty is off" "$(STATUSLINE_SHOW=branch line "$wt")" "(feature/x)"
"${git[@]}" -C "$wt" checkout -q -- tracked
rm "$wt/untracked"

# raw PCT: the line with only the context segment, colors kept.
raw() {
  printf '{"context_window":{"total_input_tokens":1,"context_window_size":10,"used_percentage":%s}}' "$1" \
    | STATUSLINE_SHOW=ctx "$sh" "$here/statusline.sh"
}
esc=$(printf '\033')
has "the context is green below 50%" "$(raw 49.4)" "${esc}[32mctx"
has "the context is yellow from 50%" "$(raw 50)" "${esc}[33mctx"
has "the context is yellow below 80%" "$(raw 79.4)" "${esc}[33mctx"
has "the context is red from 80%" "$(raw 80)" "${esc}[31mctx"

catalog=$("$sh" "$here/statusline.sh" --list)
while read -r name _; do
  # The * only marks the branch, so alone it shows nothing.
  [ "$name" = dirty ] && continue
  out=$(STATUSLINE_SHOW=$name line "$wt" "$withpr")
  case $out in
    "" | *"│"*) bad "the segment $name alone shows one part" "got: '$out'" ;;
    *) ok "the segment $name alone shows one part" ;;
  esac
done <<EOF
$catalog
EOF

echo "# width"

# lines DIR WIDTH: the line for a session in DIR, wrapped at WIDTH, as "visible-width<TAB>text".
# The width counts characters, so awk measures in the C locale after dropping UTF-8 continuation
# bytes, the way the script does.
# No dir here: it holds the host name, and a runner's host name can be wider than the test width.
all=email,model,effort,ctx,5h,wk,clock
lines() {
  STATUSLINE_SHOW=$all STATUSLINE_WIDTH=$2 line "$1" "$full" \
    | LC_ALL=C tr -d '\200-\277' | LC_ALL=C awk '{ print length($0) }'
}
same "no wrapping without a width" "$(lines "$HOME/plain" 0 | wc -l | tr -d ' ')" "1"
same "no wrapping when the line fits" "$(lines "$HOME/plain" 300 | wc -l | tr -d ' ')" "1"
widest=0
for n in $(lines "$HOME/plain" 50); do [ "$n" -gt "$widest" ] && widest=$n; done
if [ "$widest" -le 45 ]; then ok "every wrapped line leaves five columns free"; else bad "every wrapped line leaves five columns free" "a line is $widest wide at 50"; fi
count=$(lines "$HOME/plain" 50 | wc -l | tr -d ' ')
if [ "$count" -gt 1 ]; then ok "a narrow terminal wraps the line"; else bad "a narrow terminal wraps the line" "one line at 50"; fi
out=$(STATUSLINE_SHOW=$all STATUSLINE_WIDTH=50 line "$HOME/plain" "$full")
case $(printf '%s\n' "$out" | sed -n 2p) in
  "│"* | " │"*) bad "a wrapped line does not start with a separator" "line 2 does" ;;
  *) ok "a wrapped line does not start with a separator" ;;
esac
exact=$(lines "$HOME/plain" 0)
same "a line that fits exactly does not wrap" "$(lines "$HOME/plain" $((exact + 5)) | awk 'END { print NR }')" "1"
same "one column less wraps it" "$(lines "$HOME/plain" $((exact + 4)) | awk 'END { print NR }')" "2"
long=$HOME/a-directory-whose-name-is-wider-than-the-whole-terminal
wide=$(STATUSLINE_SHOW=dir,email STATUSLINE_WIDTH=20 line "$long")
same "a segment wider than the terminal takes its own row" "$(printf '%s\n' "$wide" | awk 'END { print NR }')" "2"
has "and stays whole" "$(printf '%s\n' "$wide" | sed -n 1p)" "a-directory-whose-name-is-wider-than-the-whole-terminal"
same "COLUMNS sets the width" "$(STATUSLINE_SHOW=$all COLUMNS=50 line "$HOME/plain" "$full")" "$out"
same "STATUSLINE_WIDTH wins over COLUMNS" "$(STATUSLINE_SHOW=$all COLUMNS=50 STATUSLINE_WIDTH=0 line "$HOME/plain" "$full" | awk 'END { print NR }')" "1"

echo "# install.sh"

# Git Bash on Windows makes a copy for `ln -s`, so there the tests about links are left out.
links=1
ln -s "$here/README.md" "$tmp/link-probe" 2>/dev/null && [ -L "$tmp/link-probe" ] || links=0
[ "$links" -eq 1 ] || echo "(ln -s makes no link here: the tests leave out links)"

# Git Bash on Windows has no time zone database, so there the --tz tests are left out.
tzpart="STATUSLINE_TZ='Europe/Kyiv' "
install_tz() { install --tz Europe/Kyiv; }
if [ ! -d /usr/share/zoneinfo ]; then
  echo "(no /usr/share/zoneinfo: the tests leave out --tz)"
  tzpart=""
  install_tz() { install; }
fi

# The installer asks on a terminal, so the tests give it no terminal.
install() { "$sh" "$here/install.sh" "$@" </dev/null; }
default=$(printf '%s\n' "$catalog" | awk '$2 == "on" { print $1 }' | paste -sd, -)
settings=$HOME/.claude/settings.json
mkdir -p "$HOME/.claude"
printf '{"model":"opus","statusLine":{"type":"command","command":"old"}}\n' >"$settings"

out=$(install_tz 2>&1)
same "the exit status of an install" "$?" "0"
has "the previous statusLine is named" "$out" '"command":"old"'
command=$(jq -r .statusLine.command "$settings")
same "the command runs the clone" "$command" "STATUSLINE_SHOW='$default' ${tzpart}bash '$here/statusline.sh'"
same "the refresh interval" "$(jq .statusLine.refreshInterval "$settings")" "15"
same "other keys are kept" "$(jq -r .model "$settings")" "opus"
if [ -e "$HOME/.claude/statusline.sh" ]; then bad "no link in the configuration directory" "found one"; else ok "no link in the configuration directory"; fi
backups=0
for backup in "$settings".bak.*; do [ -e "$backup" ] && backups=$((backups + 1)); done
same "one backup of settings.json" "$backups" "1"
out=$(printf '{}' | sh -c "$command" | strip)
host=$(hostname)
has "the installed command runs" "$out" "@${host%%.*}:"

has "a second install changes nothing" "$(install_tz 2>&1)" "already has"

before=$(cat "$settings")
install --tz Mars/Olympus >/dev/null 2>&1
same "an unknown time zone is refused" "$?" "1"
install --refresh 0 >/dev/null 2>&1
same "a zero refresh is refused" "$?" "1"
install --show bogus >/dev/null 2>&1
same "an unknown segment is refused" "$?" "1"
install --show '' >/dev/null 2>&1
same "an empty list is refused" "$?" "1"
install --show branch --ask >/dev/null 2>&1
same "--show and --ask together are refused" "$?" "1"
same "a refused install leaves settings.json alone" "$(cat "$settings")" "$before"

install --show worktree,branch >/dev/null 2>&1
command=$(jq -r .statusLine.command "$settings")
has "--show takes names, in any order" "$command" "STATUSLINE_SHOW='branch,worktree'"
[ -n "$tzpart" ] && has "a run without --tz keeps the time zone" "$command" "$tzpart"
# num NAME: the number of a segment in the menu, which is its line in the catalog.
num() { printf '%s\n' "$catalog" | awk -v name="$1" '$1 == name { print NR }'; }
install --show "$(num email),$(num branch)" >/dev/null 2>&1
has "--show takes numbers" "$(jq -r .statusLine.command "$settings")" "STATUSLINE_SHOW='branch,email'"

ask() { "$sh" "$here/install.sh" --ask; }
out=$(printf '%s %s\n' "$(num dir)" "$(num worktree)" | ask 2>&1)
has "the menu marks the current choice" "$out" "[x] $(num branch)) branch"
has "the menu shows the other segments" "$out" "[ ] $(num worktree)) worktree"
has "--ask takes the answer" "$(jq -r .statusLine.command "$settings")" "STATUSLINE_SHOW='dir,worktree'"
has "Enter keeps the current choice" "$(printf '\n' | ask 2>&1)" "already has"
printf 'nope\n' | ask >/dev/null 2>&1
same "an unknown answer is refused" "$?" "1"
has "a run without options keeps the choice" "$(install 2>&1)" "already has"

install --tz local >/dev/null 2>&1
command=$(jq -r .statusLine.command "$settings")
lacks "--tz local drops the time zone" "$command" "STATUSLINE_TZ"
has "--tz local keeps the choice" "$command" "STATUSLINE_SHOW='dir,worktree'"

if [ "$links" -eq 1 ]; then
  mkdir -p "$tmp/dotfiles"
  mv "$settings" "$tmp/dotfiles/settings.json"
  ln -s "$tmp/dotfiles/settings.json" "$settings"
  install --refresh 30 >/dev/null 2>&1
  if [ -L "$settings" ]; then ok "a symlinked settings.json stays a link"; else bad "a symlinked settings.json stays a link" "it became a file"; fi
  same "the refresh interval reaches the linked file" "$(jq .statusLine.refreshInterval "$tmp/dotfiles/settings.json")" "30"
fi

out=$(CLAUDE_CONFIG_DIR=$tmp/third install 2>&1)
same "an install into a new configuration directory" "$?" "0"
same "the command names its configuration directory" "$(jq -r .statusLine.command "$tmp/third/settings.json")" \
  "STATUSLINE_SHOW='$default' CLAUDE_CONFIG_DIR='$tmp/third' bash '$here/statusline.sh'"

printf '{not json' >"$tmp/third/settings.json"
CLAUDE_CONFIG_DIR=$tmp/third install >/dev/null 2>&1
same "a settings.json that is not JSON is refused" "$?" "1"
same "and left alone" "$(cat "$tmp/third/settings.json")" "{not json"

install --uninstall >/dev/null 2>&1
same "uninstall removes the statusLine" "$(jq -c '.statusLine // "none"' "$settings")" '"none"'
same "uninstall keeps other keys" "$(jq -r .model "$settings")" "opus"

# The first versions ran the line through a link in the configuration directory.
[ "$links" -eq 1 ] && ln -s "$here/statusline.sh" "$HOME/.claude/statusline.sh"
jq --arg command "${tzpart}bash '$HOME/.claude/statusline.sh'" \
  '.statusLine = {type: "command", command: $command, refreshInterval: 20}' "$settings" >"$tmp/old.json"
cat "$tmp/old.json" >"$settings"
install >/dev/null 2>&1
same "an old install moves to the clone, keeping its time zone and refresh" \
  "$(jq -c '[.statusLine.command, .statusLine.refreshInterval]' "$settings")" \
  "[\"STATUSLINE_SHOW='$default' ${tzpart}bash '$here/statusline.sh'\",20]"
if [ "$links" -eq 1 ]; then
  if [ -e "$HOME/.claude/statusline.sh" ]; then bad "the old link is removed" "it is still there"; else ok "the old link is removed"; fi
fi

# shellcheck disable=SC2016 # the version of the bash under test, not of this one
printf '\n%s\n' "$("$sh" -c 'echo "bash $BASH_VERSION"')"
if [ "$failures" -gt 0 ]; then
  printf '%s test(s) failed\n' "$failures"
  exit 1
fi
echo "all tests passed"
