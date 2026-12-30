#!/bin/sh
# Connects this computer's Claude Code to your RYST Bot.
#
# You got this line from your own robot page. The code in it works once, for
# 20 minutes. What it changes, all inside your own .claude folder:
#   ~/.claude/ryst-bot/       a small sender and its key (only you can read them)
#   ~/.claude/settings.json   adds "hooks" that run the sender. Your other
#                             settings stay, and a copy is kept beside it.
# What the sender sends: one word such as "working", a scrambled session number
# and the name you picked for this computer. Never your prompts, code, file
# names or project names.
#
# To take it out again:  sh ~/.claude/ryst-bot/remove.sh

main() {
set -e
umask 077
address='@ADDRESS@'
code='@CODE@'
home="$HOME/.claude"
folder="$home/ryst-bot"
file="$home/settings.json"

say() { printf '%s\n' "$1"; }
stop() { say ""; say "Not connected: $1"; exit 1; }

command -v curl >/dev/null 2>&1 || stop "this computer has no curl. Nothing was changed."
perl -MJSON::PP -e1 2>/dev/null || stop "this computer has no perl, which this needs. Nothing was changed."
[ -d "$home" ] || command -v claude >/dev/null 2>&1 || stop "I can't find Claude Code here. Open it once on this computer, then paste the line again."
if [ -s "$file" ]; then
  perl -MJSON::PP -e 'local $/; open(my $f, "<:raw", $ARGV[0]) or exit 1; my $s = eval { decode_json(<$f>) }; exit(ref $s eq "HASH" ? 0 : 1)' "$file" ||
    stop "your Claude Code settings file has a mistake in it, so I left it alone."
fi

say "Connecting this computer to your robot."
got=$(printf '{"code":"%s"}' "$code" | curl -q -sS --connect-timeout 10 --max-time 20 -H 'Content-Type: application/json' --data-binary @- "$address/v1/claim") ||
  stop "no answer from $address. Check your internet, then paste the line again."
key=$(printf '%s' "$got" | sed -n 's/.*"key":"\([A-Za-z0-9_-]*\)".*/\1/p')
label=$(printf '%s' "$got" | sed -n 's/.*"label":"\([A-Za-z0-9 _-]*\)".*/\1/p')
[ -n "$key" ] || stop "that code has run out. Get a new line from your robot page."

mkdir -p "$folder"
printf 'ADDRESS=%s\nLABEL=%s\nKEY=%s\n' "$address" "$label" "$key" > "$folder/settings"

cat > "$folder/send.new" <<'SENDER'
#!/bin/sh
# Tells your RYST Bot what a Claude Code session is doing. Claude Code runs this
# by itself. It sends one word, a scrambled session number and the name below.
# It never sends your prompts, code, file names or project names, and it stays
# silent. Until a session ends it keeps small notes about it in this folder, such
# as the letters of a command that Claude is asking you to allow. Only you can read
# them, and they never leave this computer.
what=$1
folder="${RYST_BOT_HOME:-$HOME/.claude/ryst-bot}"
umask 077
LC_ALL=C; export LC_ALL
exec 2>/dev/null   # never a word into your terminal

settings() {
  ADDRESS= LABEL= KEY= OLD=
  [ -r "$folder/settings" ] || return 1
  while IFS='=' read -r name value || [ -n "$name" ]; do
    case $name in ADDRESS) ADDRESS=$value ;; LABEL) LABEL=$value ;; KEY) KEY=$value ;; OLD) OLD=$value ;; esac
  done < "$folder/settings"
  [ -n "$ADDRESS" ]
}

send() {  # word, and 1 when it's only a sign of life. The key goes in through a pipe, so other programs can't see it
  { printf 'header = "Authorization: Bearer %s"\n' "$KEY"
    printf 'url = "%s/v1/event"\n' "$ADDRESS"
    printf 'data = "{\\"session\\":\\"%s\\",\\"where\\":\\"%s\\",\\"event\\":\\"%s\\",\\"still\\":%s}"\n' "$hash" "${LABEL:-Computer}" "$1" "${2:-0}"
  } | curl -q -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' --connect-timeout 5 --max-time 10 -K - 2>/dev/null
}

scramble() { hash=$(printf '%s' "$1" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-16); }

lock() {  # one at a time. A lock that was left behind is taken after two seconds
  tries=0 odd=0
  until mkdir "$dir/lock" 2>/dev/null; do
    [ -d "$dir" ] || return 1
    [ -d "$dir/lock" ] || { odd=$((odd + 1)); [ $odd -gt 3 ] && return 1; }  # nobody has it, and still no luck: the disk is full
    tries=$((tries + 1)); [ $tries -gt 40 ] && return 0
    sleep 0.05
  done
}
unlock() { rmdir "$dir/lock" 2>/dev/null; }

asks() { for a in "$dir"/ask.*; do [ -e "$a" ] && return 0; done; return 1; }
main() { read -r is < "$dir/main" 2>/dev/null || is=; }

tell() {  # works out the word for the whole session, and puts it in the line when it's news. $1 = 1: it's news anyway
  main
  if asks; then new=waiting
  else case $is in working|helpers|maybe|perhaps) new=working ;; done) new=done ;; *) new=stopped ;; esac; fi
  old=; read -r old < "$dir/word" 2>/dev/null
  if [ "$new" != "$old" ] || [ "$1" = 1 ]; then echo "$new" > "$dir/word"; echo "$new" >> "$dir/out"; return 0; fi
  return 1
}

# ----- the watcher: one small helper for each session, only while Claude works or waits for you.
# It sends the news in order, tries again when the internet is away, notices when Claude is gone, and
# notices that you said yes to a command that then runs for long. Claude Code itself reports none of these.

approved() {  # is a command that Claude asked about running now?
  for a in "$dir"/ask.*; do
    [ -e "$a" ] || return 1
    { read -r tool; read -r want; } < "$a"
    [ "$tool" = Bash ] && [ -n "$want" ] || continue
    # (the command goes to awk where other people on this computer can't see it)
    count=$(ps -axww -o ppid=,command= | awk -v p="$claude" '$1 == p' | tr -cd 'A-Za-z0-9\n' | WANT="eval$want" awk 'index($0, ENVIRON["WANT"]) { n++ } END { print n + 0 }')
    was="$dir/was.${a##*/ask.}"; before=; read -r before < "$was" || { echo "$count" > "$was"; continue; }  # the same one may have been running already
    if [ "$count" -gt "$before" ]; then rm -f "$a"; asker=${a##*/ask.}; asker=${asker%%.*}; return 0; fi
  done
  return 1
}

watch() {
  trap '' HUP
  trap 'poked=1' USR1
  echo $$ > "$dir/ready"   # from here on it can be woken. Before that it looks by itself
  scramble "$session"
  lock && unlock           # whoever started it has written its number down by now
  soon=110 quiet=0 since=110 wait=2 left= poked= nap=   # the first sign of life comes after ten seconds, then every two minutes
  while settings && [ -d "$dir" ]; do
    read -r mine < "$dir/watcher" 2>/dev/null; [ "$mine" = $$ ] || exit 0
    poked=
    lock || exit 0
    if [ -s "$dir/out" ]; then
      if [ -n "$left" ]; then left=$(tail -n 1 "$dir/out"); else left=$(cat "$dir/out"); fi  # after a break only the newest counts
      rm -f "$dir/out"; quiet=0
    fi
    unlock
    while [ -n "$left" ]; do
      word=${left%%
*}
      case $(send "$word") in
        2*|400|413) wait=2 since=$soon; case $left in *"
"*) left=${left#*
} ;; *) left= ;; esac
          [ "$word" = end ] && [ ! -s "$dir/out" ] && { rm -rf "$dir"; exit 0; } ;;
        401) rm -rf "$dir"; exit 0 ;;  # you removed this computer on the robot's page
        *) left=${left##*
}; break ;;
      esac
    done
    claude=; read -r claude < "$dir/claude" 2>/dev/null
    if [ -n "$left" ]; then  # no way through. Once more soon, or at once when there is something newer
      [ "$left" = end ] || [ -z "$claude" ] || kill -0 "$claude" 2>/dev/null || { left=end; quiet=0; }
      [ $quiet -gt 43200 ] && { rm -rf "$dir"; exit 0; }
      [ "$left" = end ] && [ $quiet -gt 1800 ] && { rm -rf "$dir"; exit 0; }  # the session is over: half an hour of trying is enough
      pause=$wait; wait=$((wait * 2)); [ $wait -gt 30 ] && wait=30
    else
      [ -e "$dir/alive" ] && { rm -f "$dir/alive"; quiet=0; }
      yes=; read -r word < "$dir/word" 2>/dev/null || word=
      [ "$word" = waiting ] && [ -n "$claude" ] && approved && yes=1
      lock || exit 0
      if [ -n "$yes" ]; then
        main; [ "$asker" = main ] && echo working > "$dir/main" || { [ "$is" = working ] || echo helpers > "$dir/main"; }
        tell
      fi
      if [ ! -s "$dir/out" ]; then
        read -r word < "$dir/word" 2>/dev/null || word=
        case $word in working|waiting) ;; *) rm -f "$dir/watcher"; unlock; exit 0 ;; esac
        if [ -z "$claude" ] || [ -n "$OLD" ]; then rm -f "$dir/watcher"; unlock; exit 0; fi
        if ! kill -0 "$claude" 2>/dev/null; then echo end > "$dir/out"; unlock; continue; fi
        if [ "$word" = working ]; then
          main; if [ $quiet -ge 90 ]; then case $is in maybe) echo done > "$dir/main"; tell ;; perhaps) echo idle > "$dir/main"; tell ;; esac; fi
          [ $quiet -gt 7200 ] && { rm -f "$dir/watcher"; unlock; exit 0; }  # two hours without a sign from Claude: the page will say so
        fi
        [ $quiet -gt 43200 ] && { rm -f "$dir/watcher"; unlock; exit 0; }  # and half a day when it waits for you
      fi
      [ -s "$dir/out" ] && { unlock; continue; }
      unlock
      if [ $since -ge 120 ]; then since=0 soon=0; send "$word" 1 >/dev/null; fi
      pause=2
    fi
    sleep $pause & nap=$!
    [ -n "$poked" ] || [ -s "$dir/out" ] || wait $nap
    kill $nap 2>/dev/null
    quiet=$((quiet + pause)) since=$((since + pause))
  done
}

poke() {  # wakes the watcher, or starts one
  mine=; read -r mine < "$dir/watcher" 2>/dev/null
  if [ -n "$mine" ]; then case $(ps -o command= -p "$mine") in *send.sh*)  # really ours, and not a stranger with an old number
    woken=; read -r woken < "$dir/ready"; [ "$woken" = "$mine" ] && kill -USR1 "$mine"
    return ;;
  esac; fi
  sh "$0" watch "$session" </dev/null >/dev/null 2>&1 &
  echo $! > "$dir/watcher"
}

if [ "$what" = watch ]; then session=$2 dir="$folder/s-$2"; sleep 0.02; watch; exit 0; fi
if [ "$what" = test ]; then
  settings || exit 1; scramble test
  [ "$(send waiting)" = 204 ] || exit 1; sleep "${RYST_BOT_TEST_SECONDS:-6}"; send end >/dev/null; exit 0
fi

# ----- a hook. Claude waits for this part, so that everything stays in order. It takes a few thousandths of a second
# Whatever goes wrong in here, such as a full disk, it says "fine": another answer could stop what Claude is doing
trap 'exit 0' EXIT
if [ "$what" = done ]; then input=$(cat 2>/dev/null); else input=$(head -c 6000 2>/dev/null; cat >/dev/null 2>&1); fi
[ -r "$folder/settings" ] || exit 0
word() {  # the word that belongs to a name. Inside your own text the quote marks have a \ in front, so this can't pick that up
  got=
  case $2 in *"\"$1\""*) got=${2#*"\"$1\""}; got=${got#*\"}; got=${got%%\"*} ;; esac
  case $got in *[!A-Za-z0-9_.-]*) got= ;; esac
}
[ "$what" = start ] && case $input in *'"tool_name":"AskUserQuestion","tool_input"'*|*'"tool_name":"ExitPlanMode","tool_input"'*) what=ask ;; esac  # these two always wait for you
top=${input%%'"hook_event_name"'*}
word session_id "$top"; [ -n "$got" ] || word session_id "$input"; session=$got
[ -n "$session" ] || exit 0
word agent_id "$top"; who=${got:-main}
dir="$folder/s-$session"

# The usual case, a tool that is done while Claude works and asks nothing: no news
if [ -d "$dir" ]; then case $what in tool|start|batch) main
  if { [ "$is" = working ] || { [ "$is" = helpers ] && [ $who != main ]; }; } && [ ! -e "$dir/queued" ] && ! asks; then echo 1 > "$dir/alive"; exit 0; fi ;; esac
fi
[ "$what" = end ] && [ ! -d "$dir" ] && exit 0
case $what in start|tool|ask) rest=${input#*'"hook_event_name"'}; word tool_name "$rest"; tool=${got:-other}
  given=; case $rest in *'"tool_input"'*) given=${rest#*'"tool_input"'}; given=${given%%,\"permission_suggestions\"*}; given=${given%%,\"tool_response\"*}
    given=${given%%,\"tool_use_id\"*}; given=${given%\}}; given=${given%\}}; given=$(printf '%s' "$given" | tr '\n' ' ' | cut -c1-600) ;; esac ;;
esac
if [ ! -d "$dir" ]; then
  mkdir -p "$dir" 2>/dev/null; [ "$what" = open ] || echo idle > "$dir/main"
  find "$folder" -name 's-*' -prune -mtime +2 ! -name "s-$session" -exec rm -rf {} + 2>/dev/null
fi
case $what in open|prompt) new=1 ;; *) [ -s "$dir/claude" ] || new=1 ;; esac
if [ "$new" = 1 ]; then  # which program is Claude? The first one above us that isn't a shell
  p=$PPID
  for i in 1 2 3 4 5; do
    set -- $(ps -o ppid=,comm= -p "$p" 2>/dev/null); [ -n "$2" ] || { p=; break; }
    case ${2##*/} in sh|-sh|bash|-bash|zsh|-zsh|dash|ksh|fish) p=$1 ;; *) break ;; esac
  done
  echo "$p" > "$dir/claude"
fi

lock || exit 0
main; news=
be() { is=$1; echo "$1" > "$dir/main"; }
over() { for a in "$@"; do rm -f "$dir/ask.$a".*; done; }  # these questions are answered
goes_on() { if [ $who = main ]; then be working; else case $is in working|maybe|perhaps) ;; *) be helpers ;; esac; fi; }
over_all() { rm -f "$dir"/ask.*; }
number() { key=$(printf '%s' "$tool $given" | cksum | tr -d ' \t'); }  # what it asks, as a number
case $what in
  open) over_all; rm -f "$dir/queued"; be idle; echo open >> "$dir/out"; echo stopped > "$dir/word"; poke; unlock; exit 0 ;;
  prompt)  # while Claude still works, it waits in line and is taken up later
    # (what a helper reports is taken up at once)
    case $is in working|maybe|perhaps) case $input in *'"prompt":"<task-notification'*) ;; *) echo 1 > "$dir/queued" ;; esac ;; esac
    over main note elicit; be working ;;
  start) goes_on ;;
  ask)
    number
    if [ ! -e "$dir/ask.$who.$key" ]; then
      want=; [ "$tool" = Bash ] && want=$(printf '%s' "$given" | sed -E 's/^[^"]*"command" *: *"(([^"\\]|\\.)*).*/\1/; s/\\n.*//; s/\\u.*//; s/\\[a-z]/ /g; s/[^A-Za-z0-9]//g' | cut -c1-500)
      printf '%s\n%s\n' "$tool" "$want" > "$dir/ask.$who.$key"; rm -f "$dir/was.$who.$key"; news=1; fi
    over note ;;
  tool)
    if asks; then number; rm -f "$dir/ask.$who.$key"
      case $tool in AskUserQuestion|ExitPlanMode) for a in "$dir/ask.$who".*; do read -r t < "$a"; [ "$t" = "$tool" ] && rm -f "$a"; done ;; esac  # the answer is in it now
    fi
    over note
    goes_on ;;
  batch) over $who note; [ $who = main ] && { rm -f "$dir/queued"; be working; } ;;
  helper) [ $who = main ] || over $who ;;  # one of its helpers has ended
  note) if ! asks; then echo note > "$dir/ask.note.1"; news=1; fi ;;
  elicit) [ -e "$dir/ask.elicit.1" ] || { echo note > "$dir/ask.elicit.1"; news=1; } ;;
  answered) over elicit ;;
  done)
    over main note elicit; be done; news=1
    case $(printf '%s' "$input" | tr -d ' \n') in  # Claude has paused, but helpers it started are still at work
      *'"background_tasks":['*'"type":"subagent"'*|*'"background_tasks":['*'"type":"workflow"'*) be helpers; news= ;;
    esac
    if [ -e "$dir/queued" ]; then rm -f "$dir/queued"; be maybe; news=; fi ;;  # it goes on with what you typed meanwhile
  failed) over main note elicit; rm -f "$dir/queued"; be idle; echo note > "$dir/ask.main.failed"; news=1 ;;
  stopped) over main note elicit; be idle; [ -e "$dir/queued" ] && { rm -f "$dir/queued"; be perhaps; } ;;
  rest)  # it has been still for a minute, and no helper is at work
    [ -e "$dir/ask.main.failed" ] || over_all
    case $is in working|helpers|maybe) be done; news=1 ;; perhaps) be idle ;; esac ;;
  compact) [ $who = main ] && be working ;;
  compacted) [ $who = main ] && { be done; news=1; } ;;
  end) echo end >> "$dir/out"; echo end > "$dir/word"; poke; unlock; exit 0 ;;
esac
tell $news && poke
unlock
exit 0
SENDER
chmod 700 "$folder/send.new"
mv -f "$folder/send.new" "$folder/send.sh"   # an earlier one may be running
rm -f "$folder"/last-*

cat > "$folder/hooks.json" <<'HOOKS'
@HOOKS@
HOOKS

cat > "$folder/hooks.pl" <<'PERL'
# Puts our hooks into Claude Code's settings, or takes only ours out again.
use strict; use JSON::PP;
my ($file, $ours) = @ARGV;
sub load { open(my $f, "<:raw", $_[0]) or die "$_[0]: $!\n"; local $/; my $t = <$f>; $t = "{}" if $t !~ /\S/; return decode_json($t) }
my $s = load($file);
my $h = $s->{hooks} || {};
for my $e (keys %$h) {
  next if ref $h->{$e} ne "ARRAY";
  my @keep;
  for my $g (@{$h->{$e}}) {
    my @was = @{$g->{hooks} || []};
    my @left = grep { ($_->{command} || "") !~ m{/ryst-bot/send\.sh} } @was;
    next if @was && !@left;
    $g->{hooks} = \@left if @was;
    push @keep, $g;
  }
  if (@keep) { $h->{$e} = \@keep } else { delete $h->{$e} }
}
if ($ours) { my $o = load($ours)->{hooks}; if ($ENV{OLD}) { delete $o->{$_} for qw(Interrupt PostToolBatch Elicitation ElicitationResult PreCompact PostCompact), $ENV{OLD} > 1 ? "StopFailure" : () } push @{$h->{$_}}, @{$o->{$_}} for keys %$o }
if (%$h) { $s->{hooks} = $h } else { delete $s->{hooks} }
open(my $f, ">:raw", "$file.new") or die "$!\n";
print $f JSON::PP->new->utf8->pretty->canonical->encode($s); close $f or die "$!\n";
PERL

cat > "$folder/remove.sh" <<'REMOVE'
#!/bin/sh
# Takes everything of the robot out of this computer again.
set -e
umask 077
folder="$HOME/.claude/ryst-bot"; file="$HOME/.claude/settings.json"
if [ -f "$file" ]; then perl "$folder/hooks.pl" "$file" ""; cat "$file.new" > "$file"; rm -f "$file.new"; fi
rm -rf "$folder"/s-*
rm -f "$folder"/settings "$folder"/send.sh "$folder"/hooks.json "$folder"/hooks.pl "$folder"/last-* "$folder"/remove.sh
rmdir "$folder" 2>/dev/null || true
echo "Removed. This computer no longer talks to your robot."
REMOVE

# Older versions show a warning about hooks they don't know, and very old ones then
# ignore all of your settings. So they go without them.
version=$(claude --version 2>/dev/null </dev/null | grep -o '[0-9]*\.[0-9]*\.[0-9]*' | head -n 1) || true
OLD=$(printf '%s\n' "${version:-0.0.0}" | awk -F. '{ v = $1*1000000 + $2*1000 + $3; if (v < 2001335) print (v > 0 && v < 2001078 ? 2 : 1) }')
export OLD
[ -z "$OLD" ] || printf 'OLD=1\n' >> "$folder/settings"
[ -f "$file" ] || printf '{}\n' > "$file"
cp -p "$file" "$file.before-ryst-bot"
perl "$folder/hooks.pl" "$file" "$folder/hooks.json" || stop "your settings could not be changed. They are as they were."
cat "$file.new" > "$file"   # keeps the file itself, in case it is a link
rm -f "$file.new"

"$folder/send.sh" test </dev/null >/dev/null 2>&1 &
say ""
say "Connected as \"$label\". Look at your robot: it says \"Needs you\" for a few seconds."
[ -z "$OLD" ] || say "Your Claude Code is an older one. Update it with: claude update  and then paste a new line, so that the robot also sees when you press Esc."
say "Now ask Claude Code anything. Sessions that are already open join in after a restart."
}
main
