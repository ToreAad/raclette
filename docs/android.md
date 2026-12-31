# On Android

A program that uses raclette can be an app on a telephone or tablet with Android 7 or later. The same source
runs on the desktop, where you develop it.

```sh
just android            # builds the examples as an APK, result-android/raclette-examples.apk
just android-install    # builds them for a developer, and installs and opens them on the telephone at the other end of the cable
```

This needs a computer with Linux and an x86-64 processor, since Google makes its tools for Android for that. Nix fetches
them, some gigabytes. **Whoever builds this accepts [Google's license](https://developer.android.com/studio/terms) for
them**; `nix/android-sdk.nix` says yes on your behalf. Nothing else in raclette asks for them.

## ECL or SBCL

The Lisp is [ECL](https://ecl.common-lisp.dev), as in [a web page](web.md), or SBCL, as on the desktop. ECL is what you get if
you do not say; `just android sbcl` and `just android-install sbcl` take the other. The examples, in the emulator on a laptop:

| | ECL | SBCL |
|---|---|---|
| The APK, for each kind of processor | 9 MB | 17 MB |
| Memory | 77 MB | 176 MB |
| Until the first frame | 0.9 s | 0.55 s |
| A frame of the widgets, drawn by Lisp alone, without the graphics card | 471 ms | 38 ms |
| Other libraries | those in your own ASDF file | those of nixpkgs too, and CFFI as it is |
| Threads, and `compile` | threads, but what is evaluated there is interpreted | both, as on the desktop |

The examples keep up with the screen with both. Take SBCL if your program computes much, needs libraries, or uses what
only SBCL has; take ECL if it should be small. Both work on a real telephone, a Sony Xperia 5.

## An app of your own

Say your program is the system `garden`, in `garden.asd`, and is started by `garden:main`, which calls `rl:run`.
In your `flake.nix`, with raclette as an input:

```nix
packages.x86_64-linux.android = raclette.lib.androidApp {
  name = "garden";
  title = "Garden";                  # what people see
  id = "org.example.garden";         # what Android knows it by; it can never change
  system = "garden";                 # the system to compile, or another in the same file, as "garden/app"
  src = ./.;                         # where garden.asd is
  files = [ "assets" ];              # directories it reads files from
  main = "garden:main";
  version = "1.0"; versionCode = 1;  # a higher versionCode for each version you give away
};
```

`resources` is a directory with an icon, in the place of `android/res`; `permissions` is a list, such as
`[ "android.permission.INTERNET" ]`.

The APK is signed with the key in `android/debug.keystore`, **which everybody has**. That is right for trying it.
For others, build with `signed = false`, and sign it with a key of your own:

```sh
apksigner sign --ks my.keystore garden.apk
```

Files are opened as `(asdf:system-relative-pathname "garden" "assets/...")`, as on the desktop. What the program writes
goes in `(uiop:xdg-data-home)`.

With ECL there are no other libraries than those in the same ASDF file; raclette brings the few functions of CFFI, UIOP and
others that it uses itself. With SBCL, name those you want:

```nix
  lisp = "sbcl";
  libraries = ps: [ ps.alexandria ps.cl-ppcre ];   # from sbclPackages in nixpkgs
```

They are compiled for the telephone from their source, so one that needs a library in C does not work. The program is loaded
while the APK is made: what its files do when they are loaded, they do on your computer.

## What is different on a telephone

- **A finger is the mouse**, and there is no mouse while no finger is down: it is then at -1, -1. `rl:pointer-kind` is
  `:touch`. `rl:fingers` has all of them, for a game with two thumbs.
- **A pinch is the wheel**, so what zooms with the wheel zooms.
- **In `raclette.ui`** a finger that moves scrolls, and goes on for a while when it is lifted quickly. One that rests is the
  right button. Sliders are pulled sideways. What can be dragged elsewhere is picked up by resting on it a moment.
  `ui:*style*` begins with `ui:*touch-sizes*` in front, which makes everything large enough, and keeps windows on the
  screen. In `raclette.layout` boxes scroll in the same way.
- **The keyboard** comes up when a field of text is chosen, and the picture moves so that the field can be seen. If you
  edit text without raclette.ui, call `rl:expect-text` in each frame.
- **Back** closes a menu, or else the window, which ends the program. Call `rl:expect-back` in a frame where Escape has
  something to do, and it is Escape instead.
- **The window** is all of the screen but the bars and the camera, which show the color of `rl:clear`. `:width` and `:height`
  count only with `:resizable nil`: the picture then has that shape, is as large as there is room for, and turns the screen
  if it is wide. Otherwise ask `rl:window-width` in each frame, since telephones are turned.
- **Another program may have the screen at any time**, and Android may then end yours without a word. In that frame
  `rl:events` has `(:background)`; save what is not to be lost. Canvases can be read there with `rl:canvas-image`, and
  drawn on, but the screen is gone already: nothing is shown, and `rl:save-screenshot` gets nothing. Until the program is
  seen again it gets no frames and makes no sound.
- **Files** of the program are its own: nobody else can read them, and they go when the program does. `rl:share-file` lets
  the user send one to another program, such as Google Drive or one for mail, and `rl:choose-file` lets them choose one from
  there. It comes as if it was dropped on the window, a while later, since it may have to be fetched. Neither needs a
  permission. See that the file is there before you read it, and that it is what you think.
- **What was drawn on a canvas** may be lost when the program has been in the background. Android keeps it as a rule.

```lisp
(defvar *notes* "")

(defun save-notes ()
  (with-open-file (out (ensure-directories-exist (merge-pathnames "notes.txt" (uiop:xdg-data-home)))
                       :direction :output :if-exists :supersede)
    (write-string *notes* out)))

(defun notes-frame ()
  (when (find :background (rl:events) :key #'first) (save-notes))
  (rl:clear #x1D2027FF)
  (ui:with-ui ()
    (ui:window ("Notes" :x 0 :y 0 :width (rl:window-width) :height (rl:window-height) :fixed t :title-bar nil)
      (ui:text-area nil *notes* :height :fill))))
```

```common-lisp
(rl:share-file (merge-pathnames "notes.txt" (uiop:xdg-data-home)) :type "text/plain")
(rl:choose-file)
;; and in each frame:
(dolist (path (rl:dropped-files)) (when (probe-file path) (setf *notes* (uiop:read-file-string path))))
```

## Finding mistakes

An error cannot be put right on a telephone: it is shown, and ends the program, unless [SLY is connected](#from-sly).
Android's log has it too:

```sh
adb logcat -s raclette raclette.out
```

With SBCL, `raclette.out` is what the program prints. An error in a thread that it has made itself ends only that thread, and is
in the log.

Try it on the desktop first, with `(setf ui:*style* (append ui:*touch-sizes* ui:*dark-style*))` and a window of 400 by 800.

Without a telephone, `nix build .#android-sdk` has Google's emulator. It needs `/dev/kvm` and working OpenGL. On a system
that is not NixOS it does not find the drivers by itself; let `VK_DRIVER_FILES`, `__EGL_VENDOR_LIBRARY_FILENAMES`,
`LIBGL_DRIVERS_PATH` and `LD_LIBRARY_PATH` say where those of Mesa from nixpkgs are, and give it `-gpu host`. Its image must be
for x86-64. With SBCL the APK must have that part too, as it has if you do not set `abis`: the emulator also translates
programs for ARM, but makes mistakes that SBCL does not survive.

## A program that can be changed while it runs

`debuggable = true` in `androidApp` makes a program that takes Lisp while it runs, which can redefine its functions.
`just android-install` makes the examples so.

```sh
just android-evaluate '(raclette:window-width)'
just android-evaluate '(defun garden::color () raclette:+red+)' org.example.garden
```

**Such a program is not for others to have.** It runs whatever it is sent. Its file is called `garden-debug.apk`, so that
it is not taken for the other, and `signed = false`, which is how a program is made for others, is refused together with
it. A program made without `debuggable` has none of this in it, and cannot be made to listen.

### From SLY

With SBCL such a program has the server of [SLY](https://github.com/joaotavora/sly) in it as well. It listens on port 4005
of the telephone itself, which `adb` brings to your desk:

```sh
just android-install sbcl
just android-connect       # adb forward tcp:4005 tcp:4005, and adb reverse tcp:4015 tcp:4015 for the profiler below
```

Then `M-x sly-connect`, with `127.0.0.1` and `4005`. The server is that of nixpkgs; a SLY of another version asks whether
to go on, and may. From there on it is as on the desktop:

- `C-c C-c` on a function is seen in the next frame. `C-c C-k` is not for this: it has the telephone read the file, which
  is on your desk.
- `(rl:call-in-window (lambda () ...))` at the REPL does in a frame what the REPL's own thread may not, such as asking for
  the size of the window.
- While SLY is connected an error comes up in its debugger and ends nothing. For one in a frame there are the restarts
  `RETRY-FRAME` and `SKIP-FRAME`: put the function right with `C-c C-c`, and take one. When nobody is connected an error
  ends the program, or the thread, as it does in any app.
- The server answers when another program has the screen, too.
- `M-.` looks for a file where it was when the APK was made: your program in `/build/source/garden/`, raclette in
  `/build/source/src/`, and the libraries in `/nix/store`, where they still are. Tell SLY where yours is on the desk:

  ```elisp
  (push (list "^localhost$" #'identity
              (lambda (file) (replace-regexp-in-string "\\`/build/source/garden/" "~/src/garden/" file)))
        sly-filename-translations)
  ```

A socket needs `android.permission.INTERNET`, also one that only this telephone can reach, so a program made with
`debuggable = true` and SBCL asks for that, and no other does unless you write it. The port is not open to the network.
**It is open to every other app on the same telephone**, though, for as long as the program runs.

For another port, start the program with it, and connect with the same:

```sh
adb shell am start -n org.example.garden/org.raclette.RacletteActivity --ei slynk 4006
just android-connect 4006
```

### With a profiler

The profiler of SBCL is in such a program too, so [icicl](https://github.com/ToreAad/icicl) can show where it spends its
time and what it allocates, while you use it. It connects through the port of SLY, and has the samples sent back to a
port on the desk, which `just android-connect` has taken to the telephone:

```sh
icicl --samples-port 4015      # and give it port 4005
```

Allocation, processor time and elapsed time all work in the emulator. It calls the program `app_process64`, which is the program of Android
that every app runs in. It shows the source of a function only if the file is on the desk where the telephone says it is,
which is so for what you have compiled from SLY, and for the libraries.

## Speed

On a laptop from 2019 the emulator takes from 1 to 6 ms a frame for the examples with ECL, of the 16 there are. As in a web
page, what costs is numbers that ECL has not been told the type of. SBCL minds that much less.

## Licenses

ECL and GMP, which is inside it, are under the LGPL, and are linked into the app: see [In a web page](web.md#licenses). The
license of SDL, and raclette's notices, are among the files of the app.

With SBCL there is nothing under the LGPL. Most of SBCL is in the public domain; its license, and those of TLSF and Zstandard, which
are inside it, are among the files of the app too, and so are those of the libraries that have theirs in a file.
