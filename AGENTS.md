# Repository guidelines

raclette is a port of raylib, Dear ImGui and Clay to Common Lisp. Read [design.md](design.md)
before changing anything inside it, and keep it in step with the code.

## Where things are

- `src/`: the library. `raclette.asd` gives the load order, `src/package.lisp` all exports. `src/ui/` is
  `raclette.ui`, `src/layout.lisp` is `raclette.layout`.
- `examples/`: one file, one package, one program, with `frame` and `main`.
- `docs/`: guides, and `reference.md`, which is generated. `docs/images/` is generated too.
- `tests/`: FiveAM tests, `gl.lisp`, which compares the two renderers, and `profiled/`, a program that must not become an app.
- `reference/`: the C libraries, not in git; `just references` downloads them. They are for reading.
- `backlog/`: one org file for each piece of work, indexed in `backlog/README.org`.
- `web/`: what makes a web page of a program: see `docs/web.md`. `window.lisp` stands in for `sdl.lisp`.
- `android/`: what makes an app of it: see `docs/android.md`. `ecl/` is what a page and an app share.
- `nix/`, `flake.nix`: everything goes through Nix; there is no Quicklisp,
  except on Windows, which has no Nix: `windows.cmd` and `scripts/windows.ps1` do there what the justfile does.

## Commands

`just` lists them. The important ones: `just dev` (a Lisp with Slynk), `just test`,
`just run workbench`, `just check` (everything, as `nix flake check`). After changing a
docstring or an export run `just reference`; after changing how things look, `just pictures`, and
look at the pictures.

## Style

- Plain Lisp. A function before a macro, a list or structure before a class, and nothing for the
  sake of a future need. No new dependencies.
- Foreign functions are called only in `sdl.lisp`, `gl.lisp`, `own-loop.lisp`, `web/` and `android/`, take no structures and call
  nothing back. `foreign.lisp` and `ecl/` say how a call is made. The one line of C elsewhere multiplies ids for ECL, in
  `src/ui/core.lisp`.
- Public functions take any real number and turn it into a single float at the door.
- Everything exported has a docstring that says what it does for the caller, in plain English
  sentences. The comments explain why, not what.
- Lines may be up to about 130 characters. `just lint` must pass; `.clint.json` allows deeper nesting
  than usual, since this library is mostly arithmetic.

- Code ported from elsewhere must be under a license that fits with MIT, such as MIT, zlib or public
  domain. Say in the file where it is from, and add its notice to `NOTICE.md`.

## Tests and documentation

- A new widget goes in `src/ui/demo.lisp` and in `docs/ui.md`, and gets a test that uses it with
  the mouse or keyboard. Two tests fail if it is missing from the first two.
- Blocks marked `lisp` in the documentation are compiled and run by the tests. Mark a block
  `common-lisp` only if it needs a file or a real window.
- What needs a graphics card is tested in `tests/gl.lisp`, headless in `nix flake check`.

## Backlog

Take the next item, do it, set its `STATUS` to `DONE`, write its Results, and update the table in
`backlog/README.org`. If something is unclear, ask before coding.

Commit subjects are short and in the imperative: `Add drag and drop`.
