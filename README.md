# Status hooks for Claude Code

Know whether Claude Code is **working**, **needs you** or is **done**, without looking at the terminal.

Claude Code can run a command of yours when something happens in a session. These commands are called [hooks](https://code.claude.com/docs/en/hooks). This project has two sets of them:

| Folder | For whom | What it does |
|---|---|---|
| `your-own-light` | Anyone | Writes one word into a file on your computer. Nothing is sent anywhere |
| `ryst-bot` | Owners of a RYST Bot desk robot | The exact script that connects a computer to the robot, here so that you can read it |

## Make your own light

You need Claude Code on a Mac or a Linux computer.

1. Open `~/.claude/settings.json`. If the file isn't there, copy `your-own-light/settings.json` to that place. If you already have settings, add the `hooks` part to yours.
2. Start a new Claude Code session.
3. See it work in a second terminal:

   ```sh
   sh your-own-light/watch.sh
   ```

The file `~/.claude/state` now always holds one of four words:

| Word | When |
|---|---|
| `working` | You sent a message, or Claude just used a tool |
| `needs you` | Claude asks a question, wants a permission, shows you a plan, or stopped because of an error |
| `done` | Claude finished its answer |
| `stopped` | You pressed Esc |

To drive a lamp, a bulb or a small screen, change `show()` in `watch.sh`. It's four lines.

Good to know:

- There's one file for all sessions, so the latest change wins. If you run several sessions, write one file for each, named after the `session_id` that Claude Code hands to every hook.
- After you say yes to a long command, the word stays `needs you` until that command ends, because no hook says that you said yes.
- Older versions of Claude Code show a warning about the `Interrupt` hook. Take that line out if you see it.
- To go back, take the `hooks` part out of your settings again.

More on this, with alerts for Mac, Linux, Windows and your phone: [Claude Code notifications](https://bot.ryst.in/claude-code-notifications).

## The script for RYST Bot

If you have a [RYST Bot](https://bot.ryst.in), your robot page gives you one line to paste. That line runs `ryst-bot/connect.sh`. The server fills in its address, a code that works once and the hooks from `hooks.json`. The copy here can't connect anything by itself.

**What it sends:** one word such as `working`, whether that word is news or only a sign of life, a scrambled session number and the name you gave the computer.

**What it never sends:** your prompts, your code, file names or project names.

**What it keeps on your computer:** the key for your robot, and small notes about each open session, such as the letters of a command that Claude asks you to allow. Only you can read them, they never leave the computer, and the notes go when the session ends.

**What it changes:** only things inside your own `.claude` folder. Your other settings stay, and a copy of them is kept.

Check it yourself. In the folder of this project, this compares the sender on your computer with the one here:

```sh
diff ~/.claude/ryst-bot/send.sh ryst-bot/send.sh
```

No output means they're the same. If you connected the computer a while ago, yours can be an older version. A new line from your robot page brings the latest one. To take everything out again:

```sh
sh ~/.claude/ryst-bot/remove.sh
```

The robot's own program and its server aren't part of this project.

## Test it

```sh
python3 tests/test.py
```

It takes a few seconds and needs Python 3, `curl` and `perl`. It uses a folder of its own and a pretend server on your computer, so your settings stay as they are.

## Questions

Found a mistake or a security problem? Write to [info@ryst.in](mailto:info@ryst.in). For a security problem, please write before you open an issue.

## Licence

MIT, see `LICENSE`. It covers the files here, not the name or the look of RYST Bot.

This is an independent project. It isn't made, sponsored or endorsed by Anthropic. Claude and Claude Code are its trademarks.
