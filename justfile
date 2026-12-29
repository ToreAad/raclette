# raclette recipes. They need only Nix: each enters the development shell.

set positional-arguments

default:
    @just --list

# Open an example, e.g. just run workbench
run name="widgets":
    nix run . -- "$1"

# Start a Lisp with the examples and a Slynk server for Emacs (RACLETTE_SLYNK_PORT, default 4005)
dev:
    nix develop -c sbcl --load dev.lisp

# Run the tests
test:
    nix develop -c sbcl --noinform --non-interactive --no-userinit --load test.lisp

# Compare OpenGL with the software renderer; opens windows
test-gl:
    nix develop -c sbcl --noinform --non-interactive --no-userinit --load tests/gl.lisp

# Build the examples as a web page and open it on http://localhost:8080
web:
    nix build .#web -o result-web
    nix shell nixpkgs#python3 -c python3 -m http.server 8080 --bind 127.0.0.1 --directory result-web

# Use the web page in headless Chromium
test-web:
    nix build -L --no-link .#checks.$(nix eval --raw --impure --expr builtins.currentSystem).web

# Build the examples as an APK for Android; this accepts Google's license: see docs/android.md. Or: just android sbcl
android lisp="ecl":
    nix build .#{{ if lisp == "sbcl" { "android-sbcl" } else { "android" } }} -o result-android

# Install the examples on a telephone, made so that android-evaluate works, and open them
android-install lisp="ecl":
    nix build .#{{ if lisp == "sbcl" { "android-sbcl-debug" } else { "android-debug" } }} -o result-android
    nix shell nixpkgs#android-tools -c adb install -r result-android/raclette-examples-debug.apk
    nix shell nixpkgs#android-tools -c adb shell am start -n org.raclette.examples/org.raclette.RacletteActivity

# Bring the port of SLY in a program on the telephone to the desk, and take the one for icicl's samples to it
android-connect port="4005" samples="4015":
    nix shell nixpkgs#android-tools -c adb forward tcp:{{port}} tcp:{{port}}
    nix shell nixpkgs#android-tools -c adb reverse tcp:{{samples}} tcp:{{samples}}

# Evaluate Lisp in the program that is open on the telephone, e.g. just android-evaluate '(raclette:fps)'
android-evaluate lisp id="org.raclette.examples":
    nix shell nixpkgs#android-tools -c ./scripts/android-evaluate.sh "$1" "$2"

# Draw the pictures in docs/images
pictures:
    nix develop -c sbcl --noinform --non-interactive --no-userinit --load scripts/example-pictures.lisp

# Write docs/reference.md from the docstrings
reference:
    nix develop -c sbcl --noinform --non-interactive --no-userinit --load scripts/reference.lisp

# Run clint on src/
lint:
    nix develop -c clint --fail-on error src

# Build ./result/bin/raclette-examples
build:
    nix build

# Run every check: tests, OpenGL, executable, reference, lint
check:
    nix flake check -L

# Download the C libraries raclette is ported from, to read
references:
    ./scripts/fetch-references.sh
