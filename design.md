# Design

How raclette works inside, and why it is as it is. For how to use it, see
[README.md](README.md).

## What it is to be

1. **Lisp to the bottom.** The user can press `M-.` on anything and land in Lisp that can be
   read, traced and redefined.
2. **No trouble with native libraries.** One is needed, SDL3, and only once a window opens.
3. **Finished one day.** Few dependencies, few concepts, no clever build. When the list of
   functions is complete, it should need care only when the world around it changes.
4. **Pleasant.** Good looks without settings, live redefinition, restarts instead of crashes.

This rules some things out. There is no other backend than SDL3 with OpenGL 3.3, and a web page
with its near twin, WebGL 2; no plugin system, no scene graph, no configuration files, no compatibility with the C interfaces.

## The layers

```text
 raclette.ui          raclette.layout          examples and programs
      |                     |                          |
      +----------+----------+--------------------------+
                 |
   shapes  font  models  image  sound  input           what programs call
                 |
             draw-list                                 triangles, and how to draw them
            /         \
     software          gl                              two ways to draw them
         |              |
   an image array    sdl  -->  SDL3, OpenGL            the foreign code
              web/window  -->  a page, WebGL           or this, in a browser
```

`raclette.asd` lists the files in the order they build on each other. `raclette.ui` and
`raclette.layout` use what `raclette` exports and a dozen names more, which `package.lisp`
lists in one place and they import; `rl::` is not written in them. They know nothing of
OpenGL, of how a vertex is kept, or of which window they are in.

## The draw list

Everything drawn in a frame becomes triangles in one `draw-list`: vertices (x, y, z, u, v and
a colour), indices, and commands. A command is a run of indices with the same `state`: image,
clip, blend, projection, canvas, shader. `with-clip` and its like make a new state for their body
and put the old one back in an `unwind-protect`, so states nest and survive errors. States
do not change once made, so `eq` tells whether a new command is needed.

- **Edges are smooth because of geometry.** Each outline gets a rim, one pixel wide, that
  fades to nothing. This looks the same on every graphics card and in software. A shape narrower
  than a pixel is as much fainter as it is narrower, and its rims meet in its middle.
- **A clip is upright,** since it is what a graphics card cuts by. Of a rectangle that is turned, it is the
  upright one around it.
- **A path is filled from its first point** if triangles from there cover it, as they do when it
  has no dents. If not, corners that have nothing else in them are cut off one after another. A path goes in to a hole
  and out again by the same two points, and the lines between them, which are known by that, get no rim.
- **A corner of a line is pointed, and a very sharp one is blunt,** since its point would be far away. There each line
  ends straight across on the outside, with the gap between them filled, and on the inside where the two meet, so that a
  colour that is seen through is laid once. If a line is too short for that, they end straight across there too and lie
  on each other.
- **Rounded rectangles and circles are not paths,** though a path would do. They are most of
  what a user interface draws, and at each of their points it is known which way is out.
- **Text and shapes share one image,** the atlas: glyphs are drawn into it the first time they
  are needed, and it has a white spot for plain colours. So a whole user interface is a handful of
  commands. When the atlas is full it is emptied before the next frame. A glyph too large for it
  is made at half the size, or a quarter, and drawn larger. The glyphs a font has
  in it are noted in the atlas, not in the font, so each window can have an atlas of its own.
- **UVs are in pixels,** not fractions, so that the atlas can grow while a frame is being made.

## Two renderers

`gl.lisp` sends the draw list to OpenGL. `software.lisp` draws it into an array, with the same
rules for which pixels are inside. The second exists for tests, for pictures in the
documentation and for machines without OpenGL 3.3, and it keeps the first honest: `tests/gl.lisp` draws the examples with both and
compares. A backend is a few generic functions named `backend-...`, in `window.lisp`. Drawing
and showing are two of them, and screenshots are taken in between, by the window and not by
the backend.

Most triangles come in pairs that make an upright rectangle: letters, plain rectangles, images. The software
renderer knows these and copies or fills them row by row, which gives the same pixels as the triangles would.
A test compares the two ways. Of any other triangle it works out, for each row, where the pixels inside begin and
end, and fills one of a single colour from the one to the other.

What is in space is cut where the camera stops seeing, near and far, as the graphics card does it. A line is
cut to the picture before it is walked along, and a triangle that reaches more than a million pixels away,
where places are no longer counted exactly, is cut to the picture too.

`:multiply` is `target * (source * alpha + 1 - alpha)`, so that a clear source of any colour changes nothing.
The graphics card cannot multiply a colour by its own alpha when it blends, so the shader does it, told by a
uniform.

## Foreign code

It is all in `sdl.lisp`, `gl.lisp` and `own-loop.lisp`, and kept so simple that nothing can go stale. `foreign.lisp`
has `define-foreign`, which says how a function in C is called, and calls only what opens and closes the library. A page
has `web/window.lisp` in the place of `sdl.lisp`, Android has `android/program.lisp` besides, and both have `ecl/` in the
place of `foreign.lisp`. One line of C is elsewhere: in `src/ui/core.lisp` ECL multiplies two ids in C, where what is too
much for a word falls away.
`sdl.lisp` has the window, its events, the clipboard and sound; `gl.lisp` draws, and is where
the two meet, in `open-desktop`. A shader, as programs see it, is a structure with a source in
`draw-list.lisp`; only its compiling is here.

- SDL is opened by name when the first window is, and never while loading or compiling.
- Each function is looked up by name at its first call. The addresses are forgotten when the
  window closes, and before an executable is saved.
- While a window is open, SIGTERM only leaves a note, and the window reads it as a wish to close. SBCL
  would leave whatever is running at once, SDL in the middle of something too, and closing the window could then
  wait for ever. SDL is not left to handle the signal either: its handler lets other signals in on top, and SBCL
  gives up at such a mixture. So that the note is seen in time, a wait for events is made of quarters of a second. When the
  window closes SBCL's own handler is put back. SBCL does not say which handler a signal has, so a program that had one
  of its own must set it again.
- What SDL is asked to make is given back: the gamepad that was opened when it was plugged in is closed when it is pulled
  out, and the properties that say what kind of text a telephone's keyboard is for are destroyed once SDL has read them.
- A window that found nothing to play sound on tries again when SDL says that there is something new.
- No function takes or returns a structure, and none calls back into Lisp. Events are read
  from memory at offsets SDL promises to keep.
- OpenGL functions come from `SDL_GL_GetProcAddress`, so no OpenGL library is named.
- The numbers of both libraries have the names their headers give them, `+gl-...+` and
  `+sdl-...+`; the events of SDL are a table of numbers and names.

## On Windows

- **After a frame is shown, `DwmFlush` waits for the compositor.** Intel's driver waits for the screen inside
  `SDL_GL_SwapWindow` by asking again and again, and kept a whole processor busy; so it takes a twentieth of one. This is the
  one function that is not SDL's or OpenGL's, and its library is a part of Windows.
- **SDL3.dll is also looked for beside `raclette.asd`,** where `windows setup` puts it, since Windows has no place for libraries.
- **While the user moves or resizes the window, no frames are drawn.** Windows keeps the thread inside SDL's asking for
  events until the mouse is let go, and SDL can tell only a function it calls back. See backlog item 031.
- **Files end their lines as on Linux,** which `.gitattributes` sees to: a `~` before the end of a line in a `format` string
  does not work with the ends that Windows has.

## In a web page

ECL and Emscripten make WebAssembly of the same source: [docs/web.md](docs/web.md) says how to use
it. `web/window.lisp` takes the place of `sdl.lisp`, `ecl/foreign.lisp` that of `foreign.lisp`, and all else is shared, `gl.lisp` too, since WebGL 2 has the
functions of OpenGL under the same names. There `define-foreign` compiles a call instead of looking one up.

- **The software renderer is not used there.** Compiled by ECL it takes from 50 to 1500 ms a frame. To
  make the draw list takes from 0.3 to 10, and to draw it is the graphics card's work.
- **The page calls Lisp,** once for each frame of the screen, and hands over the events as text, written as
  `apply-event` wants them. `run` makes a function that draws the next frame, and `backend-loop`
  either calls it until the window closes or leaves it to the page.
- **Each event of a pointer is asked which buttons are down,** since a browser says `pointerdown` only for the first button
  and `pointerup` only for the last. A finger has the events of a finger, the first one those of the mouse too, and two
  that move apart turn the wheel, all as SDL has it on a telephone.
- **A page has two stacks,** and either may run out. One is in its memory, 16 MB, where ECL keeps what the garbage
  collector must find; ECL watches it and signals `ext:stack-overflow`, with 256 kB kept for doing so, since its interpreter
  takes 9 kB there for each call and the 32 kB that ECL keeps by itself were passed without notice: the tab ended.
  The other is the browser's, for the calls themselves, which nobody can ask about. When that runs out the browser throws
  an exception through all of the Lisp, which unwinds nothing; so `send` in `web/raclette.js` puts the stack in memory
  back, and `raclette_recover` the bindings and frames of Lisp, to where they were when the page called. What
  `unwind-protect` would have done is not done.
- **A WebGL context that is lost** stops the frames until the browser gives it back. The page then says `(:card-lost)`, and
  `renew-card` begins anew as on Android.
- **No library comes along.** `ecl/shims.lisp` has the few functions of CFFI, trivial-garbage,
  bordeaux-threads, ASDF and UIOP that are used, on top of ECL.
- **`ecl/compile.lisp`** compiles each file with the ECL of this machine, and loads it there too, since later
  files need its macros. So a macro is expanded here, where `#+emscripten` does not hold when it is read.
- **Declarations matter more than in SBCL.** ECL believes them only at safety 0, and without them makes
  objects of floats and of integers over 30 bits. So places in vectors are of the type `index`,
  ids have 29 bits there, and `with-geometry` puts its code in line. What a `let` computes becomes an
  object even when the variable's type is declared, but what `setf` puts in it does not, so the loops
  over samples in `sound.lisp` set variables made before.

## On Android

[docs/android.md](docs/android.md) says how to use it. ECL compiles the same source for Android's C compiler, with
`ecl/foreign.lisp` and the shims as for a page, but with `sdl.lisp` itself, since SDL is there, and with threads. Or it is SBCL,
see below. `nix/android.nix` makes the APK with Google's tools and without Gradle.

- **SDL calls `main` in `android/raclette.c`** in a thread that has 16 MB of stack, which a patch of one line sees to. It
  starts the Lisp and calls `start-program`. ECL gets no handlers of signals, since they are Java's. Lisp cannot begin twice
  in a process, so the process ends with the activity.
- **The window is a part of the screen**, at `left`, `top` and `bottom` in `desktop`. `place-on-screen` works out which: without the
  bars and the camera, or of the shape that a window that is not resizable has. What is outside is cleared with it.
- **SDL tells only a watcher that the program loses the screen.** Lisp is not to be called back, so the watcher is in C, and
  puts the event in the queue. The frame that gets `(:background)` is run but not shown. By then SDL has put the OpenGL
  context away and Android has destroyed the surface of the window, so `raclette_keep_context` gives the context a surface
  of one pixel for that frame: canvases are read and drawn on, and what is drawn on the screen goes nowhere. Where there are
  no such surfaces the frame is not drawn at all. After it `backend-events` puts the context away again, waits until the
  program has the screen again, and never holds an event back for a frame that may not come.
- **The graphics card may forget everything** meanwhile. Textures are of a box of garbage, not of a desktop, so with a new box
  in `renew-card` they are all out of date.
- **Files go out and in through Java.** `share-file` copies the file to `shared/` in the cache, and `SharedFiles.java`, which
  is all that is needed of a provider, lets the program that the user chose read that copy. Those copies are deleted at the first
  share a day later, as nobody tells when they have been read. `choose-file` gets an address and no path, so the activity copies what is there
  to `chosen/`, in a thread of its own, and hands it to SDL as a file dropped on the window. That event waits in the queue
  while the program does not have the screen. If Android ends the program meanwhile, the choice is lost.
- **Events are held back** if one frame cannot tell them apart: a keyboard on the screen corrects a word with many backspaces
  and letters at once, and a key is pressed once in a frame. `split-events` leaves the rest for the next.

### With SBCL

SBCL compiles only for the machine it is on, and does not know how to be built for Android from another. But what it compiles does not
depend on the C library, only its runtime does, which is in C. So the core is of the SBCL for Linux in nixpkgs, and
`nix/sbcl-android.nix` compiles only the runtime of the same version with Google's compiler. It uses the headers that came with that
SBCL, and its name, since a core starts only on its own runtime.

- **`android/image.lisp` makes the core** on the computer, for ARM in `qemu-aarch64`. It runs twice, as what the compiler leaves in
  memory would make the core three times as large.
- **The core stays in the APK.** The runtime reads it there, through the file that Android's assets are in, so it is not on the
  telephone twice. It is compressed by SBCL, not by the APK.
- **SBCL has the signals**, as its garbage collector stops threads with them and its errors are faults. Android calls the
  handler of Java first, which leaves to SBCL what did not happen in Java. The program runs in SDL's thread, since Java must
  know the thread that calls it. SBCL does not guard the stack of a thread that it did not make: `guard-stack` does.
- **Functions in C are found by name in `libmain.so`**, which SDL and OpenGL are linked to. Android looks only in the
  library that asks and what that needs, so the runtime is told which to ask.
- **A core that may be debugged is another core.** `image.lisp` is told which of the two it makes. For `debuggable = true`
  it loads Slynk with all that SLY has it load, `sb-sprof`, and `android/serve.lisp`. Otherwise it makes no core at all if
  the program has brought SLYNK or SB-SPROF itself, so that no app has them without saying so: the `android` check in
  `flake.nix` has a program that is refused. The look is taken when the core is saved, since a core made for a library
  has no top level, and `sbcl --core` cannot start it on the desk. `serve-sly` listens only if `RacletteActivity` gave
  it a port, which it does when Android too says that the app is debuggable.
- **Slynk does not get its debugger everywhere.** It would leave it there when SLY has gone, and then an error in any
  thread would end the program at a prompt that nobody sees. `debug-or-end-thread` asks `debugged-p` each time, and so
  does `start-program` before it ends the program for an error.
- **Android's C library keeps what it finds of a host in another order** than that of Linux, which this SBCL reads.
  `sb-bsd-sockets:get-host-by-name` therefore fails for every name. Slynk looks its own address up, so `numbered-host`
  answers in its place for that one call. A program that needs names must find another way.
- **Two mistakes of SBCL 2.6.9** are put right in `image.lisp`, where they are described. When nixpkgs has another version, see if
  they are still needed, and if the changes in `sbcl-android.nix` still apply; it fails if one does not.

## Fingers

SDL makes a mouse of the first finger, so all that knows the mouse works. `follow-finger` in `input.lisp` adds what a mouse does not
have: whether it has moved far enough to mean it, how fast, and for how long it rested. The interface asks each widget that
is held which way it is pulled, the `:pull` of `interact`; if the finger goes another way, the widget lets go, and the pane
scrolls. So a widget is not clicked by scrolling, and one that is made anew need not think of it.

A finger that has been lifted is at -1, -1, or what it was on last would look as if the mouse were over it. Its first event
may come in the frame before it is down, so that is done after a frame with `:mouse-up`, not whenever no finger is down.

## Lifetimes

A Lisp object is the truth, and what is on the graphics card is a cache of it. An `image`
has its pixels and a version number. Its texture remembers which version it holds and which
window it belongs to; if either is wrong when the image is drawn, it is uploaded.

A finalizer on the image puts the texture in a box, which the window's thread empties
between frames, since only that thread may call OpenGL. The program of a shader goes the same way. A texture
remembers the filter it was given too, which may change with no change to the pixels. The uniforms
that `with-shader` gives last as long as it does: the program remembers what each was before, and gives it
that again when a later `with-shader` does not name it. When the window closes, all textures
go with it, and what was drawn on canvases is first read back into their pixels. This is why
nothing in the interface is called `unload`.

## The window's loop

`run` gathers events, applies them to the `input`, calls the program's function and shows the
draw list. Events are lists, such as `(:mouse-down :left)`, the same from SDL and from a test.
`apply-event` in `input.lisp` documents them all.

An error in the function leaves the window open, with the restarts `retry-frame`, `skip-frame`
and `close-window`. The thread that called `run` makes every frame; other threads hand it work
with `call-in-window`, which only the window on the desktop takes up, at the beginning of a frame, where an error
in the work has the same restarts. What waits when the window closes is forgotten. Time spent putting an error
right is not made up for by the next frame, and the frame after a wait under `:idle` is a sixtieth of a second,
though the clock has gone on.

`frames-until` runs the same loop inside a frame. The frame around it keeps its draw list, and the
frames inside get one of their own, since the state of drawing, such as clips and transforms, is
in the draw list. They get an atlas of their own too, since the frame around has drawn with places in its
atlas, which must not be emptied. The cursor, the screenshots and what else the frame around asked for are
set aside and put back.

Sound is mixed at the end of each frame, a little more than will be heard before the next. A
`sound-stream` is a sound whose samples are only those that wait: its function is called for more
when a voice reaches their end, and those that were heard are dropped.

A program may have the loop instead: `own-loop.lisp` opens a window and leaves it to the program to ask for
events, draw and show. It uses the same parts, `begin-drawing`, `finish-drawing` and `take-events`, as `run` does. Time
passes, and work from other threads is done, when it asks for events; screenshots are taken when it shows.
Here is also the window without OpenGL, whose picture SDL puts on the screen, and a way out for samples
made in another thread. `run` does not fall back to the former, since its programs may have shaders and
shapes in space, which would be missing or too slow; it signals `no-opengl`.

`keep-picture` leaves out drawing and showing for one frame. Then nothing waits for the screen either, so
the loop rests for 8 ms instead.

## What a window keeps

What lasts from one frame to the next belongs to a window, so that a test can draw in a
window in memory while another window is open, in another thread, and neither sees the other.
The window has its input, its draw list and its atlas, and the voices that play in it: what a window in
memory plays nobody hears. The libraries above keep more: the
user interface where its panes are, the layout how far its boxes have scrolled. Each keeps
that in a variable of its own and names it with `keep-by-window`; `step-window` then binds the
variable, for the frame, to the value the window has of it.

The one window on the desktop is the exception: it uses the values the variables have
everywhere. So `load-layout` can be called before `run`, and a REPL can ask the open window's
user interface something, without a frame around the question. There are two locks, for the two lists that a
REPL adds to while the window takes from them: the work of `call-in-window` with the events of `post-event`,
and the voices that play. Of all else
that two threads could both change, either each has its own, or it is a table made for that, as the
widths of a font's characters are.

## The user interface

As in Dear ImGui, widgets are function calls, and the state kept between frames is small: panes
(windows, children, popups), which widget is active, what the keyboard goes to, and a hash
table for what single widgets remember.

- **Ids** are hashes of what a widget is called and what it is inside. Objects that are not
  strings, numbers, symbols or lists get a number in a weak table, so any object can be one.
  A part of a widget has the id of a keyword inside the widget's: `(make-id :popup id)`. A part of a pane, such
  as its title or an edge, has one that no widget in the pane can have: `part-id`. A list is gone through
  for a thousand conses and no more, so it may go in circles. A symbol is known by its name and its package,
  not by `sxhash` alone, to which `a` and `:a` may be the same.
- **Panes are forgotten** 600 frames after they were last there, but for windows, and the areas in them, that
  are known by a name that can be written. Those may be asked for again, by the program or from a file of the
  layout, and keep their places; a window behind a tab keeps how far its areas have scrolled. What was drawn
  in them is let go of. A pane that is known by an object would keep that object alive, so it is forgotten.
- **What a widget remembers is forgotten only under an object.** It is kept by its id, a number that does not say
  what it came of. So an id that an object went into, or that is inside one, is below zero, and what is remembered
  under such an id goes when nothing has asked for it in 36000 frames: not sooner, since a tree that was collapsed for
  a minute must find its nodes as they were. Under names that can be written it is kept, as where a window is.
  What single widgets remember has no time on it, and is kept.
- **For how long the mouse has been over a widget** is counted for the hot one, by its id, and for one that
  cannot be hot, such as text or a disabled button, by its place.
- **Which pane the mouse is over** is worked out once, at the start of a frame, from where
  panes were in the last. So a widget knows at once whether it is hovered.
- **Where the keyboard can go** is known at the end of a frame: each widget that can be used
  has left a `stop`, with its rectangle and the keys it wants for itself. `keys.lisp` then
  moves the keyboard, by the order of the stops for Tab and by where they are for the arrows. So
  a widget has nothing to do with it but call `interact`. `do-visible` makes one line more
  than is seen at each end, for the arrows to go to.
- **What is dragged** is one object, kept with the id of the widget it came from until the frame
  after the button is let go. So it does not matter which of the two widgets is made first.
- **Selecting many** works on the program's own sequence of what there is. So a range can go through
  lines that `do-visible` leaves out, and only the box drawn with the mouse needs to see
  the widgets.
- **Plots** count in double floats, and their ticks in rationals, until numbers become places on the
  screen. What the user has zoomed to is remembered; an axis that is not zoomed follows the values.
- **Each window has its own draw list,** put together in order of depth at the end, so windows can
  be made in any order.
- **Sizes that depend on contents** use those of the last frame. A window that fits its contents
  is not shown in its first frame.
- **Widgets that change something are macros over functions.** `(slider "x" place 0 1)` calls
  `%slider` with the value and gets the new one back; `define-place-widget` makes both. The
  forms in a place are evaluated once, as `setf` has it: `place-parts` sees to that, for these
  and for `:open` and `:sort`.
- **What is drawn can be moved.** Text is centred on a line when the line's height is known,
  and the ground of a table's row is filled in when the row is. The draw list has three
  functions for that, and the user interface no other knowledge of it.
- **The dock** is a tree of splits and leaves that is written as a list. Dragging changes
  the tree; `dock-space` gives each leaf its rectangle. A tab changes places with the one beside it when the
  mouse is past the middle of that one, so that they do not change back.
- **A file of the layout** is one list: the dock, and for each window that floats its name, place and size,
  and after those `:collapsed` and `:fits`. Only names that can be written are in it.

## The layout

`layout.lisp` keeps to Clay's algorithm, whose steps are listed at the top of the file. It
differs in that it draws at once, instead of giving back a list of commands, and in that boxes
know their parents by a dynamic variable instead of a global stack.

- **A box is known by a number,** made of its name, or of the number of the box around it and its place there.
  The two are mixed as a hash would, so that boxes beside each other have numbers far apart. A name is hashed
  here and not by `sxhash`, which may leave out the end of a list.
- **What is remembered of a box** is where it was drawn, for the mouse, and how far it has scrolled. It is
  forgotten 600 frames after the box was last drawn or laid out; a box that scrolls is laid out also when it is
  out of view.
- **Floating boxes lie in layers,** one each, in the order they are drawn: by `:z`, then by when they were
  made. The layers are counted through all the layouts of a frame, and the mouse is over the highest one only,
  which is found in one frame and used in the next.
- **A floating box is placed after the box it floats from,** whichever was made first.
- **What a layout cannot make sense of it warns of once,** since it would be said again in every frame: a name
  that two boxes have, a box to float from that is not there.
- **A finger pulls one box,** which belongs to one layout, and only that layout moves it.

## Formats

PNG and WAV are read and written, and TrueType is read, by code here, because the formats
are small and stable and any library for them would be a dependency to keep up. Compressed
music, JPEG and hinted or variable fonts are not: `InterVariable.ttf` is drawn in its default shape.

A file that is cut short or damaged gives the condition of its kind, `bad-image`, `bad-sound` or
`bad-font`, and soon: no file is given more room than its size can account for, and every read of a
font is compared with its length, since a page and an app are compiled without checks. A font is
looked at when it is loaded only as far as its tables; a damaged glyph is found when it is first drawn.

## Testing

The tests need neither SDL nor a display. They draw offscreen, click, type, and look at
pixels and values. Each window in memory begins with an empty user interface, so no test
has to tidy up after another. They also run every example, compile and run the code in the documentation,
and check that everything exported has a docstring. `nix flake check` adds OpenGL, on Mesa's
software driver, and the saved executable.
