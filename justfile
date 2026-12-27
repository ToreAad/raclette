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
