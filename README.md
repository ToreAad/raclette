# raclette

Native windows, drawing, user interfaces and layout for Common Lisp, written in
Common Lisp.

![The workbench example: a debugger with docked windows](docs/images/workbench.png)

This is a debugger for the Lisp it runs in, and one of the
[examples](examples/workbench.lisp). It is one file of Lisp, drawn by a library
that is Lisp all the way down to the triangles.

raclette is a port of three C libraries, not a binding to them:

| Package | Nickname | After | What it is |
|---|---|---|---|
| `raclette` | `rl` | [raylib](https://github.com/raysan5/raylib) | windows, input, shapes, text, images, 3D, shaders, sound |
| `raclette.ui` | `ui` | [Dear ImGui](https://github.com/ocornut/imgui) | widgets, tables, trees, menus, docking |
| `raclette.layout` | `lay` | [Clay](https://github.com/nicbarker/clay) | boxes that find their own sizes and places |

```lisp
(defpackage #:hello
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui)))
(in-package #:hello)

(defvar *name* "world")
(defvar *size* 40)

(defun frame ()
  (rl:clear rl:+ray-white+)
  (rl:draw-text (format nil "Hello, ~A!" *name*) 40 200 rl:+maroon+ :size *size*)
  (ui:with-ui ()
    (ui:window ("Settings" :x 40 :y 40)
      (ui:text-field "Name" *name*)
      (ui:slider "Size" *size* 10 100))))

(defun main () (rl:run 'frame :title "Hello"))
```

Call `(hello::main)`. Then change `frame` in your editor and compile it: the open
window changes.

## Why a port

- **`M-.` goes all the way down.** From a button to the triangles of its corners,
  from a letter to the curves in the font file. You can redefine any of it while it
  runs.
- **One native library, opened late.** [SDL3](https://libsdl.org) opens the window,
  and OpenGL is asked for through it. SDL is looked up by name when the first window
  opens, so raclette compiles, loads and is tested without it. There is no C to
  build, no header to parse and no wrapper to keep up to date.
- **Lisp objects with Lisp lifetimes.** An image is an array. A sound is an array.
  Nothing has to be freed, and nothing goes stale: open a window, close it and open
  another, and your images, fonts and canvases still work.
- **It draws without a window.** A second renderer, in plain Lisp, draws the same
  picture into an array. The tests click buttons and compare pixels with no display,
  and the pictures in this documentation were made that way.
- **Little to keep up.** It depends on CFFI, trivial-garbage and bordeaux-threads,
  and calls only stable parts of SDL3 and OpenGL 3.3.

## Try it

With [Nix](https://nixos.org):

```sh
nix run . -- workbench    # or hello, shapes, bricks, paint, space, shader, widgets, tasks, page, sounds, signals
nix develop               # a shell with SBCL, SDL3 and everything else
just                      # what else there is
```

Nix flakes only see files that git knows, so `git add` new files first.

On Windows, install [SBCL](https://www.sbcl.org), for example with `winget install SBCL.SBCL`, open a new
terminal in this directory, and:

```powershell
.\windows run workbench   # the first time, this also gets SDL3 and the Lisp libraries, with Quicklisp
.\windows                 # what else there is
```

Elsewhere without Nix: install SBCL and SDL3, put this directory where ASDF finds it, and
load the system `raclette`. If SDL3 is somewhere unusual, put the path of the
library in the environment variable `RACLETTE_SDL3`.

## Examples

Each is one file, made to be read.

| | |
|---|---|
| [![shapes](docs/images/shapes.png)](examples/shapes.lisp) [Shapes](examples/shapes.lisp): all there is to draw | [![bricks](docs/images/bricks.png)](examples/bricks.lisp) [Bricks](examples/bricks.lisp): a whole little game, with sound |
| [![widgets](docs/images/widgets.png)](examples/widgets.lisp) [Widgets](examples/widgets.lisp): every widget | [![page](docs/images/page.png)](examples/page.lisp) [Page](examples/page.lisp): boxes, with raclette.layout |
| [![space](docs/images/space.png)](examples/space.lisp) [Space](examples/space.lisp): a camera, light and picking | [![paint](docs/images/paint.png)](examples/paint.lisp) [Paint](examples/paint.lisp): a canvas to draw on |

There are also [hello](examples/hello.lisp), [tasks](examples/tasks.lisp), a small
tool with a file and shortcuts, [sounds](examples/sounds.lisp), a piano,
[signals](examples/signals.lisp), plots of live data,
[shader](examples/shader.lisp), and the [workbench](examples/workbench.lisp) above.

## Documentation

1. [Tutorial](docs/tutorial.md): from an empty file to a small program. Start here.
2. [Drawing](docs/drawing.md): shapes, text, images, transforms, canvases, 3D, shaders, sound and input.
3. [User interfaces](docs/ui.md): widgets, identity, tables, docking, and widgets of your own.
4. [Layout](docs/layout.md): boxes, and how they get their sizes.
5. [Testing](docs/testing.md): click and type in a window that is not there.
6. [Shipping](docs/shipping.md): one executable to give to others.
7. [In a web page](docs/web.md): the same program, compiled to WebAssembly.
8. [On Android](docs/android.md): the same program, as an app for telephones.
9. [Coming from C](docs/coming-from-c.md): what you know from raylib, Dear ImGui and Clay, by its name here.
10. [Reference](docs/reference.md): everything exported, from the docstrings.

[design.md](design.md) says how it works inside and why.

## State

raclette runs on SBCL, in a web page on ECL, and on Android on either. It is developed on Linux and has been
tried on Windows 11; the code for macOS is there but has not been tried, and Android has been tried in the emulator and on one telephone. What is left to do is in [backlog](backlog/README.org).

raclette is under the [MIT license](LICENSE). The two fonts in `assets/` are under the SIL Open
Font License. [NOTICE.md](NOTICE.md) has the notices of the libraries it is ported from.
