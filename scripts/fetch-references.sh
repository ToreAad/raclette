#!/usr/bin/env bash
# Fetch the C libraries raclette is ported from into reference/, at the
# versions the port was read against. They are for reading only: nothing in
# raclette builds, loads or links them, and reference/ is not in git.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p reference

fetch() { # name url tag
  if [ -d "reference/$1" ]; then
    echo "reference/$1 is there already"
  else
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$3" "$2" "reference/$1"
    echo "reference/$1 at $3"
  fi
}

fetch raylib https://github.com/raysan5/raylib.git 6.2
fetch raygui https://github.com/raysan5/raygui.git 5.0
fetch imgui  https://github.com/ocornut/imgui.git  v1.93.1-docking
fetch clay   https://github.com/nicbarker/clay.git v0.14
