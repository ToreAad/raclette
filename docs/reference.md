# Reference

Everything raclette exports, with its docstring. `just reference` writes this
file from the source. In Emacs, `C-c C-d d` shows the same text and `M-.` goes to
the definition.

## raclette

Windows, input, drawing, text, images and sound.

### The window and its loop

```lisp
(run function &key (title "raclette") (width 800) (height 450) (resizable t) fps (vsync t) idle (samples 4)) ; function
```

```text
Open a window and call FUNCTION, of no arguments, for each frame, until the
window is closed. FUNCTION draws the whole window every time. Give the name of a
function, as in (run 'frame), and it can be redefined while the window is open.

TITLE, WIDTH, HEIGHT and RESIZABLE are about the window. FPS limits the frames
drawn a second; with VSYNC the screen does. IDLE, for tools more than for games,
draws only when something happens or REQUEST-FRAME was called. SAMPLES smooths
edges in space.

RUN returns when the window closes, as it also does when the system asks the
program to stop; in a web page it returns at once, and the
page draws the frames. On macOS it must be called in the first
thread of the process; START calls it in a new one.
```

```lisp
(start function &rest options) ; function
```

```text
Call RUN in a new thread, so that the REPL stays free, and return the thread.
```

```lisp
(with-window (&rest options &key &allow-other-keys) &body body) ; macro
```

```text
Open a window and run BODY for each frame. OPTIONS are those of RUN. Good for
trying something out; RUN with the name of a function lets it be redefined.
```

```lisp
(close-window &optional (window (the-window))) ; function
```

```text
Close the window after this frame; or at once, if it is from OPEN-WINDOW.
```

```lisp
(call-in-window function) ; function
```

```text
Have FUNCTION called in the thread of the window on the desktop, at the beginning
of its next frame. Use it from a REPL to change what the frames also change. An error
in FUNCTION can be put right as one in a frame can.
```

```lisp
(request-frame &optional (count 1)) ; function
```

```text
Draw COUNT more frames though nothing happens: for a window run with :IDLE. Another thread,
which has something new to show, asks the window on the desktop.
```

```lisp
(frames-until function) ; function
```

```text
Draw frames with FUNCTION until it returns true, and return that; or nil if the window closes first.
This is for waiting inside a frame, as for the answer to a question or in a debugger: the frame that
calls it stops there, the window lives on, and then the frame goes on with what it had drawn. Call it
outside WITH-UI if FUNCTION uses that. It does not work in a web page, where a frame has to end before
anything can happen.
```

```lisp
retry-frame ; restart
```

```text
Draw the frame again, when its function has been mended.
```

```lisp
skip-frame ; restart
```

```text
Give up this frame and go on with the next.
```

```lisp
(window-width &optional (window (the-window))) ; function
```

```text
The width of the window.
```

```lisp
(window-height &optional (window (the-window))) ; function
```

```text
The height of the window.
```

```lisp
(window-density &optional (window (the-window))) ; function
```

```text
How many pixels of the screen there are to a unit of the window: 2 on many laptops.
```

```lisp
(window-title &optional (window (the-window))) ; function
```

```text
The title of the window. Setf-able.
```

```lisp
(window-focused-p) ; function
```

```text
True while the keyboard goes to the window.
```

```lisp
(fullscreen-p &optional (window (the-window))) ; function
```

```text
True while the window fills the screen. Setf-able.
```

```lisp
(resize-window width height &optional (window (the-window))) ; function
```

```text
Ask for the window to be WIDTH by HEIGHT. Its size changes when the desktop has done so.
```

```lisp
(mouse-captured-p) ; function
```

```text
True while the mouse is hidden and kept in the window, so that MOUSE-DX and
MOUSE-DY go on without end, as for looking around in a game. Setf-able.
```

```lisp
(set-cursor cursor &optional (window (the-window))) ; function
```

```text
Show the mouse as CURSOR for this frame: :DEFAULT :TEXT :WAIT :CROSSHAIR
:POINTER :MOVE :NOT-ALLOWED :RESIZE-X :RESIZE-Y :RESIZE-NWSE :RESIZE-NESW or :NONE.
In a window from OPEN-WINDOW, it stays so until this is called again.
```

```lisp
(clipboard &optional (window (the-window))) ; function
```

```text
The text on the clipboard. Setf-able.
```

```lisp
(expect-text x y width height &optional (kind :text)) ; function
```

```text
Say that in this frame text can be typed, and shown in the rectangle. On a telephone the keyboard is on the
screen as long as this is called in each frame, and what is in the rectangle is kept in view above it; a desktop
has a keyboard already. KIND is :TEXT, :LINES for more than one line, :NUMBER or :PASSWORD. The fields of raclette.ui
do this themselves.
```

```lisp
(expect-back) ; function
```

```text
Say that Escape has something to do in this frame, such as to close a menu. The back button of a telephone is
then Escape in the next frame. Otherwise it closes the window. raclette.ui does this itself.
```

```lisp
(share-file path &key (type "application/octet-stream") (title "") (window (the-window))) ; function
```

```text
Let the user send a copy of the file at PATH to another program, such as one for mail or for files kept on the
net, with TITLE over the choice of them. TYPE is what the file holds, as a MIME type. True on Android; elsewhere nothing
happens, and it returns nil.
```

```lisp
(choose-file &optional (window (the-window))) ; function
```

```text
Let the user choose a file from what Android has, which may be on the net. A copy of it with the same name comes
as if it was dropped on the window, in DROPPED-FILES and as an event, when it has been fetched. There is no file at that
path if it could not be read, and it is gone when the next one is chosen. True on Android; elsewhere nothing
happens, and it returns nil.
```

```lisp
(elapsed-time) ; function
```

```text
Seconds since the window opened, a double float.
```

```lisp
(frame-time) ; function
```

```text
Seconds since the last frame.
```

```lisp
(frame-count) ; function
```

```text
How many frames were drawn before this one.
```

```lisp
(fps) ; function
```

```text
Frames drawn a second, on average over the last 60.
```

```lisp
(save-screenshot path) ; function
```

```text
Write what the window shows after this frame to the PNG file PATH.
```

```lisp
(keep-picture) ; function
```

```text
Show the last picture for one frame more: what this frame draws is not seen. For a program that finds
that it has nothing new to show, which spares the graphics card, and in a web page most of the work.
```

```lisp
no-sdl ; condition
```

```text
The SDL3 library was not found.
```

```lisp
no-opengl ; condition
```

```text
This machine has no OpenGL 3.3, which RUN needs. OPEN-WINDOW can do without.
```

### Drawing without a window

```lisp
(with-image (width height &key (density 1)) &body body) ; macro
```

```text
Draw BODY on a new image of WIDTH by HEIGHT and return the image. This needs
no window, display or library, so it works in tests and scripts.
```

```lisp
(make-offscreen-window width height &key (density 1)) ; function
```

```text
A window that is only an image in memory, drawn without a graphics card. Use
FRAME to draw in it. What raclette.ui and raclette.layout remember, they
remember for each such window apart.
```

```lisp
(frame window function &rest events) ; function
```

```text
Draw a frame of the offscreen WINDOW with FUNCTION, after EVENTS, and return
its image, which the next frame draws over. An event is a list such as
(:mouse-move 10 20), (:mouse-down :left) or (:key-down :a): see APPLY-EVENT.
A sixtieth of a second passes each time.
```

### A loop of one's own

```lisp
(open-window &key (title "raclette") (width 800) (height 450) (resizable t) (vsync t) (samples 4) in-pixels software) ; function
```

```text
Open a window and return it, for a program that has its own loop: see WINDOW-EVENTS, BEGIN-DRAWING,
WITH-DRAWING and SHOW-WINDOW, and CLOSE-WINDOW at the end. RUN is simpler, when it will do.

The options are those of RUN, and two more. IN-PIXELS makes a unit of the window a pixel of the screen,
however small they are. SOFTWARE draws without the graphics card, slowly, as is also done on a machine
without OpenGL 3.3.
```

```lisp
(window-events window &optional (seconds 0)) ; function
```

```text
What happened to WINDOW since the last call, in the order it happened, as EVENTS has it. With SECONDS,
wait that long for something. Besides those of EVENTS there are (:close), when the user wants the window
closed, (:resize width height density), (:focus), (:exposed), when it should be shown again, and
(:sound-device-added).
```

```lisp
(post-event window event) ; function
```

```text
Have EVENT happen to WINDOW, as if the user did it. An event is a list such as (:key-down :a) or
(:close): docs/testing.md lists them. For tests and demonstrations.
```

```lisp
(begin-drawing window) ; function
```

```text
Forget what has been drawn in WINDOW, a window from OPEN-WINDOW or MAKE-OFFSCREEN-WINDOW, to draw it anew.
Begin with CLEAR: what was there before may be gone, or not.
```

```lisp
(with-drawing (window) &body body) ; macro
```

```text
Draw BODY in WINDOW, which is from OPEN-WINDOW or MAKE-OFFSCREEN-WINDOW, on top of what has been drawn there
since BEGIN-DRAWING. It is seen when SHOW-WINDOW is called.
```

```lisp
(show-window window) ; function
```

```text
Show what has been drawn in WINDOW since BEGIN-DRAWING. More can be drawn on top of it, and shown again.
```

```lisp
(window-image window) ; function
```

```text
An image of what has been drawn in WINDOW since BEGIN-DRAWING, whether it has been shown or not. That of a
window in memory is the one it always draws on, so copy it to keep it.
```

```lisp
(window-information window) ; function
```

```text
What WINDOW, from OPEN-WINDOW, is made with: a plist of :VIDEO, what SDL calls the desktop, such as "wayland",
:RENDERER, the name of what draws, and :SOFTWARE, true if that is raclette itself.
```

```lisp
sound-output ; type
```

```text
A way out for samples: see OPEN-SOUND-OUTPUT.
```

```lisp
(open-sound-output &key (rate +sample-rate+) (channels 2)) ; function
```

```text
A way to play samples as they are made, RATE a second for each of CHANNELS; or nil if there is no sound
device, and then there may be one after the event (:sound-device-added). Give it samples with QUEUE-SAMPLES, from
any thread, and often enough that some always wait. It follows the user from the loudspeakers to the
headphones by itself. Open it after the window, and close it before.
```

```lisp
(sound-output-rate instance) ; function
```

```text
How many samples of each channel are played a second.
```

```lisp
(sound-output-device output) ; function
```

```text
What SDL calls the sound system that OUTPUT plays on, such as "pipewire".
```

```lisp
(queue-samples output samples &optional (end (length samples))) ; function
```

```text
Play SAMPLES, a (simple-array (signed-byte 16) (*)), or those before END, on OUTPUT after those that wait. With
several channels, a sample of each comes in turn.
```

```lisp
(queued-samples output) ; function
```

```text
How many samples of each channel wait to be heard on OUTPUT.
```

```lisp
(clear-samples output) ; function
```

```text
Forget the samples that wait on OUTPUT.
```

```lisp
(close-sound-output output) ; function
```

```text
Stop OUTPUT at once.
```

### Input

```lisp
(key-down-p key) ; function
```

```text
True while KEY is held. A key is a keyword: :A, :Ø, :5, :SPACE, :LEFT, :F1, :SHIFT.
```

```lisp
(key-pressed-p key &key repeat) ; function
```

```text
True in the frame in which KEY goes down, and with REPEAT, also each time it
repeats while held.
```

```lisp
(key-released-p key) ; function
```

```text
True in the frame in which KEY comes up.
```

```lisp
(typed-text) ; function
```

```text
The text typed since the last frame, as the keyboard layout has it.
```

```lisp
(mouse-x) ; function
```

```text
How far from the left of the window the mouse is.
```

```lisp
(mouse-y) ; function
```

```text
How far from the top of the window the mouse is.
```

```lisp
(mouse-dx) ; function
```

```text
How far to the right the mouse moved since the last frame.
```

```lisp
(mouse-dy) ; function
```

```text
How far down the mouse moved since the last frame.
```

```lisp
(mouse-wheel) ; function
```

```text
How far the wheel turned since the last frame: away from the user and to the
right, as values.
```

```lisp
(mouse-down-p &optional (button :left)) ; function
```

```text
True while BUTTON is held: :LEFT, :RIGHT, :MIDDLE, :BACK or :FORWARD.
```

```lisp
(mouse-pressed-p &optional (button :left)) ; function
```

```text
True in the frame in which BUTTON goes down.
```

```lisp
(mouse-released-p &optional (button :left)) ; function
```

```text
True in the frame in which BUTTON comes up.
```

```lisp
(double-clicked-p &optional (button :left)) ; function
```

```text
True in the frame in which BUTTON goes down for the second time in a double click.
```

```lisp
(dropped-files) ; function
```

```text
The paths of files dropped on the window since the last frame.
```

```lisp
(events) ; function
```

```text
What happened since the last frame, in the order it happened: a list of lists such as (:key-down :a),
(:key-down :a t) when the key repeats, (:text "a") and (:mouse-down :left). An editor needs this, where a key
and the letters typed before and after it may come in one frame. docs/testing.md lists the events.
```

```lisp
(pointer-kind) ; function
```

```text
What last moved or pressed the mouse: :MOUSE, :PEN or :TOUCH. A finger needs larger things to press, and
does not hover.
```

```lisp
(fingers) ; function
```

```text
The fingers on the screen, the one that came down first first: a list of (id x y). The id is a finger's as long
as it is down. For a game with buttons on the screen, of which two can be held at once; what needs only one finger can
use the mouse, which the first finger is too.
```

```lisp
(gamepads) ; function
```

```text
The numbers of the gamepads that are connected.
```

```lisp
(gamepad-down-p button &optional id) ; function
```

```text
True while BUTTON is held on the gamepad ID, or on the first one. Buttons are
:SOUTH :EAST :WEST :NORTH :BACK :GUIDE :START :LEFT-STICK :RIGHT-STICK
:LEFT-SHOULDER :RIGHT-SHOULDER :UP :DOWN :LEFT :RIGHT.
```

```lisp
(gamepad-pressed-p button &optional id) ; function
```

```text
True in the frame in which BUTTON goes down on the gamepad ID, or the first one.
```

```lisp
(gamepad-axis axis &optional id) ; function
```

```text
Where AXIS is, -1 to 1, on the gamepad ID, or the first one; 0 without one.
Axes are :LEFT-X :LEFT-Y :RIGHT-X :RIGHT-Y :LEFT-TRIGGER :RIGHT-TRIGGER.
```

### Colours

```lisp
NIL ; NIL
```

```text
NIL
```

```lisp
(rgba red green blue &optional (alpha 255)) ; function
```

```text
The colour with these components, integers from 0 to 255.
```

```lisp
(hsv hue saturation value &optional (alpha 255)) ; function
```

```text
The colour with HUE in degrees and SATURATION and VALUE from 0 to 1.
```

```lisp
(color-hsv color) ; function
```

```text
The hue (degrees), saturation and value (0 to 1) of COLOR, as three values.
```

```lisp
(red color) ; function
```

```text
The red component of COLOR, 0 to 255.
```

```lisp
(green color) ; function
```

```text
The green component of COLOR, 0 to 255.
```

```lisp
(blue color) ; function
```

```text
The blue component of COLOR, 0 to 255.
```

```lisp
(alpha color) ; function
```

```text
The alpha component of COLOR, 0 (clear) to 255.
```

```lisp
(fade color amount) ; function
```

```text
COLOR with its alpha multiplied by AMOUNT, 0 to 1.
```

```lisp
(mix a b amount) ; function
```

```text
The colour AMOUNT (0 to 1) of the way from A to B.
```

Constants: `+light-gray+`, `+gray+`, `+dark-gray+`, `+yellow+`, `+gold+`, `+orange+`, `+pink+`, `+red+`, `+maroon+`, `+green+`, `+lime+`, `+dark-green+`, `+sky-blue+`, `+blue+`, `+dark-blue+`, `+purple+`, `+violet+`, `+dark-purple+`, `+beige+`, `+brown+`, `+dark-brown+`, `+white+`, `+black+`, `+blank+`, `+magenta+`, `+ray-white+`.

### Shapes

```lisp
(clear color) ; function
```

```text
Fill the window, or the canvas being drawn on, with COLOR.
```

```lisp
(draw-pixel x y color) ; function
```

```text
Fill the unit square at X, Y with COLOR.
```

```lisp
(draw-line x1 y1 x2 y2 color &key (thickness 1)) ; function
```

```text
Draw a straight line.
```

```lisp
(draw-lines points color &key (thickness 1) closed) ; function
```

```text
Draw a line through POINTS, a sequence x1 y1 x2 y2 ... of numbers. If CLOSED,
it goes back to the first point.
```

```lisp
(draw-curve x1 y1 cx1 cy1 cx2 cy2 x2 y2 color &key (thickness 1)) ; function
```

```text
Draw a cubic Bezier curve from X1, Y1 to X2, Y2 with two control points.
```

```lisp
(draw-rectangle x y width height color &key (radius 0) outline (rotation 0) origin) ; function
```

```text
Draw a rectangle with its top left corner at X, Y.
RADIUS rounds the corners: a number, or a list of four, clockwise from the top
left. OUTLINE, a thickness, draws a line just inside the edge instead of
filling; one half as thick as the rectangle, or more, is all of it. ROTATION turns
the rectangle clockwise, in degrees, around ORIGIN, a point (x y) in the rectangle,
which is then what is placed at X, Y. A WIDTH or HEIGHT below zero goes left or up.
```

```lisp
(draw-gradient x y width height top-left top-right bottom-right bottom-left) ; function
```

```text
Fill a rectangle with a colour at each corner and blends between them.
```

```lisp
(draw-circle x y radius color &key outline (start 0) (end 360)) ; function
```

```text
Draw a circle around X, Y, or the slice of it from START to END degrees,
clockwise from the direction of the x axis. OUTLINE, a thickness, draws a line
just inside the edge instead: a ring, or an arc.
```

```lisp
(draw-ellipse x y radius-x radius-y color &key outline) ; function
```

```text
Draw an ellipse around X, Y. OUTLINE is as for DRAW-CIRCLE.
```

```lisp
(draw-triangle x1 y1 x2 y2 x3 y3 color &key outline) ; function
```

```text
Draw a triangle; its corners may come in either order. OUTLINE, a thickness,
draws a line along its edges instead of filling it.
```

```lisp
(draw-polygon x y sides radius color &key (rotation 0) outline) ; function
```

```text
Draw a regular polygon around X, Y with its first corner at ROTATION degrees.
```

```lisp
(path-begin) ; function
```

```text
Start a new path, with no points.
```

```lisp
(path-to x y) ; function
```

```text
Add the point X, Y to the path.
```

```lisp
(path-arc x y radius start end) ; function
```

```text
Add an arc around X, Y to the path, from START to END degrees. Degrees go
clockwise from the direction of the x axis.
```

```lisp
(path-curve x1 y1 x2 y2 x y) ; function
```

```text
Add a cubic Bezier curve to the path, from its last point to X, Y, with the
control points X1, Y1 and X2, Y2.
```

```lisp
(path-rectangle x y width height &optional (radius 0)) ; function
```

```text
Add a rectangle to the path. RADIUS rounds its corners: a number, or a list
of four, for the top left, top right, bottom right and bottom left.
```

```lisp
(fill-path color) ; function
```

```text
Fill the path with COLOR and start a new one. The path may have dents, but must not
cross itself.
```

```lisp
(stroke-path color &key (thickness 1) closed) ; function
```

```text
Draw a line of COLOR along the path and start a new one. If CLOSED, the line
goes back to where it began. Corners are pointed, but very sharp ones are blunt.
```

### How things are drawn

```lisp
(with-transform (&key (x 0) (y 0) (rotation 0) (scale 1)) &body body) ; macro
```

```text
Draw BODY scaled by SCALE, then turned clockwise by ROTATION degrees, then
moved by X, Y.
```

```lisp
(with-matrix (matrix) &body body) ; macro
```

```text
Draw BODY with every point moved by MATRIX first. These nest: the inner
matrix acts before the outer one.
```

```lisp
(with-clip (x y width height) &body body) ; macro
```

```text
Draw BODY only inside the rectangle, and inside any WITH-CLIP around this one. Under a rotation it
is the upright rectangle around the one given.
```

```lisp
(with-blend (mode) &body body) ; macro
```

```text
Draw BODY mixed with what is there by MODE: :ALPHA (over it, the usual way),
:ADD (as light), :MULTIPLY (as a filter, which lets through all where it is clear) or :REPLACE,
which puts what is drawn there instead, also where that is clear.
```

```lisp
canvas ; type
```

```text
An image to draw on: see MAKE-CANVAS.
```

```lisp
(make-canvas width height &key (filter :linear)) ; function
```

```text
A canvas: an image that WITH-CANVAS draws on, and that is itself drawn with
DRAW-IMAGE. It keeps what is on it from one frame to the next.

While a window is open on the desktop, what is drawn on a canvas is on the
graphics card, and the canvas's own pixels are not kept in step: read it with
CANVAS-IMAGE, not PIXEL, and do not set its pixels, since TOUCH would put those
in place of what was drawn. When the window closes, the pixels are brought up
to date.
```

```lisp
(with-canvas (canvas) &body body) ; macro
```

```text
Draw BODY on CANVAS instead of the window. The canvas has its own
coordinates, with 0, 0 in its top left corner.
```

```lisp
(canvas-image canvas) ; function
```

```text
A new image of what was on CANVAS when the last frame was shown. This is how to
read a canvas while a window is open: see MAKE-CANVAS.
```

```lisp
shader ; type
```

```text
What each pixel is coloured by: SOURCE is GLSL with a function

  vec4 effect(vec4 color, sampler2D image, vec2 uv, vec2 position)

where color is the colour drawn with, image and uv say where in the image drawn
this is, and position is the place in the window. The uniforms time (seconds)
and resolution (the size of the window) are there to use; others are declared in
SOURCE and given values by WITH-SHADER. Set SHADER-SOURCE to change it.
```

```lisp
(make-shader source) ; function
```

```text
A shader from its source: see the type SHADER.
```

```lisp
(shader-source instance) ; function
```

```text
The GLSL of the shader. When it is set, the shader is compiled anew before it is next used.
```

```lisp
(with-shader (shader &rest uniforms) &body body) ; macro
```

```text
Colour what BODY draws by SHADER. UNIFORMS are names and values, as in
(with-shader (glow :strength 0.5 :center '(10 20)) ...): numbers, lists of two to
four numbers, vec3s and matrices; they last as long as BODY. Offscreen windows draw as if without it.
```

```lisp
shader-error ; condition
```

```text
The graphics card did not accept the source of a shader.
```

### Images

```lisp
image ; type
```

```text
A picture: WIDTH times HEIGHT colours in PIXELS, row by row from the top.
```

```lisp
(make-image width height &key (color +blank+) (filter :linear)) ; function
```

```text
A new image filled with COLOR. FILTER says how it looks when it is drawn
larger or smaller than it is: :LINEAR blends pixels, :NEAREST keeps their edges.
```

```lisp
(generate-image width height function &key (filter :linear)) ; function
```

```text
An image in which the colour at X, Y is what FUNCTION returns for X and Y.
```

```lisp
(load-image path &key (filter :linear)) ; function
```

```text
The image in the PNG file PATH. FILTER is as for MAKE-IMAGE.
```

```lisp
(save-image image path) ; function
```

```text
Write IMAGE to the PNG file PATH, over any file there, and return PATH.
```

```lisp
bad-image ; condition
```

```text
The data given to an image reader is damaged or of an unknown kind.
```

```lisp
(image-width instance) ; function
```

```text
How many pixels wide the image is.
```

```lisp
(image-height instance) ; function
```

```text
How many pixels high the image is.
```

```lisp
(image-pixels instance) ; function
```

```text
The colours of the image, row by row from the top. Call TOUCH after changing them.
```

```lisp
(image-filter instance) ; function
```

```text
How the image looks when it is scaled: :LINEAR is smooth, :NEAREST keeps the pixels. Setf-able.
```

```lisp
(pixel image x y) ; function
```

```text
The colour of IMAGE at column X, row Y; clear outside the image. Setf-able.
X and Y may be any numbers, as the place of the mouse: the pixel is the one they are in.
```

```lisp
(touch image) ; function
```

```text
Tell raclette that the pixels of IMAGE have changed, and return IMAGE.
Needed after writing to IMAGE-PIXELS; (setf pixel) and the functions here do it.
```

```lisp
(copy-image image) ; function
```

```text
A new image with the same pixels as IMAGE.
```

```lisp
(crop-image image x y width height) ; function
```

```text
A new image: the WIDTH by HEIGHT pixels of IMAGE from X, Y.
```

```lisp
(flip-image image &key horizontal vertical) ; function
```

```text
A new image: IMAGE mirrored left to right, top to bottom, or both.
```

```lisp
(resize-image image width height) ; function
```

```text
A new image: IMAGE scaled to WIDTH by HEIGHT. Each new pixel is the mean of
the ones it covers, or with the filter :NEAREST, the one in their middle.
```

```lisp
(map-image function image) ; function
```

```text
A new image with FUNCTION applied to every colour of IMAGE.
```

```lisp
(blit source target x y) ; function
```

```text
Draw the image SOURCE into the image TARGET with its corner at X, Y.
```

```lisp
(draw-image image x y &key width height source (rotation 0) origin (tint +white+)) ; function
```

```text
Draw IMAGE with its top left corner at X, Y.
WIDTH and HEIGHT are the size to draw it at; if only one is given, the shape is
kept. SOURCE, a list (x y width height), picks a part of the image, for sheets
of sprites; a negative width or height there mirrors it. ROTATION and ORIGIN
are as for DRAW-RECTANGLE. The colours are multiplied by TINT.
```

### Text

```lisp
font ; type
```

```text
A font, from LOAD-FONT.
```

```lisp
(load-font source &key fallback) ; function
```

```text
The font in SOURCE, the path of a TrueType file (.ttf) or its contents as a
vector of octets. FALLBACK is a font to take missing characters from.
```

```lisp
(font-covers-p font char) ; function
```

```text
True if FONT, or the one it falls back on, has a picture of CHAR.
```

```lisp
bad-font ; condition
```

```text
The data given to LOAD-FONT is not a TrueType font raclette can read. LOAD-FONT signals
it, and so does drawing or measuring a glyph that is damaged.
```

```lisp
*font* ; variable
```

```text
The font text is drawn in when no other is given: Inter.
```

```lisp
*mono-font* ; variable
```

```text
A font in which all characters have the same width: JetBrains Mono.
```

```lisp
(draw-text string x y color &key (size 20) (font *font*) (start 0) end (advance 0)) ; function
```

```text
Draw STRING with the top left corner of its first line at X, Y. A newline
starts a new line. START and END pick a part of the string. ADVANCE sets how far it
is from one character to the next, for text in cells of whole pixels; at 0 the font
does. Returns the x at which the last line ends.
```

```lisp
(measure-text string &key (size 20) (font *font*)) ; function
```

```text
The width and height of STRING, which may have several lines, as values.
```

```lisp
(text-width string &key (size 20) (font *font*) (start 0) end) ; function
```

```text
How wide STRING is, or the part of it from START to END, taken as one line.
```

```lisp
(line-height &key (size 20) (font *font*)) ; function
```

```text
The distance between two lines of text.
```

```lisp
(wrap-text string width &key (size 20) (font *font*)) ; function
```

```text
STRING broken between words into lines no wider than WIDTH: a list of
strings. A word that is wider than that has a line to itself.
```

### Space

```lisp
(vec3 x y z) ; function
```

```text
The point or direction X, Y, Z. A vec3 never changes.
```

```lisp
(vec3-x instance) ; function
```

```text
How far to the right the vec3 is.
```

```lisp
(vec3-y instance) ; function
```

```text
How far up the vec3 is.
```

```lisp
(vec3-z instance) ; function
```

```text
How far towards one the vec3 is.
```

```lisp
(v+ &rest vectors) ; function
```

```text
The sum of VECTORS.
```

```lisp
(v- a &optional b) ; function
```

```text
A minus B, or A turned around if there is no B.
```

```lisp
(v* v factor) ; function
```

```text
V with every component multiplied by FACTOR.
```

```lisp
(v-dot a b) ; function
```

```text
The dot product of A and B.
```

```lisp
(v-cross a b) ; function
```

```text
The cross product of A and B: a direction at right angles to both.
```

```lisp
(v-length v) ; function
```

```text
The length of V.
```

```lisp
(v-normalize v) ; function
```

```text
V scaled to length 1; a V of length 0 is returned as it is.
```

```lisp
(v-lerp a b amount) ; function
```

```text
The point AMOUNT (0 to 1) of the way from A to B.
```

```lisp
(mat4 &rest rows) ; function
```

```text
A matrix from its sixteen elements, written row by row.
```

```lisp
(mat4-identity) ; function
```

```text
The matrix that moves nothing.
```

```lisp
(mat4* a b) ; function
```

```text
The matrix that does B, then A.
```

```lisp
(mat4-translate x y z) ; function
```

```text
The matrix that moves by X, Y, Z.
```

```lisp
(mat4-scale x y z) ; function
```

```text
The matrix that scales by X, Y, Z.
```

```lisp
(mat4-rotate degrees axis) ; function
```

```text
The matrix that turns DEGREES around the direction AXIS.
```

```lisp
(mat4-orthographic left right bottom top near far) ; function
```

```text
The projection of a box in space to the screen, without perspective.
```

```lisp
(mat4-perspective degrees aspect near far) ; function
```

```text
The perspective projection with a vertical field of view of DEGREES.
```

```lisp
(mat4-look-at eye target up) ; function
```

```text
The view from EYE towards TARGET, with UP upwards. Straight along UP, it is as if one had bowed down, or back.
```

```lisp
(mat4-invert matrix) ; function
```

```text
The matrix that undoes MATRIX. Signals DIVISION-BY-ZERO if none does. A matrix whose rows depend on
each other only until they are rounded to single floats has one, of very large numbers.
```

```lisp
(transform-point matrix point) ; function
```

```text
The point MATRIX moves the vec3 POINT to, divided by its w.
```

```lisp
camera ; type
```

```text
An eye at POSITION that looks at TARGET, with UP upwards. VIEW is how many
degrees it sees from top to bottom, or if ORTHOGRAPHIC, how many units.
```

```lisp
(make-camera &key (position (vec3 10 10 10)) (target (vec3 0 0 0)) (up (vec3 0 1 0)) (view 45.0) (near 0.05) (far 1000.0) orthographic) ; function
```

```text
A camera at POSITION that looks at TARGET, with UP upwards. VIEW is how many
degrees it sees from top to bottom, or if ORTHOGRAPHIC, how many units. What is
nearer than NEAR or farther than FAR is not drawn.
```

```lisp
(camera-position instance) ; function
```

```text
Where the camera is, a vec3. Setf-able.
```

```lisp
(camera-target instance) ; function
```

```text
What the camera looks at, a vec3. Setf-able.
```

```lisp
(camera-up instance) ; function
```

```text
The direction that is up for the camera, a vec3. Setf-able.
```

```lisp
(camera-view instance) ; function
```

```text
How many degrees the camera sees from top to bottom, or units if it is orthographic. Setf-able.
```

```lisp
(orbit-camera camera &key (turn 0) (tilt 0) (zoom 1)) ; function
```

```text
Move CAMERA around its target: TURN degrees to the side, TILT degrees up,
and ZOOM times as far away, but never all the way to it. Returns CAMERA.
```

```lisp
(with-camera-3d (camera &key light) &body body) ; macro
```

```text
Draw BODY in space, as CAMERA sees it. LIGHT, a vec3 that points to where
light comes from, shades the sides of what is drawn; without it all sides have
their full colour. In here y goes up; WITH-MATRIX moves what is drawn.
```

```lisp
(draw-line-3d from to color) ; function
```

```text
Draw a line one pixel wide between two points in space.
```

```lisp
(draw-triangle-3d a b c color) ; function
```

```text
Fill the triangle between three points in space.
```

```lisp
(draw-grid slices spacing &key (color #xB4B4B4FF) (axis-color #x808080FF)) ; function
```

```text
Draw a square grid on the floor, y = 0, around the middle of space, with
SLICES squares of SPACING along each side.
```

```lisp
(draw-plane center width depth color) ; function
```

```text
Fill a rectangle on the floor around the point CENTER.
```

```lisp
(draw-cube center width height depth color &key outline) ; function
```

```text
Draw a box around the point CENTER. If OUTLINE, draw only its edges.
```

```lisp
(draw-sphere center radius color &key (rings 16) (slices 24)) ; function
```

```text
Draw a ball around the point CENTER, made of RINGS by SLICES squares: at least 2 by 3.
```

```lisp
(draw-cylinder base top-radius bottom-radius height color &key (slices 24)) ; function
```

```text
Draw a cylinder, or with a TOP-RADIUS of 0 a cone, that stands on the point BASE. It has SLICES sides, at least 3.
```

```lisp
mesh ; type
```

```text
A shape in space made of triangles. POINTS and NORMALS hold vec3s, COORDINATES
places in an image from 0 to 1 (u v); each three elements of TRIANGLES are
numbers of points.
```

```lisp
(make-mesh points triangles &key normals coordinates) ; function
```

```text
A mesh with the vec3s POINTS and, for each triangle, three indices in
TRIANGLES. NORMALS, one vec3 for each point, are worked out if not given.
```

```lisp
(load-mesh path) ; function
```

```text
The mesh in the Wavefront file PATH (.obj). Materials are not read.
```

```lisp
(draw-mesh mesh color &key image) ; function
```

```text
Draw MESH in COLOR, or with IMAGE on it, tinted by COLOR.
```

```lisp
(space-to-screen point camera) ; function
```

```text
Where CAMERA sees the vec3 POINT: x and y in the window, or nil if it is behind.
```

```lisp
(screen-ray x y camera) ; function
```

```text
The line into space from the point X, Y of the window: where it starts and
its direction, two vec3s, as values. Give it the mouse to find what is pointed at.
```

```lisp
(ray-hits-sphere origin direction center radius) ; function
```

```text
How far along the ray it meets the ball, in lengths of DIRECTION, or nil.
```

```lisp
(ray-hits-cube origin direction center width height depth) ; function
```

```text
How far along the ray it meets the box, in lengths of DIRECTION, or nil.
```

### Sound

```lisp
sound ; type
```

```text
Something to play: samples from -1 to 1, left and right in turn, 48000 of
each a second.
```

```lisp
(make-sound seconds function) ; function
```

```text
A sound of SECONDS. FUNCTION gets the time in seconds and returns the sample
then, from -1 to 1, or two values for left and right.
```

```lisp
(make-sound-stream function &key (rate +sample-rate+) (channels 1)) ; function
```

```text
A sound that FUNCTION makes while it plays, for music or a synthesizer. FUNCTION, of no arguments,
returns the next samples, as many as it likes, or nil when the sound is over: a vector of numbers from
-1 to 1, or of the type (signed-byte 16). RATE is how many there are a second. With 2 CHANNELS, left
and right come in turn, so there is an even number of them. The function is called between frames, in the thread of the window, and may
use the same vector each time. A stream is heard once, so play it once.
```

```lisp
(tone frequency seconds &key (shape :sine) (volume 0.5) (attack 0.005) (release 0.05) (slide 0)) ; function
```

```text
A sound of one note. SHAPE is :SINE, :SQUARE, :TRIANGLE, :SAW or :NOISE. It
swells for ATTACK seconds and dies away for RELEASE. SLIDE is how much the
frequency rises each second.
```

```lisp
(load-sound path) ; function
```

```text
The sound in the WAV file PATH: 8, 16, 24 or 32 bits, any rate, one channel or
more, of which the first two are kept.
```

```lisp
bad-sound ; condition
```

```text
The data given to LOAD-SOUND is not a WAV file raclette can read.
```

```lisp
(sound-seconds sound) ; function
```

```text
How long SOUND is, in seconds, or nil if it is made while it plays.
```

```lisp
(play-sound sound &key (volume 1) (pan 0) (pitch 1) loop) ; function
```

```text
Start SOUND and return its voice, which can be changed while it plays. LOOP
plays it over and over, until STOP-SOUND; a stream goes on by itself.
```

```lisp
(stop-sound what) ; function
```

```text
Stop WHAT: a voice, or a sound and with it all voices that play it, or T for all.
```

```lisp
(playing-p what) ; function
```

```text
True while WHAT, a voice or a sound, is playing.
```

```lisp
*volume* ; variable
```

```text
The loudness of everything, 0 to 1.
```

```lisp
*sound-ahead* ; variable
```

```text
How many seconds of sound wait to be heard, at least. More keeps the sound whole when a
frame takes long; less lets a sound be heard sooner after PLAY-SOUND.
```

```lisp
voice ; type
```

```text
A sound being played. Its VOLUME (0 and up), PAN (-1 left to 1 right), PITCH
(1 is as recorded), LOOP and PAUSED can be set while it plays.
```

```lisp
(voice-volume instance) ; function
```

```text
How loud the voice is: 1 is as recorded. Setf-able while it plays.
```

```lisp
(voice-pan instance) ; function
```

```text
Where the voice is heard: -1 is left, 1 is right. Setf-able while it plays.
```

```lisp
(voice-pitch instance) ; function
```

```text
How fast the voice plays: 2 is an octave up. Setf-able while it plays.
```

```lisp
(voice-loop instance) ; function
```

```text
True if the voice begins again when it ends. Setf-able while it plays.
```

```lisp
(voice-paused instance) ; function
```

```text
True while the voice waits. Setf-able.
```

### Arithmetic and overlap

```lisp
(clamp x low high) ; function
```

```text
X limited to the range LOW to HIGH.
```

```lisp
(lerp a b amount) ; function
```

```text
The number AMOUNT (0 to 1) of the way from A to B.
```

```lisp
(remap x from-low from-high to-low to-high) ; function
```

```text
X moved from the range FROM-LOW..FROM-HIGH to the range TO-LOW..TO-HIGH.
```

```lisp
(radians degrees) ; function
```

```text
DEGREES as radians, a single float.
```

```lisp
(point-in-rectangle-p px py x y width height) ; function
```

```text
True if the point PX, PY is in the rectangle.
```

```lisp
(point-in-circle-p px py x y radius) ; function
```

```text
True if the point PX, PY is in the circle around X, Y.
```

```lisp
(point-in-triangle-p px py x1 y1 x2 y2 x3 y3) ; function
```

```text
True if the point PX, PY is in the triangle, whichever way round it goes.
```

```lisp
(rectangles-overlap-p x1 y1 width1 height1 x2 y2 width2 height2) ; function
```

```text
True if the two rectangles share any area.
```

```lisp
(rectangle-intersection x1 y1 width1 height1 x2 y2 width2 height2) ; function
```

```text
The rectangle both rectangles cover, as four values, or nil if there is none.
```

```lisp
(circles-overlap-p x1 y1 radius1 x2 y2 radius2) ; function
```

```text
True if the two circles touch or overlap.
```

```lisp
(circle-overlaps-rectangle-p cx cy radius x y width height) ; function
```

```text
True if the circle around CX, CY touches or overlaps the rectangle.
```

```lisp
(segment-intersection ax ay bx by cx cy dx dy) ; function
```

```text
Where the line from A to B crosses the line from C to D: its x and y as
values, or nil if the two do not meet. Of two that lie on each other, it is the
first point of A to B that is on both.
```

## raclette.ui

Windows with widgets in them, in immediate mode: after Dear ImGui.

```lisp
(with-ui () &body body) ; macro
```

```text
Run BODY, in which the functions of raclette.ui make windows and widgets, and
draw them in front of what has been drawn in this frame. Use it once a frame.
```

```lisp
(reset-ui) ; function
```

```text
Forget where windows are and what widgets remember, in the window that is
being drawn, or outside a frame, in the one on the desktop.
```

```lisp
(wants-mouse-p) ; function
```

```text
True if the mouse is over the user interface or held by it, so that what is
drawn behind should leave it alone.
```

```lisp
(wants-keyboard-p) ; function
```

```text
True if a widget has the keyboard, so that the program should leave it alone.
```

### Style

```lisp
*style* ; variable
```

```text
The style in use: a plist. Set it to *LIGHT-STYLE*, or to a plist of your own
in front of one of the two.
```

```lisp
*dark-style* ; variable
```

```text
The usual style: light text on dark grey.
```

```lisp
*light-style* ; variable
```

```text
Dark text on white.
```

```lisp
*touch-sizes* ; variable
```

```text
Measures for fingers and small screens, to put in front of a style: (append *touch-sizes* *light-style*).
They are in the style that a program on a telephone begins with.
```

```lisp
(with-style (&rest names-and-values) &body body) ; macro
```

```text
Draw BODY with some of the style changed, as in (with-style (:accent rl:+red+
:radius 0) ...). The names are those in *DARK-STYLE*.
```

```lisp
(style name) ; function
```

```text
The value of NAME in the style in use.
```

```lisp
(ink name) ; function
```

```text
The colour NAME in the style in use, fainter if widgets are disabled.
```

### Windows and other panes

```lisp
(window (title &rest options &key id open x y width height title-bar fit fixed padding background) &body body) ; macro
```

```text
Put the widgets in BODY in a window called TITLE, and return what BODY does.
OPEN is a place: the window is there while it is true, and gets a button that
makes it false. X, Y, WIDTH and HEIGHT are where it is at first; the user moves
and resizes it from there, unless FIXED is true. Without a size, or with FIT, it
is as large as what is in it. ID tells windows with the same title apart, and
lets the title change. TITLE-BAR nil leaves the title out, PADDING is the room
around the widgets, and BACKGROUND a colour of the style, or nil for none.
BODY is not run while the window is collapsed or behind another tab.
```

```lisp
(child (name &rest options &key width height border fit stick background) &body body) ; macro
```

```text
Put the widgets in BODY in an area of its own, which scrolls if they need more
room. WIDTH and HEIGHT are numbers, negative to leave that much free, or :FILL,
as without them, for all there is. FIT makes it as high as its content, up to HEIGHT.
STICK keeps it at its end while things are added there, as for a log. BORDER,
true if not given, and BACKGROUND, a colour of the style or nil, are its looks.
```

```lisp
(popup (name) &body body) ; macro
```

```text
While the popup NAME is open (see OPEN-POPUP), draw the widgets in BODY in it.
A click outside it, or Escape, closes it.
```

```lisp
(open-popup name &key x y modal) ; function
```

```text
Open the popup NAME, which a POPUP or MODAL in the same place draws. It is put
at X, Y, or at the mouse, or under the last widget if that was used with the keyboard.
```

```lisp
(close-popup) ; function
```

```text
Close the popup this is called in, and all menus around it.
```

```lisp
(popup-open-p name) ; function
```

```text
True while the popup NAME is open.
```

```lisp
(context-menu (&optional (name "context menu")) &body body) ; macro
```

```text
A popup that opens when the last widget is clicked with the right button, or has
the keyboard when the menu key or Shift+F10 is pressed.
```

```lisp
(modal (title) &body body) ; macro
```

```text
A dialog in the middle of the window, open after (open-popup TITLE) in the same
place. Nothing else can be used until CLOSE-POPUP is called in BODY.
```

```lisp
(tooltip () &body body) ; macro
```

```text
Draw the widgets in BODY beside the mouse. Call it when something is hovered,
as in (when (item-hovered-p) (tooltip () ...)).
```

```lisp
(hint control &rest arguments) ; function
```

```text
Explain the last widget, beside the mouse, when that has been over it a moment.
```

```lisp
(focus-window name) ; function
```

```text
Put the window called NAME in front, or if it is docked, show its tab.
```

### The dock

```lisp
(dock-space &key layout) ; function
```

```text
Let windows be docked in all of the window under the main menu bar. LAYOUT is
how they are docked at first: (:row share first second) for two parts beside
each other, (:column share first second) for one above the other, and a list of
titles for windows that share a place as tabs. Call it before the windows are
made. DOCK-LAYOUT returns how they are docked now.
```

```lisp
(dock-layout) ; function
```

```text
How windows are docked, as a list that DOCK-SPACE takes. Setf-able.
```

```lisp
(save-layout path) ; function
```

```text
Write where windows are, docked and floating, to the file PATH. A window whose :ID is an object, and not a
name that can be written, is left out.
```

```lisp
(load-layout path) ; function
```

```text
Put windows where they were when SAVE-LAYOUT wrote the file PATH; return true
if there was such a file. Call it before the first frame: before RUN for a
window on the desktop.
```

### Where things go

```lisp
(same-line &key gap at) ; function
```

```text
Put the next widget to the right of the last one, GAP from it, or AT that far
from where lines begin.
```

```lisp
(spacing &optional (height (style :gap-y))) ; function
```

```text
Leave HEIGHT empty.
```

```lisp
(gap width height) ; function
```

```text
Take room for a widget without drawing one.
```

```lisp
(separator &optional label) ; function
```

```text
Draw a line across the pane, with LABEL in it if there is one.
```

```lisp
(indent (&optional (width '(style :indent))) &body body) ; macro
```

```text
Put the widgets in BODY farther to the right.
```

```lisp
(group () &body body) ; macro
```

```text
Lay out the widgets in BODY as one, so that SAME-LINE puts something beside
all of them, and the ITEM- functions are about all of them.
```

```lisp
(with-width (width) &body body) ; macro
```

```text
Make the fields in BODY that wide. WIDTH is a number; :FILL, all the room
there is; or a negative number, all but that much.
```

```lisp
(available-width) ; function
```

```text
How much room there is to the right of where the next widget goes.
```

```lisp
(available-height) ; function
```

```text
How much room there is below where the next widget goes, without scrolling.
```

```lisp
(text-height) ; function
```

```text
The height of a line of text.
```

```lisp
(field-height) ; function
```

```text
The height of a button or a field with one line of text.
```

```lisp
(scroll-to y) ; function
```

```text
Scroll the pane down to Y from the top of what is in it.
```

```lisp
(scroll-to-here &key (at 0.5)) ; function
```

```text
Scroll the pane so that the last widget is seen; AT is where: 0 at the top, 1
at the bottom.
```

```lisp
(do-visible (index count &key height) &body body) ; macro
```

```text
Run BODY with INDEX from 0 below COUNT, but only for the lines that are seen.
Every line must be of the same HEIGHT, which is that of a line of text if not
given. A list of a million lines is as quick as a list of ten.
```

### Text

```lisp
(text control &rest arguments) ; function
```

```text
Show some text. With ARGUMENTS, CONTROL is for FORMAT; alone, it is shown as it is.
```

```lisp
(dim-text control &rest arguments) ; function
```

```text
Show text that matters less.
```

```lisp
(colored-text color control &rest arguments) ; function
```

```text
Show text in COLOR, or in the colour of the style that COLOR names, such as :BAD.
```

```lisp
(wrapped-text control &rest arguments) ; function
```

```text
Show text on as many lines as it takes to fit in the pane.
```

```lisp
(bullet-text control &rest arguments) ; function
```

```text
Show text after a dot.
```

```lisp
(heading control &rest arguments) ; function
```

```text
Show text that is larger than the rest.
```

```lisp
(value-text label control &rest arguments) ; function
```

```text
Show a value with its LABEL to the right, as the fields do.
```

### Buttons and choices

```lisp
(button label &key id width height primary) ; function
```

```text
A button. Returns true when it is clicked. WIDTH is as for WITH-WIDTH; without
it the button is as wide as its label. PRIMARY makes it stand out.
```

```lisp
(small-button label &key id) ; function
```

```text
A button no higher than a line of text, to go inside text.
```

```lisp
(arrow-button direction &key id) ; function
```

```text
A square button with an arrow: :LEFT, :RIGHT, :UP or :DOWN.
```

```lisp
(invisible-button id width height) ; function
```

```text
Room that can be clicked but shows nothing: draw in ITEM-RECTANGLE what it is
to look like. Returns, as values, true if it was clicked, is under the mouse, and
is held.
```

```lisp
(image image &key width height (tint +white+) source) ; function
```

```text
Show IMAGE, in its own size or that given.
```

```lisp
(image-button id image &key (width (image-width image)) (height (image-height image)) source) ; function
```

```text
A button with IMAGE on it. Returns true when it is clicked.
```

```lisp
(link label &key id) ; function
```

```text
Text that can be clicked.
```

```lisp
(checkbox label place) ; macro
```

```text
A box to tick. PLACE is true while it is ticked. Returns true when it changes.
```

```lisp
(radio-button label place choice &key (test '#'eql)) ; macro
```

```text
One of several choices for PLACE: a click sets it to CHOICE.
```

```lisp
(selectable label selected &key id width height (close t)) ; function
```

```text
A line that can be chosen, lit up if SELECTED. Returns true when it is clicked.
In a popup that closes it, unless CLOSE is nil.
```

```lisp
(combo label place choices &key (key '#'identity) (test '#'equal) width (placeholder "")) ; macro
```

```text
A field that opens a list of CHOICES, a sequence, to set PLACE to one of them.
KEY returns what to show for a choice.
```

```lisp
(list-box label place choices &key (key '#'identity) (test '#'equal) width height) ; macro
```

```text
A list of CHOICES, all in view or scrolled to, to set PLACE to one of them.
```

### Numbers, text and colours

```lisp
(slider label place low high &key format width logarithmic step) ; macro
```

```text
A number between LOW and HIGH, set by dragging, or by the arrow keys. A double
click lets it be typed. PLACE holds a whole number if it and the limits are whole.
FORMAT is how many decimals to show, or a string for FORMAT, such as "~,1F dB".
STEP makes it a multiple of that; LOGARITHMIC gives small numbers more room, and
needs LOW and HIGH above 0. HIGH may be the lower of the two, and is then at the
left. A number that is outside them stays so until the user moves it.
```

```lisp
(drag label place &key (speed 0.1) low high format width) ; macro
```

```text
A number changed by dragging it to the sides, SPEED for each step of the mouse;
ten times that with Shift, a tenth with Alt. A double click, or a tap with a finger, lets it be typed. LOW
and HIGH, if given, limit it. FORMAT is as for SLIDER.
```

```lisp
(number-field label place &key (step 1) low high format width) ; macro
```

```text
A number with buttons that make it STEP less or more.
```

```lisp
(progress-bar share &key width label) ; function
```

```text
Show how much of something is done: SHARE is from 0 to 1. LABEL is written on
it, instead of the percentage.
```

```lisp
(text-field label place &key hint password width) ; macro
```

```text
One line of text to edit; PLACE holds a string. HINT is shown while it is
empty, and PASSWORD hides what is typed. Returns true when the text changes; see
ITEM-ENTERED-P for when Enter is pressed.
```

```lisp
(text-area label place &key width height mono) ; macro
```

```text
Several lines of text to edit; PLACE holds a string. MONO uses the font in
which all characters are as wide. Returns true when the text changes.
```

```lisp
(color-field label place &key alpha) ; macro
```

```text
A patch of colour that opens a picker. PLACE holds a colour, #xRRGGBBAA. ALPHA
lets its alpha be changed too.
```

```lisp
(color-picker label place &key alpha) ; macro
```

```text
A square and a bar to pick a colour from. PLACE holds a colour.
```

### Trees, tabs and tables

```lisp
(tree-node (label &rest options &key id open leaf selected) &body body) ; macro
```

```text
A line with an arrow that shows and hides the widgets in BODY, which is run only
while it is open. OPEN is true if it is open at first; the user decides from
there. LEAF leaves the arrow out. Returns true when the label is clicked. For
nodes that can be chosen, SELECTED is T for the chosen one and :NO for others; a
click then chooses, and the arrow opens.
```

```lisp
(section (label &rest options &key id open) &body body) ; macro
```

```text
A heading across the pane that shows and hides the widgets in BODY. OPEN is
true if it is open at first.
```

```lisp
(tabs (name) &body body) ; macro
```

```text
A row of tabs, one for each TAB in BODY, of which one is shown at a time.
```

```lisp
(tab (label &key id open) &body body) ; macro
```

```text
One of the TABS. The widgets in BODY are there while it is the chosen one. OPEN
is a place: the tab is there while it is true, and gets a button that makes it
false.
```

```lisp
(table (name columns &rest options &key height header striped lines resizable sort fit) &body body) ; macro
```

```text
A table; BODY makes its ROWs. COLUMNS is a list of names, or of (name &key width
weight align): WIDTH fixes a column, the rest share what is left by WEIGHT, and
ALIGN is :LEFT, :CENTER or :RIGHT. With HEIGHT, as for CHILD, the rows scroll
under the names. SORT is a place that holds nil or (column . :up or :down), set
when a name is clicked: see SORT-ROWS. HEADER, STRIPED and RESIZABLE are true if
not given; LINES draws lines between rows.
```

```lisp
(row (&rest options &key selected clickable id) &body body) ; macro
```

```text
A row of a TABLE; BODY makes its CELLs. SELECTED lights it up. If CLICKABLE, all
of it can be clicked, and ROW returns true when it is. ID, any object, tells rows
apart if their order changes.
```

```lisp
(cell () &body body) ; macro
```

```text
The next cell of a ROW. Widgets in BODY can be as wide as the column.
```

```lisp
(sort-rows rows sort &rest keys) ; function
```

```text
A new list of ROWS in the order that SORT, the place given to TABLE, asks for.
KEYS are functions, one for each column, that return a number or a string.
```

```lisp
(do-visible-rows (index count) &body body) ; macro
```

```text
Run BODY, which makes one ROW of one line, with INDEX from 0 below COUNT, but only
for rows that are seen. For tables with a HEIGHT and very many rows.
```

### Drag and drop

```lisp
(drag-source (object) &body body) ; macro
```

```text
Let the last widget be dragged, and OBJECT, which may be anything, with it. BODY
makes the widgets that follow the mouse meanwhile; without it they are OBJECT as
text. Returns true while it is dragged. Escape calls it off.
```

```lisp
(drop-target (object &key (test '(constantly t)) side) &body body) ; macro
```

```text
Run BODY when something is dropped on the last widget, with the variable OBJECT
bound to what a DRAG-SOURCE gave. TEST is a function that says if an object can be
dropped here. SIDE is for lists whose order can be changed: a variable that is
:BEFORE or :AFTER, by which half of the widget it was dropped on. Returns true
when something is dropped.
```

### Selecting many

```lisp
(multi-select (name place items &key (test '#'equal)) &body body) ; macro
```

```text
Let the user select many of ITEMS. PLACE holds a list of those that are
selected, in no particular order. BODY makes a SELECTABLE or a clickable ROW for
each item, lit up if it is in the list, and after it calls SELECT-ITEM. ITEMS is a
sequence in the order they are shown, or a number, for the numbers from 0 below it.

A click selects one, with Ctrl one more or one less, and with Shift all from the one
clicked before; Space does the same with the keyboard. Dragging the mouse draws a box
that selects what it touches. Returns true when PLACE changes.
```

```lisp
(select-item item) ; function
```

```text
Say that the last widget, a SELECTABLE or a clickable ROW, stands for ITEM of the
MULTI-SELECT it is in.
```

### Menus

```lisp
(main-menu-bar () &body body) ; macro
```

```text
A bar along the top of the whole window for the MENUs in BODY. Call it before
DOCK-SPACE, which takes what is left.
```

```lisp
(menu-bar () &body body) ; macro
```

```text
A bar for the MENUs in BODY, first in a window.
```

```lisp
(menu (label &key (enabled t)) &body body) ; macro
```

```text
A menu with the MENU-ITEMs, and further MENUs, in BODY. It goes in a menu bar, in
another menu, or in a popup.
```

```lisp
(menu-item label &key id shortcut checked (enabled t)) ; function
```

```text
A choice in a menu. Returns true when it is chosen. SHORTCUT is only shown: use
SHORTCUT-P, outside the menu, to act on it. CHECKED puts a mark before it.
```

```lisp
(menu-toggle label place &rest options) ; macro
```

```text
A choice in a menu that turns PLACE from false to true and back. OPTIONS are as
for MENU-ITEM.
```

```lisp
(shortcut-p shortcut) ; function
```

```text
True in the frame in which the keys of SHORTCUT are pressed, a string such as
"Ctrl+S", "Ctrl+Shift+Z" or "F5". On a Mac, Ctrl is the command key.
```

### Plots and objects

```lisp
(plot name series &key (width :fill) (height 200) low high x-low x-high format x-format) ; function
```

```text
A plot with axes. SERIES is a list of lines, each a list (label values &key xs
color kind): VALUES are the heights, a sequence in which NIL is a gap; XS, as many
numbers that never get smaller, are where they are, if not at 0, 1, 2 and so on; KIND
is :LINES or :POINTS. NAME tells the plot from others and is not shown.

LOW, HIGH, X-LOW and X-HIGH are the ends of the axes; without them everything is in
view. The wheel zooms and the mouse moves the plot, on the numbers of an axis only
that axis; a double click goes back. Pointing at it shows the values there. FORMAT and
X-FORMAT say how to write numbers: a string for CL:FORMAT, or a function that returns one.
```

```lisp
(plot-lines label values &key width (height 80) low high overlay color) ; function
```

```text
A line through VALUES, a sequence of numbers. LOW and HIGH are the bottom and top
of the plot, if not the least and greatest value. OVERLAY is a string to write on
it. Pointing at a value shows it.
```

```lisp
(plot-bars label values &key width (height 80) (low 0) high overlay color) ; function
```

```text
A bar for each of VALUES. The rest is as for PLOT-LINES.
```

```lisp
(inspect-object object &key (label "") open setter) ; function
```

```text
Show OBJECT as a line of a tree that opens to its parts. Whole numbers, floats,
strings and booleans among the parts can be changed in place. SETTER, a function
of a new value, lets OBJECT itself be.
```

```lisp
(object-parts &rest args) ; function
```

```text
The parts of OBJECT that INSPECT-OBJECT shows: a list of (label value), or
(label value setter) for a part that can be changed, where SETTER is a function
of the new value. Define a method to show a class in your own way.
```

### Identity, state, and the last widget

```lisp
(with-id (thing) &body body) ; macro
```

```text
Keep the widgets in BODY apart from others with the same labels. THING may be
any object: in a list of things, use each thing itself.
```

```lisp
(with-disabled (&optional (when t)) &body body) ; macro
```

```text
If WHEN is true, draw the widgets in BODY faint and let them do nothing.
```

```lisp
(remembered id &optional default) ; function
```

```text
What was remembered under ID, or DEFAULT. Setf-able. It is kept for as long as the program runs, unless ID was
made of an object or inside one, as in WITH-ID: then it is forgotten when nothing has asked for it in ten minutes
of frames, since the object may be gone.
```

```lisp
(make-id thing &optional (id *id*)) ; function
```

```text
The id for THING inside ID. Strings, symbols, numbers and lists are the same
when they are EQUAL; any other object is the same only as itself, and its id, and those inside it, are below zero.
```

```lisp
(item-hovered-p &key (after 0)) ; function
```

```text
True if the mouse is over the last widget, and has been for AFTER seconds.
```

```lisp
(item-clicked-p &optional (button :left)) ; function
```

```text
True in the frame in which BUTTON goes down over the last widget. A finger that rests
there for half a second is the right button.
```

```lisp
(item-active-p) ; function
```

```text
True while the last widget is held by the mouse or has the keyboard.
```

```lisp
(item-entered-p) ; function
```

```text
True in the frame in which Enter is pressed in the last widget, a field of text.
```

```lisp
(item-rectangle) ; function
```

```text
Where the last widget is: x, y, width and height, as values.
```

### Everything at once

```lisp
(demo &optional (demo *demo*)) ; function
```

```text
Make a window that shows every widget. Its source is the shortest way to learn
how each is made. Call it inside WITH-UI.
```

## raclette.layout

Boxes that find their own sizes and places: after Clay.

```lisp
(with-layout (&rest options &key x y width height id) &body body) ; macro
```

```text
Lay out the BOXes in BODY, below each other, and draw them. X, Y, WIDTH and HEIGHT
say where; without them, all of the window is used. WIDTH and HEIGHT may be :FIT.
Returns the width and height the layout had, as values. ID tells layouts in the
same frame apart.
```

```lisp
(box (&rest options &key id direction width height padding gap align-x align-y background radius border image tint draw scroll float aspect) &body body) ; macro
```

```text
A box, with the boxes and TEXT in BODY inside it. All OPTIONS may be left out.

DIRECTION   :ROW puts what is inside side by side, :COLUMN below each other
WIDTH and HEIGHT
            a number; :FIT, as large as what is inside; :GROW, a share of what is
            left; (:FIT low high) and (:GROW low high), the same with limits, of
            which LOW counts if it is the higher; or (:PERCENT n) of the box around
PADDING     room inside the edge: a number, (x y) or (left top right bottom)
GAP         room between the things inside
ALIGN-X     :LEFT, :CENTER or :RIGHT, for what is inside
ALIGN-Y     :TOP, :CENTER or :BOTTOM
BACKGROUND  a colour; RADIUS rounds the corners, as for DRAW-RECTANGLE
BORDER      a thickness, or (thickness color)
IMAGE       an image to fill the box, tinted by TINT; ASPECT, width over height,
            keeps its shape
DRAW        a function of x, y, width and height that draws in the box
SCROLL      :Y, :X or T: what is inside may be larger, and the wheel moves it
FLOAT       takes the box out of the row and puts it over the others: a list
            (:x dx :y dy :at (x-point y-point) :point (x-point y-point) :to id :z n :clip t).
            Its POINT is put AT that point of the box around it, or of the box TO.
            Of two that overlap, the one with the higher Z is in front, or else the
            later. With CLIP, what cuts off the box it floats from cuts it off too
ID          a name, for HOVERED-P and the like, and so that a box that scrolls is
            known again when boxes before it come and go. No two boxes of a layout
            may have the same
```

```lisp
(text string &key (size 16) (color +black+) (font *font*) (align :left) (wrap t) line-height) ; function
```

```text
Text in a BOX. It takes several lines if it must, unless WRAP is nil. ALIGN is
:LEFT, :CENTER or :RIGHT; LINE-HEIGHT is the distance between lines.
```

```lisp
(hovered-p &optional id) ; function
```

```text
True if the mouse is over the box this is called in, or the box ID, and no box
floats in between. It works in the options of the box too:
(box (:background (if (hovered-p) light dark)) ...).
```

```lisp
(clicked-p &optional id (button :left)) ; function
```

```text
True in the frame in which BUTTON goes down over the box: see HOVERED-P. For a finger it is when it is lifted
again, unless it scrolled.
```

```lisp
(box-rectangle id) ; function
```

```text
Where the box ID was in the last frame: x, y, width and height, as values, or nil.
```

```lisp
(scroll-position id) ; function
```

```text
How far down the box ID is scrolled. Setf-able.
```
