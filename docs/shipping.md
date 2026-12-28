# Shipping

A Lisp program becomes one executable file: `save-lisp-and-die` writes the whole Lisp,
with your program in it. Fonts and images that were loaded before that are in it too.

## The program

```common-lisp
;;;; build.lisp
(require :asdf)
(asdf:load-system "garden")

(defun main ()
  (sb-ext:disable-debugger)                 ; an error ends the program
  (handler-case (garden::main)
    (rl:no-sdl (condition) (format *error-output* "~A~%" condition) (uiop:quit 1)))
  (uiop:quit 0))

(sb-ext:save-lisp-and-die "garden" :toplevel #'main :executable t :save-runtime-options t)
```

```sh
sbcl --non-interactive --load build.lisp
```

[build.lisp](../build.lisp) does this for the examples.

Load images and sounds with `defvar` or `defparameter`, so that they are read when the
program is built, and not when it runs:

```common-lisp
(defvar *ship* (rl:load-image (asdf:system-relative-pathname "garden" "assets/ship.png")))
```

## SDL3

The executable needs the SDL3 library where it runs. raclette looks for it in this order:

1. the path in `RACLETTE_SDL3`
2. beside the executable
3. where the system keeps libraries

So the simple way is to put `SDL3.dll`, `libSDL3.so.0` or `libSDL3.0.dylib`, from
[SDL's releases](https://github.com/libsdl-org/SDL/releases), in the same directory as
the program, and send the directory. If SDL3 is not found, `run` signals `rl:no-sdl`,
whose message says where it looked.

An SBCL executable also needs the C library it was built against or a newer one. Build on
the oldest system you want to support.

## Licenses

You may sell what you make with raclette, and need not publish its source. But the licenses of
what is inside ask you to send some notices along. Put these files beside your program:

- raclette's `LICENSE`, `NOTICE.md` and `assets/OFL.txt`. The last is for the two fonts, which
  are inside every executable.
- the licenses of the Lisp in it: SBCL's `COPYING`, and those of CFFI, bordeaux-threads and the
  libraries they use, most of which are MIT.
- SDL3's `LICENSE.txt`, if you send its library.
- those of whatever you add: other libraries, fonts, pictures and sounds.

## With Nix

[nix/examples.nix](../nix/examples.nix) builds the examples and wraps them, so that they
find SDL3 and, outside NixOS, a graphics driver. Copy it for a program of your own, and
take raclette as an input of your flake:

```nix
lisp = pkgs.sbcl.withPackages (ps: [ raclette.packages.${system}.raclette ]);
```

On other systems than NixOS, a program from Nix uses Mesa for graphics, which has drivers
for Intel and AMD. NVIDIA's own driver needs [nixGL](https://github.com/nix-community/nixGL).

## On Windows

`.\windows build` saves the examples as `raclette-examples.exe`. For a program of your own, give the file
a name that ends in `.exe`, and send `SDL3.dll` and its license in the same directory; `.\windows setup` puts both beside
`raclette.asd`. Nothing has to be installed where it runs.

Windows opens a console beside the program unless it is saved as one without:

```common-lisp
(sb-ext:save-lisp-and-die "garden.exe" :toplevel #'main :executable t :save-runtime-options t
                                       :application-type :gui)
```

Then nobody may see what it prints, so show errors in the window.

This was tried on Windows 11 with SBCL 2.6.3, SDL 3.4.22, Intel graphics and a screen at 125%: the tests, the
comparison of the renderers, and executables with and without a console. While the user moves or resizes the window,
the program stands still.

## On macOS

macOS lets only the first thread open windows. In an executable, `:toplevel` is that
thread, so `rl:run` is right there. This has not been tried yet: see the
[backlog](../backlog/README.org).
