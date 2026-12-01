# claude-statusline

This project is a status line for [Claude Code](https://code.claude.com/docs/en/statusline).
The line shows where the session works and which account it uses. It also shows how much of the
context and of the plan limits the session used.

```text
user@host:~/projects/app (feature/x) [wt wt-x] │ you@example.com │ ctx 123k/1M (12%) │ 5h 40% ↻23:20 │ wk 21% │ 20:50
```

## What the line shows

| Segment | Meaning |
|---|---|
| `user@host:~/projects/app` | The user, the machine, and the directory of the session. |
| `(feature/x)` | The git branch. When HEAD is detached, the short commit. |
| `[wt wt-x]` | The name of the git worktree. It shows only in a linked worktree, not in the main checkout. |
| `you@example.com` | The account that the session uses. |
| `ctx 123k/1M (12%)` | The tokens in the context window, the window size, and the percentage used. |
| `5h 40% ↻23:20` | The use of the five-hour limit. After `↻`, the time of the next reset. |
| `wk 21%` | The use of the seven-day limit. |
| `20:50` | The current time. |

If Claude Code does not send the data for a segment, the line leaves that segment out.
The limits show only for Claude.ai subscription plans.

## Requirements

- Claude Code
- bash 3.2 or later. The `/bin/bash` of macOS is enough.
- git 2.31 or later
- [jq](https://jqlang.org)

## Install

1. Clone the repository. Any directory is good. Do not move or delete the clone after you install,
   because the line runs from it.

   ```sh
   git clone https://github.com/dima-dmytruk23/claude-statusline.git ~/.claude-statusline
   ```

2. Run the installer. Use `--tz` to show the times in your time zone.

   ```sh
   ~/.claude-statusline/install.sh --tz Europe/Kyiv
   ```

3. Start a new Claude Code session.

The installer changes only your user configuration in `~/.claude`:

- It links `~/.claude/statusline.sh` to `statusline.sh` in the clone.
- It sets the `statusLine` key in `~/.claude/settings.json`. It keeps all other keys.
- Before it changes `settings.json`, it writes a copy to `settings.json.bak.<timestamp>`.
- If `settings.json` already has a `statusLine`, the installer prints it before it replaces it.

You can run the installer again. If nothing changed, it changes nothing.

### Options

| Option | Default | Meaning |
|---|---|---|
| `--tz ZONE` | the time zone of the machine | The time zone of the clock and of the reset time, for example `Europe/Kyiv`. |
| `--refresh SECONDS` | `15` | Redraw the line every SECONDS. If there is no refresh, the clock moves only on events from Claude Code. |
| `--uninstall` | | Remove the `statusLine` key and the link that the installer made. |

## Update

```sh
git -C ~/.claude-statusline pull
```

The link points at the clone, so the next refresh uses the new version.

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

- If a session uses an API key (`ANTHROPIC_API_KEY`) instead of an account login, the line can show
  the email of the last account login on that machine.
- The line shows the directory of the session. If Claude changes the directory only inside a Bash
  command, the branch and the worktree do not change.
- Subagents do not get a status line of their own.
- A Claude Code plugin cannot set a status line. For that reason, this project is a script and an
  installer, not a plugin.

## Test

```sh
./test.sh
```

The tests run in a temporary `HOME`. They do not change your own configuration. To test with the
bash of macOS, run `STATUSLINE_BASH=/bin/bash /bin/bash test.sh`.

## License

[MIT](LICENSE)
