# claude-statusline

This project is a status line for [Claude Code](https://code.claude.com/docs/en/statusline).
The line shows where the session works and which account it uses. It also shows how much of the
context and of the plan limits the session used.

```text
user@host:~/p/app (feature/x #714) │ you@example.com │ ctx 123k/1M (12%) │ 5h 40% ↻23:20 │ wk 21% │ 20:50
```

## What the line shows

| Name | Default | Example | Meaning |
|---|---|---|---|
| `dir` | on | `user@host:~/p/app` | The user, the machine, and the directory of the session. Each parent directory shrinks to its first character, as in the fish shell. |
| `branch` | on | `(feature/x)` | The git branch. When HEAD is detached, the short commit. |
| `dirty` | off | `(feature/x*)` | A `*` after the branch when tracked files changed. It runs `git status` on each redraw, so it is off by default. |
| `pr` | on | `(feature/x #714)` | The number of the pull request of the branch. Claude Code sends it, so it costs nothing. |
| `worktree` | off | `[wt wt-x]` | The name of the git worktree. It shows only in a linked worktree, not in the main checkout. |
| `email` | on | `you@example.com` | The account that the session uses. |
| `model` | off | `Opus 5.5` | The model of the session. |
| `effort` | off | `effort xhigh` | The effort level of the session. |
| `ctx` | on | `ctx 123k/1M (12%)` | The tokens in the context window, the window size, and the percentage used. It is green below 50%, yellow below 80%, and red from 80%. |
| `5h` | on | `5h 40% ↻23:20` | The use of the five-hour limit. After `↻`, the time of the next reset. |
| `wk` | on | `wk 21%` | The use of the seven-day limit. |
| `clock` | on | `20:50` | The current time. |

You choose the segments when you install. The line always shows them in the order of this table.
If Claude Code does not send the data for a segment, the line leaves that segment out. For
example, a model without effort levels shows no `effort` segment.
The limits show only for Claude.ai subscription plans.

If the segments do not fit the width of the terminal, the line continues on the next row. It
breaks only between segments, and it keeps five columns free at the right edge:

```text
user@host:~/p/app (feature/x #714)
you@example.com │ Opus 5.5 │ effort xhigh
ctx 123k/1M (12%) │ 5h 40% ↻23:20 │ wk 21% │ 20:50
```

Claude Code gives the width to the script in `COLUMNS`. To use another width, set
`STATUSLINE_WIDTH` in the command. `STATUSLINE_WIDTH=0` keeps everything on one row.

## Requirements

- Claude Code
- bash 3.2 or later. The `/bin/bash` of macOS is enough.
- git 2.15 or later. The `worktree` segment needs git 2.31 or later.
- [jq](https://jqlang.org)

## Install

1. Clone the repository. Any directory is good. Do not move or delete the clone after you install,
   because the line runs from it. If you move it, run the installer again from the new place.

   ```sh
   git clone https://github.com/dima-dmytruk23/claude-statusline.git ~/.claude-statusline
   ```

2. Run the installer. Use `--tz` to show the times in your time zone.

   ```sh
   ~/.claude-statusline/install.sh --tz Europe/Kyiv
   ```

   On a terminal, the installer shows the segments and asks which ones to show:

   ```text
   Choose what the status line shows. [x] marks the current choice.
     [x] 1) dir       user@host:~/projects/app
     [x] 2) branch    (main)
     [ ] 3) worktree  [wt wt-x]
     ...
   Type numbers or names, separated by spaces. Press Enter to keep [x]: 2 3
   ```

   To choose without the menu, for example in a script, use `--show`:

   ```sh
   ~/.claude-statusline/install.sh --show branch,worktree,ctx,clock
   ```

3. Start a new Claude Code session.

The installer changes only one file, `~/.claude/settings.json`:

- It sets the `statusLine` key. The command in that key runs `statusline.sh` from the clone.
  It keeps all other keys.
- Before it changes `settings.json`, it writes a copy to `settings.json.bak.<timestamp>`.
- If `settings.json` already has a `statusLine`, the installer prints it before it replaces it.

You can run the installer again. Without options, it keeps the segments, the time zone, and the
refresh interval that it set before. If nothing changed, it changes nothing. To change only the
segments, run it again on a terminal and answer the menu.

### Options

| Option | Default | Meaning |
|---|---|---|
| `--show LIST` | the segments marked on | The segments to show, as names or numbers, separated by commas. On a terminal without `--show`, the installer asks. |
| `--ask` | | Ask which segments to show, also when the input is not a terminal. |
| `--tz ZONE` | the time zone of the machine | The time zone of the clock and of the reset time, for example `Europe/Kyiv`. Use `local` to go back to the time zone of the machine. |
| `--refresh SECONDS` | `15` | Redraw the line every SECONDS. If there is no refresh, the clock moves only on events from Claude Code. |
| `--uninstall` | | Remove the `statusLine` key that the installer set. |

## Windows

On Windows, use [WSL](https://learn.microsoft.com/windows/wsl/) or Git Bash.

In WSL, install and use the line as on Linux.

Without WSL, Claude Code runs the status line through Git Bash when Git for Windows is installed.
Without Git for Windows, it runs the command through PowerShell, and this line cannot run.
To use the line without WSL, do these steps:

1. Install [Git for Windows](https://git-scm.com/download/win).
2. Install jq, for example with `winget install jqlang.jq`.
3. In Git Bash, clone the repository and run the installer.

Git Bash has no time zone database, so the installer refuses `--tz` there. The line then shows
the time that `date` in Git Bash shows. The tests run on Windows in CI, under Git Bash.

## Update

```sh
git -C ~/.claude-statusline pull
```

The command runs the script from the clone, so the next refresh uses the new version.

## More than one account

Claude Code keeps each configuration in its own directory. The default directory is `~/.claude`.
If you use a second account with `CLAUDE_CONFIG_DIR`, install the line into that directory too:

```sh
CLAUDE_CONFIG_DIR=~/.claude-work ~/.claude-statusline/install.sh --tz Europe/Kyiv
```

The installer writes `CLAUDE_CONFIG_DIR` into the command. Each session then shows the email of its
own account.

## Uninstall

```sh
~/.claude-statusline/install.sh --uninstall
```

After that, you can delete the clone.

## How the line finds the email

Claude Code does not send the account to the status line. The script reads
`oauthAccount.emailAddress` from Claude Code's global configuration file. If `CLAUDE_CONFIG_DIR`
is set, that file is `$CLAUDE_CONFIG_DIR/.claude.json`. If not, the file is `~/.claude.json`.
If nobody logged in with an account, the line shows no email.

## Limits

- Claude Code runs the status line only in a trusted workspace. Until you accept the trust dialog
  for a folder, the line in that folder stays blank.
- If a session uses an API key (`ANTHROPIC_API_KEY`) instead of an account login, the line can show
  the email of the last account login on that machine.
- The line shows the directory of the session. If Claude changes the directory only inside a Bash
  command, the branch does not change.
- Subagents do not get a status line of their own.
- The line works only in Claude Code. Other coding agents do not read Claude Code's settings, and
  they do not send this data.
- A Claude Code plugin cannot set a status line. For that reason, this project is a script and an
  installer, not a plugin.

## Test

```sh
./test.sh
```

The tests run in a temporary `HOME`. They do not change your own configuration. To test with the
bash of macOS, run `STATUSLINE_BASH=/bin/bash /bin/bash test.sh`.

## Alternatives

[ccstatusline](https://github.com/sirmalloc/ccstatusline) has many more widgets, colors, themes,
and a configuration interface in the terminal. It runs on Node.js or Bun. This project is smaller:
it needs only bash, git, and jq, and one run of the line takes tens of milliseconds.

## License

[MIT](LICENSE)
