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

The Lisp is [ECL](https://ecl.common-lisp.dev), as in [a web page](web.md): it turns Lisp into C, and Google's compiler
turns that into a library for the telephone. SBCL would have to compile on the telephone itself.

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
goes in `(uiop:xdg-data-home)`. Of other libraries there are only those in the same ASDF file; raclette brings the few
functions of CFFI, UIOP and others that it uses itself.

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
  `rl:events` has `(:background)`; save what is not to be lost. Until it is seen again it gets no frames and makes no sound.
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

## Finding mistakes

An error cannot be put right on a telephone: it is shown, and ends the program. Android's log has it too:

```sh
adb logcat -s raclette
```

Try it on the desktop first, with `(setf ui:*style* (append ui:*touch-sizes* ui:*dark-style*))` and a window of 400 by 800.
A program made with `debuggable = true` also evaluates Lisp while it runs, which can redefine its functions:

```sh
just android-evaluate '(raclette:window-width)'
just android-evaluate '(defun garden::color () raclette:+red+)' org.example.garden
```

Only somebody with a cable, and the telephone unlocked for developers, can do that; still, do not give such a program away.

Without a telephone, `nix build .#android-sdk` has Google's emulator. It needs `/dev/kvm` and working OpenGL. On a system
that is not NixOS it does not find the drivers by itself; let `VK_DRIVER_FILES`, `__EGL_VENDOR_LIBRARY_FILENAMES`,
`LIBGL_DRIVERS_PATH` and `LD_LIBRARY_PATH` say where those of Mesa from nixpkgs are, and give it `-gpu host`.

## Speed

On a laptop from 2019 the emulator takes from 1 to 6 ms a frame for the examples, of the 16 there are. As in a web page,
what costs is numbers that ECL has not been told the type of.

## Licenses

ECL and GMP, which is inside it, are under the LGPL, and are linked into the app: see [In a web page](web.md#licenses). The
license of SDL, and raclette's notices, are among the files of the app.
