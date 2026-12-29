# In a web page

A program that uses raclette can be compiled to WebAssembly and run in a browser. The same
source runs on the desktop, where you develop it; the page is something you build now and then.

```sh
just web        # builds the examples as a page and serves it on http://localhost:8080
```

SBCL cannot do this, so the page is made with another Lisp, [ECL](https://ecl.common-lisp.dev), which
turns Lisp into C, and with [Emscripten](https://emscripten.org), which turns C into WebAssembly. Nix has both.
WebGL 2 does the drawing.

## A page of your own

Say your program is the system `garden`, in `garden.asd`, and is started by `garden:main`, which
calls `rl:run`. In your `flake.nix`, with raclette as an input:

```nix
packages.x86_64-linux.web = raclette.lib.webPage nixpkgs.legacyPackages.x86_64-linux {
  name = "garden";
  system = "garden";       # the system to compile, or another in the same file, as "garden/page"
  src = ./.;               # where garden.asd is
  files = [ "assets" ];    # directories it reads files from
  page = ./index.html;
};
```

The page needs a canvas with the id `raclette`, and says what to start:

```html
<!doctype html>
<meta charset="utf-8">
<style> html, body { margin: 0; height: 100%; overflow: hidden } </style>
<canvas id="raclette"></canvas>
<script type="module">
  import create from "./raclette-web.js";
  import { open } from "./raclette.js";
  await open(create, document.querySelector("canvas"), "garden:main", { onerror: alert });
</script>
```

`nix build .#web` makes a directory to put on a web server. It does not work opened as a file,
since browsers do not load WebAssembly that way. With `single = true;` it makes one HTML file
instead, which does, and which can be sent to someone; it is half as large again.

The canvas fills the element it is in. With `:resizable nil` it has the size given to `run`.

## What the page can do

`open` returns an object once the program has started:

- `key("left", true)` holds a key down and `key("left", false)` lets it go, for buttons beside the
  canvas, as a game needs on a telephone.
- `evaluate("(+ 1 2)")` evaluates Lisp and returns what came out, as text.
- `times` has the frames drawn, and the milliseconds they took in all and at worst.

What it gives the program goes in the option `files`, and is read there like any other file:

```js
await open(create, canvas, "garden:main", { files: { "/plan.txt": "roses\ntulips\n" } });
```

So a page can be made once and then filled in for each document or game, by a program that has
neither Nix nor a compiler.

## What is different

- **`run` returns at once,** and the page calls Lisp for each frame. Do nothing after it.
- **There is one thread.** `start` and threads of your own signal an error, and so does `frames-until`,
  since a frame has to end before anything can happen in the page.
- **An error ends the program,** and its message goes to `onerror`. Nobody could answer a debugger.
- **raclette itself checks less.** It is compiled to believe what it is told, which makes it some
  times faster, so a wrong argument may do harm instead of signalling an error. Try your program on
  the desktop first. Your own code keeps its checks.
- **Files are packed into the page.** `(asdf:system-relative-pathname "garden" "assets/ship.png")` finds
  them. What you write in `(uiop:xdg-data-home)` the browser keeps until the next visit.
- **Your system may depend on raclette and on systems in its own ASD file,** and nothing else. Of ASDF and UIOP there are only the two
  functions above. `#+emscripten` marks what is only for the page, and `#+sbcl` what is not for it.
- **There is no sound before the first click or key.** Browsers do not allow it.
- **The browser must know WebAssembly's exceptions**, as Chrome 95, Firefox 100, Safari 15.2 and later do.
- **Shaders** are GLSL ES 3.00, which is stricter: write `2.0`, not `2`, where a float is meant.
- **Fixnums have 30 bits,** as WebAssembly here has words of 32.
- **On a screen that is touched** the first finger is the mouse, `rl:fingers` has them all, and a pinch is the wheel, as
  [on Android](android.md).
- **The browser may take the graphics card away,** when the computer sleeps or too many pages draw. The program gets no
  frames until it is back, and then draws as before; what was drawn on a canvas is lost.
- **Recursion goes less deep than on the desktop,** and there are two stacks that may run out. What the page evaluates
  goes some 1800 calls deep, and then there is a `serious-condition` to handle, `ext:stack-overflow`. The program itself,
  which is compiled, goes on until the browser's own stack ends, and so may what is evaluated in a page that has just
  been opened. Then nothing of `unwind-protect` is run, and JavaScript says "Maximum call stack size exceeded": to the
  one who asked for an evaluation, after which the page is as it was, or as the message of a program that ended in a frame.

## Speed

ECL's code is slower than SBCL's. The widgets example takes 7 ms a frame on a desktop computer, of
the 16 there are, where SBCL takes less than one. What costs is numbers that are made as objects: a
float or a large integer that ECL has not been told the type of. In code that runs for each pixel or each
sample, declare the types, also of what is in a `let`. A colour does not fit in a fixnum there.

## Licenses

ECL and GMP, which is inside it, are under the LGPL, and they are linked into the page. If you give
the page to others, say so, send their licenses along, and let people have what they need to link it
with another version. For a program whose source is open, its source is enough.
