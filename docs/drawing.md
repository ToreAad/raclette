# Drawing

All of this is in the package `raclette`, nicknamed `rl`. The blocks on this page
are run by the tests; in each, imagine the forms inside your `frame` function.

- [The window](#the-window) · [Input](#input) · [Shapes](#shapes) · [Paths](#paths)
- [Text](#text) · [Images](#images) · [Transforms, clips and blending](#transforms-clips-and-blending)
- [Canvases](#canvases) · [Space](#space) · [Shaders](#shaders) · [Sound](#sound) · [Speed](#speed)
- [A loop of your own](#a-loop-of-your-own)

![All the shapes](images/shapes.png)

## The window

```lisp
(defun frame ()
  (rl:clear rl:+ray-white+)
  (rl:draw-text (format nil "~D by ~D" (rl:window-width) (rl:window-height)) 20 20 rl:+gray+))

(defun main ()
  (rl:run 'frame :title "My program" :width 1000 :height 700))
```

`run` returns when the window is closed, by the user or by `close-window`. Its options:

| Option | |
|---|---|
| `:resizable nil` | the window keeps its size |
| `:fps 30` | at most so many frames a second |
| `:vsync nil` | do not wait for the screen |
| `:idle t` | draw only when something happens; `request-frame` asks for more |
| `:samples 0` | how much edges in 3D are smoothed; flat shapes are always smooth |

Sizes are in units that look alike on every screen. Where a screen has more pixels
than that, `window-density` says how many, and text and shapes use them all.

`window-title`, `fullscreen-p`, `mouse-captured-p` and `clipboard` are places:

```lisp
(when (rl:key-pressed-p :f11) (setf (rl:fullscreen-p) (not (rl:fullscreen-p))))
(setf (rl:window-title) "Not saved")
```

## Input

| | in the frame it happens | while it lasts |
|---|---|---|
| Keys | `key-pressed-p`, `key-released-p` | `key-down-p` |
| Mouse buttons | `mouse-pressed-p`, `mouse-released-p`, `double-clicked-p` | `mouse-down-p` |
| Gamepads | `gamepad-pressed-p` | `gamepad-down-p`, `gamepad-axis` |

Keys are keywords: `:a`, `:1`, `:space`, `:return`, `:escape`, `:left`, `:f5`,
`:left-shift`, `:ø`. A letter or sign is the one printed on the key. Mouse buttons are `:left`, `:right` and `:middle`.

```lisp
(defvar *x* 100.0)

(defun move ()
  (when (rl:key-down-p :right) (incf *x* (* 200 (rl:frame-time))))
  (when (rl:key-pressed-p :home) (setf *x* 0.0)))
```

For text use `typed-text`, not keys: it knows the user's keyboard and accents.
`mouse-x`, `mouse-y`, `mouse-dx`, `mouse-dy` and `mouse-wheel` are what they say, and
`dropped-files` holds the paths of files just dropped on the window. `pointer-kind` says whether
a `:mouse`, a `:pen` or a finger, `:touch`, moved the mouse last. `fingers` has where each finger is, on
[Android](android.md), where `expect-text` brings up the keyboard and `expect-back` is for the back button, and where
`share-file` and `choose-file` take files out of the program and into it.

`events` has all that happened since the last frame, in order, as [lists](testing.md#events). An editor
needs that, since a slow frame may bring several letters with an arrow key between them:

```lisp
(defun edit (string cursor)
  "STRING and CURSOR after what was typed in this frame."
  (dolist (event (rl:events) (values string cursor))
    (case (first event)
      (:text (setf string (concatenate 'string (subseq string 0 cursor) (second event) (subseq string cursor)))
       (incf cursor (length (second event))))
      (:key-down (case (second event)
                   (:left (setf cursor (max 0 (1- cursor))))
                   (:right (setf cursor (min (length string) (1+ cursor)))))))))
```

## Waiting inside a frame

A frame should be short, for nothing is drawn meanwhile. When a function deep inside it must
have an answer before it can go on, `frames-until` draws other frames until there is one:

```lisp
(defun sure-p ()
  (eq :yes (rl:frames-until (lambda ()
                              (rl:clear rl:+dark-blue+)
                              (rl:draw-text "Sure? Y or N" 20 20 rl:+white+)
                              (cond ((rl:key-pressed-p :y) :yes)
                                    ((rl:key-pressed-p :n) :no))))))
```

This is how a program can have a debugger of its own in its window. It does not work in a web page.

## Shapes

Every shape is a place, a size and a colour, then options:

```lisp
(rl:draw-rectangle 20 20 200 80 rl:+sky-blue+)
(rl:draw-rectangle 20 120 200 80 rl:+sky-blue+ :radius 12 :outline 3)
(rl:draw-rectangle 20 220 200 80 rl:+sky-blue+ :radius '(40 0 40 0)) ; from the top left, clockwise
(rl:draw-circle 320 60 40 rl:+gold+)
(rl:draw-circle 320 160 40 rl:+gold+ :start -90 :end 180 :outline 10) ; an arc, in degrees
(rl:draw-line 400 20 500 100 rl:+red+ :thickness 4)
(rl:draw-lines '(400 120 440 180 480 120 520 180) rl:+red+ :thickness 4)
```

`:outline n` draws the edge, N wide, instead of the inside. Angles are in degrees
and go clockwise from the right. Edges are smooth without any setting.

There are also `draw-ellipse`, `draw-triangle`, `draw-polygon` (regular, by number of
sides), `draw-curve` (cubic), `draw-gradient` (a colour in each corner) and
`draw-pixel`.

Colours are integers `#xRRGGBBAA`, so they can be written, printed and compared.
`fade` makes one fainter, `mix` goes from one to another, and `color-hsv` takes one
apart.

## Paths

For a shape of your own, go round it and then fill or stroke:

```lisp
(defun draw-bubble (x y width height)
  "A speech bubble."
  (flet ((outline ()
           (rl:path-begin)
           (rl:path-arc (+ x 12) (+ y 12) 12 180 270)
           (rl:path-arc (+ x width -12) (+ y 12) 12 270 360)
           (rl:path-arc (+ x width -12) (+ y height -12) 12 0 90)
           (rl:path-arc (+ x 12) (+ y height -12) 12 90 180)))
    (outline) (rl:fill-path rl:+white+)
    (outline) (rl:stroke-path rl:+dark-gray+ :thickness 2 :closed t)))
```

`fill-path` fills any shape whose outline does not cross itself, dents and all.
`stroke-path` takes any path.

## Text

```lisp
(rl:draw-text "Blåbærsyltetøy → ✓" 20 20 rl:+black+ :size 24)
(rl:draw-text "(defun f (x) x)" 20 60 rl:+black+ :size 16 :font rl:*mono-font*)
(let ((text "in the middle"))
  (rl:draw-text text (/ (- (rl:window-width) (rl:text-width text :size 20)) 2) 100 rl:+black+ :size 20))
```

`:size` is the height of the font in the units of the window. `draw-text` starts a
new line at a newline and returns where the text ended, so pieces in different
colours can follow each other. `wrap-text` breaks a string into lines that fit a
width.

Inter and JetBrains Mono come with raclette. `load-font` reads any TrueType file
(`.ttf`); `:fallback` names the font to look in for characters that the first lacks:

```common-lisp
(defvar *title-font* (rl:load-font "fonts/Lora.ttf" :fallback rl:*font*))
```

## Images

An image is a Lisp object with an array of colours in it. Make it before there is a
window, keep it as long as you like, and let the garbage collector have it.

```lisp
(defvar *stripes*
  (rl:generate-image 64 64 (lambda (x y) (if (< (mod (+ x y) 16) 8) rl:+orange+ rl:+white+))))

(defun draw-stripes ()
  (rl:draw-image *stripes* 20 20)
  (rl:draw-image *stripes* 120 20 :width 200 :height 100)
  (rl:draw-image *stripes* 400 80 :rotation 30 :origin '(32 32) :tint #xFFFFFF80)
  (rl:draw-image *stripes* 500 20 :source '(0 0 32 32)))         ; a part of it
```

`load-image` and `save-image` read and write PNG files. For pixel art give
`:filter :nearest`, and the pixels stay sharp when they are large.

`pixel` reads or sets one colour, and `copy-image`, `crop-image`, `flip-image`,
`resize-image`, `map-image` and `blit` work on whole images. If you write in
`image-pixels` directly, for speed, call `touch` afterwards; it tells the graphics
card's copy that it is old.

## Transforms, clips and blending

These are macros around what they affect. They nest, and they end where they end,
also when there is an error.

```lisp
(rl:with-transform (:x 200 :y 150 :rotation 15 :scale 2)
  (rl:draw-rectangle -20 -20 40 40 rl:+blue+))    ; around 200, 150

(rl:with-clip (300 100 80 80)                     ; nothing is drawn outside this
  (rl:draw-circle 300 100 80 rl:+green+))

(rl:with-blend (:add)                             ; :alpha, :add, :multiply or :replace
  (rl:draw-circle 450 150 40 rl:+dark-blue+))
```

A camera over a flat world is a transform. This one follows the player and can zoom:

```lisp
(defun draw-world (player-x player-y zoom)
  (rl:with-transform (:x (/ (rl:window-width) 2) :y (/ (rl:window-height) 2) :scale zoom)
    (rl:with-transform (:x (- player-x) :y (- player-y))
      (rl:draw-circle player-x player-y 10 rl:+red+))))
```

## Canvases

A canvas is an image that can be drawn on, and that keeps what is on it:

```lisp
(defvar *trail* (rl:make-canvas 400 300))

(defun draw-trail ()
  (rl:with-canvas (*trail*)
    (rl:draw-circle (rl:mouse-x) (rl:mouse-y) 6 rl:+red+))
  (rl:draw-image *trail* 0 0))
```

`canvas-image` copies what is on it into an ordinary image, for instance to save it, and is
the way to read a canvas while a window is open: what is drawn on it is then on the graphics
card, and `pixel` would see only what was there before. The canvas's own pixels are brought
up to date when the window closes. [paint](../examples/paint.lisp) is made with one.

## Space

![Shapes in space](images/space.png)

```lisp
(defvar *camera* (rl:make-camera :position (rl:vec3 6 5 8) :target (rl:vec3 0 1 0)))

(defun draw-space ()
  (when (rl:mouse-down-p)
    (rl:orbit-camera *camera* :turn (* -0.4 (rl:mouse-dx)) :tilt (* 0.4 (rl:mouse-dy))))
  (rl:with-camera-3d (*camera* :light (rl:vec3 2 4 3))
    (rl:draw-grid 10 1)
    (rl:draw-cube (rl:vec3 0 1 0) 2 2 2 rl:+orange+)
    (rl:with-matrix ((rl:mat4-translate 3 1 0))
      (rl:draw-sphere (rl:vec3 0 0 0) 1 rl:+blue+))))
```

Up is y. Near things hide far things. `:light` is the direction the light comes from;
without it, colours are flat. `make-mesh` takes points and triangles, `load-mesh`
reads an OBJ file, and `draw-mesh` draws either, with an image on it if you like.

To find what the mouse points at, make a ray and see what it hits:

```lisp
(defun cube-pointed-at-p ()
  (multiple-value-bind (origin direction) (rl:screen-ray (rl:mouse-x) (rl:mouse-y) *camera*)
    (rl:ray-hits-cube origin direction (rl:vec3 0 1 0) 2 2 2)))
```

`space-to-screen` goes the other way, for a label over a thing. This is enough for
tools, models and small games. Shadows, materials and animation are not there.

## Shaders

`with-shader` colours every pixel that is drawn in it with your own GLSL:

```lisp
(defvar *grey* (rl:make-shader "
uniform float amount;
vec4 effect(vec4 color, sampler2D image, vec2 uv, vec2 position) {
  vec4 c = color * texture(image, uv);
  return vec4(mix(c.rgb, vec3(dot(c.rgb, vec3(0.3, 0.6, 0.1))), amount), c.a);
}"))

(defun draw-grey ()
  (rl:with-shader (*grey* :amount 0.8)
    (rl:draw-gradient 20 20 200 100 rl:+red+ rl:+gold+ rl:+blue+ rl:+green+)))
```

The uniforms `time` and `resolution` are always there; others are declared in the
source and given by name. Set `shader-source` while the window is open, and the new
one is used. Offscreen windows have no graphics card, and draw as if there were no
shader.

## Sound

```lisp
(defvar *blip* (rl:tone 660 0.1 :shape :triangle :slide 400))

(defun play-blip ()
  (when (rl:key-pressed-p :space)
    (rl:play-sound *blip* :pitch (+ 0.9 (random 0.2)) :pan -0.3)))
```

`load-sound` reads WAV files, `tone` makes simple sounds, and `make-sound` makes any
from a function of time. `play-sound` returns a voice, whose `voice-volume`,
`voice-pan`, `voice-pitch` and `voice-paused` can be set while it plays; for music,
give `:loop t`. `rl:*volume*` is for everything.

What is not known beforehand, such as a synthesizer's music, is made while it plays. The
function gives the next samples, as many as it likes, whenever more are needed:

```lisp
(defvar *phase* 0.0)
(defvar *pitch* 220.0)

(defun hum ()
  (let ((samples (make-array 512 :element-type 'single-float)))
    (dotimes (i 512 samples)
      (setf *phase* (mod (+ *phase* (/ *pitch* 22050)) 1.0)
            (aref samples i) (* 0.2 (sin (* 2 3.1415927 *phase*)))))))

(defvar *hum* (rl:make-sound-stream 'hum :rate 22050))
```

`(rl:play-sound *hum*)` starts it. The samples are asked for between frames, so there is no other
thread to be careful with, but a frame that takes longer than the sound that waits, 0.06 seconds,
leaves a hole in it. `rl:*sound-ahead*` makes more of it wait.

## Speed

What you draw is gathered as triangles and sent to the graphics card in batches. A
new batch begins when the image, clip, blend, canvas or shader changes; shapes and
text share one image, so they go together. On a desktop computer in 2026, a frame of
1000 rounded rectangles took 4 milliseconds and one of 10,000 took 27, where a screen
that shows 60 frames a second allows 16. Plain rectangles and text cost much less.
If it is slow:

- Switching between images, clips, blends and shaders back and forth costs most.
  Put sprites that are used together in one image and use `:source`.
- What does not change can be drawn once, on a canvas.
- When nothing at all has changed, call `keep-picture` instead of drawing: the last picture stays.
- `(rl:fps)` shows how it goes, and `sb-sprof` sees into raclette as into your own code.

## A loop of your own

`run` is the simplest way, but it decides when a frame is drawn. A program that has a loop already, or draws
only a little now and then, opens a window itself:

```common-lisp
(defun main ()
  (let ((window (rl:open-window :title "Mine" :width 640 :height 480)) (x 0) (y 0))
    (unwind-protect
         (loop
           (dolist (event (rl:window-events window 0.1)) ; wait up to 0.1 seconds for one
             (case (first event)
               (:close (return-from main))
               (:mouse-move (setf x (second event) y (third event)))))
           (rl:begin-drawing window)
           (rl:with-drawing (window)
             (rl:clear rl:+dark-blue+)
             (rl:draw-circle x y 20 rl:+gold+))
           (rl:show-window window))
      (rl:close-window window))))
```

`window-events` gives [the events](testing.md#events) in order. What is drawn in `with-drawing` adds to what is
there since `begin-drawing`, so a picture can be made a piece at a time, and shown in between.
`window-width`, `window-title` and their like take the window as an argument outside of `with-drawing`.
`post-event` lets a test do what a user would, and `window-image` shows it what came of it.

Without OpenGL 3.3 such a window is drawn by the processor, as offscreen windows are, and has no shaders;
`window-information` tells. `:in-pixels t` counts in pixels of the screen instead of units.

Such a program may also want to make its sound in a thread of its own, so that a slow frame leaves no
hole in it:

```common-lisp
(defvar *out* (rl:open-sound-output :rate 22050 :channels 1)) ; nil if there is no sound device

(defun keep-playing (next-samples)
  "Call NEXT-SAMPLES for 16-bit samples whenever less than a tenth of a second waits."
  (loop while *out*
        do (if (< (rl:queued-samples *out*) 2205)
               (rl:queue-samples *out* (funcall next-samples))
               (sleep 0.01))))
```

None of this is there in a web page.
