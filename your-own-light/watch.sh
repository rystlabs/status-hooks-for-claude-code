#!/bin/sh
# Shows the state that the hooks in settings.json write down, in color.
# Swap the four lines in show() for whatever your light, bulb or board needs.
file="${1:-$HOME/.claude/state}"

show() {
  case $1 in
    "needs you") printf '\033[41;97m  NEEDS YOU  \033[0m %s\n' "$(date +%H:%M)" ;;
    working)     printf '\033[44;97m  WORKING    \033[0m %s\n' "$(date +%H:%M)" ;;
    done)        printf '\033[42;30m  DONE       \033[0m %s\n' "$(date +%H:%M)" ;;
    stopped)     printf '\033[47;30m  STOPPED    \033[0m %s\n' "$(date +%H:%M)" ;;
  esac
}

echo "Watching $file. Press Ctrl and C to stop."
was=
while :; do
  now=$(cat "$file" 2>/dev/null)
  if [ -n "$now" ] && [ "$now" != "$was" ]; then show "$now"; was=$now; fi
  sleep 1
done
