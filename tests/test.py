"""Runs both sets of hooks in a folder of its own, against a pretend server on this computer."""
import hashlib, http.server, json, os, shutil, subprocess, sys, tempfile, threading, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); read = lambda p: open(p, encoding="utf-8").read()
got, failed = [], 0
def ok(what, a, b=True):
    global failed; good = a == b; failed += not good; print("ok  " if good else "FAIL", what, "" if good else f"\n     got  {a}\n     want {b}")

class Server(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"]))); got.append((self.path, self.headers.get("Authorization"), body))
        claim = self.path == "/v1/claim"; answer = b'{"key":"test_key","label":"My laptop"}' if claim and body == {"code": "ONCE"} else b"{}"
        self.send_response(200 if claim else 204); self.send_header("Content-Length", str(len(answer) if claim else 0)); self.end_headers()
        if claim: self.wfile.write(answer)
    def log_message(self, *a): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server); threading.Thread(target=server.serve_forever, daemon=True).start()
address = f"http://127.0.0.1:{server.server_port}"

home = tempfile.mkdtemp(); claude = home + "/.claude"; os.mkdir(claude); os.mkdir(home + "/bin")
with open(home + "/bin/claude", "w") as f: f.write("#!/bin/sh\necho 2.1.358\n")
os.chmod(home + "/bin/claude", 0o755)
env = {"HOME": home, "PATH": home + "/bin:" + os.environ["PATH"], "RYST_BOT_TEST_SECONDS": "0"}
sh = lambda script, stdin="", **k: subprocess.run(["sh", "-c", script], input=stdin, text=True, capture_output=True, env={**env, **k}, timeout=30)
def hooks_of(settings, event, tool=""):
    return [h["command"] for g in settings["hooks"].get(event, []) if tool in g.get("matcher", tool).split("|") for h in g["hooks"]]
try:
    # ----- your own light
    mine = json.loads(read(ROOT + "/your-own-light/settings.json"))
    for event, tool, word in (("UserPromptSubmit", "", "working"), ("PreToolUse", "AskUserQuestion", "needs you"), ("PostToolUse", "Bash", "working"), ("PostToolUseFailure", "Bash", "working"),
                              ("PermissionRequest", "Bash", "needs you"), ("PermissionRequest", "ExitPlanMode", "needs you"), ("Stop", "", "done"), ("StopFailure", "", "needs you"), ("Interrupt", "", "stopped")):
        for c in hooks_of(mine, event, tool): sh(c)
        ok(f"own light: {event} {tool}".rstrip(), read(claude + "/state").strip(), word)
    ok("own light: other tools don't ask for you", hooks_of(mine, "PreToolUse", "Bash"), [])

    # ----- the script for the robot
    before = {"model": "opus", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "echo mine"}]}]}}
    with open(claude + "/settings.json", "w") as f: json.dump(before, f)
    text = read(ROOT + "/ryst-bot/connect.sh").replace("@ADDRESS@", address).replace("@HOOKS@", read(ROOT + "/ryst-bot/hooks.json"))
    r = sh(text.replace("@CODE@", "USED")); ok("a used code changes nothing", (r.returncode, json.loads(read(claude + "/settings.json")) == before, os.path.exists(claude + "/ryst-bot")), (1, True, False))
    r = sh(text.replace("@CODE@", "ONCE")); ok("connects", (r.returncode, 'Connected as "My laptop"' in r.stdout), (0, True)); time.sleep(1.5)
    now = json.loads(read(claude + "/settings.json"))
    ok("your own settings and hooks stay", (now["model"], "echo mine" in hooks_of(now, "Stop")), ("opus", True)); ok("a copy is kept", json.loads(read(claude + "/settings.json.before-ryst-bot")), before)
    ok("the sender is the one shown here", read(claude + "/ryst-bot/send.sh"), read(ROOT + "/ryst-bot/send.sh")); ok("only you can read the key", oct(os.stat(claude + "/ryst-bot/settings").st_mode)[-3:], "600")

    # Claude Code hands all of this to a hook. Only the scrambled number may leave the computer
    secret = {"session_id": "abc-123", "transcript_path": "/home/me/secret.jsonl", "cwd": "/home/me/secret-project"}
    scrambled = hashlib.sha256(b"abc-123").hexdigest()[:16]
    def happens(event, tool="", **more):
        data = json.dumps({**secret, "hook_event_name": event, **({"tool_name": tool} if tool else {}), **more}, separators=(",", ":"))
        for c in hooks_of(now, event, tool):
            if "ryst-bot" in c:
                r = sh(c, data); ok(f"robot: {event} stays silent", (r.returncode, r.stdout, r.stderr), (0, "", "")) if (r.returncode, r.stdout, r.stderr) != (0, "", "") else None
    def arrives(what, word, seconds=6):
        end = time.time() + seconds
        while time.time() < end and not (got and got[-1][2].get("event") == word): time.sleep(.05)
        ok("robot: " + what, got[-1] if got else None, ("/v1/event", "Bearer test_key", {"session": scrambled, "where": "My laptop", "event": word, "still": 0}))
    got.clear(); command = {"tool_input": {"command": "cat secret.py"}}
    happens("UserPromptSubmit", prompt='my secret "session_id":"no"'); arrives("you send a message", "working")
    happens("PreToolUse", "Bash", **command); happens("PermissionRequest", "Bash", **command); arrives("Claude wants a permission", "waiting")
    happens("PostToolUse", "Bash", **command, tool_response={"stdout": "secret"}); arrives("you said yes and it ran", "working")
    happens("PreToolUse", "AskUserQuestion", tool_input={"questions": ["secret?"]}); arrives("Claude asks you something", "waiting")
    happens("PostToolUse", "AskUserQuestion", tool_input={"questions": ["secret?"]}); arrives("you answered", "working")
    happens("Stop", last_assistant_message="secret"); arrives("Claude is done", "done")
    happens("UserPromptSubmit", prompt="secret"); arrives("you go on", "working"); happens("StopFailure", error="secret"); arrives("an error ends the answer", "waiting")
    happens("UserPromptSubmit", prompt="secret"); arrives("you try again", "working"); happens("Interrupt"); arrives("you press Esc", "stopped")
    ok("robot: nothing of yours was sent", ["secret" in json.dumps(x) or set(x[2]) != {"session", "where", "event", "still"} for x in got], [False] * len(got))
    keep = read(claude + "/ryst-bot/settings"); before_down = len(got)
    with open(claude + "/ryst-bot/settings", "w") as f: f.write(keep.replace(address, "http://127.0.0.1:9"))
    t = time.time(); happens("UserPromptSubmit", prompt="secret"); ok("robot: doesn't hold Claude Code up without a connection", (time.time() - t < 2, len(got)), (True, before_down))
    with open(claude + "/ryst-bot/settings", "w") as f: f.write(keep)
    arrives("the news arrives once the connection is back", "working", 15); happens("SessionEnd"); arrives("the session ends", "end"); time.sleep(.5)
    ok("robot: its notes are gone after the session", [x for x in os.listdir(claude + "/ryst-bot") if x.startswith("s-")], [])
    r = sh('sh "$HOME/.claude/ryst-bot/remove.sh"'); ok("takes only its own things out", (r.returncode, json.loads(read(claude + "/settings.json")), os.path.exists(claude + "/ryst-bot")), (0, before, False))
finally:
    server.shutdown(); shutil.rmtree(home)
print("ALL PASS" if not failed else f"{failed} FAILED"); sys.exit(bool(failed))
