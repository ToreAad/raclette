#!/bin/sh
# Evaluate Lisp in the program that runs on the telephone, and print what came out:
#   android-evaluate.sh '(raclette:window-width)' [id of the program]
# It has to be made with debuggable = true: see docs/android.md.
set -eu
id=${2:-org.raclette.examples}
quoted=$(printf %s "$1" | sed "s/'/'\\\\''/g")
before=$(adb shell date +%s.%N | cut -c 1-14)
adb shell "am broadcast -p '$id' -a org.raclette.EVALUATE --es lisp '$quoted'" > /dev/null
for try in 1 2 3 4 5 6 7 8 9 10; do
  sleep 0.2
  answer=$(adb logcat -d -v raw -T "$before" -s raclette:I | grep -v '^-----' | tail -n +1)
  if [ -n "$answer" ]; then printf '%s\n' "$answer" | tail -n 20; exit; fi
done
echo "No answer: is the program open, and made with debuggable = true?" >&2
exit 1
