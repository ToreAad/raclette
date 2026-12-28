# Tutorial

From an empty file to a small program that is worth keeping. It takes about half an
hour. You need a Lisp with raclette loaded and a connection to it from your editor:

```sh
just dev                  # starts Lisp with a Slynk server; then M-x sly-connect
```

## A window

Make a file `garden.lisp`:

```lisp
(defpackage #:garden
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui)))
(in-package #:garden)

(defun frame ()
  (rl:clear #xDDE8D0FF)
  (rl:draw-text "A garden" 30 24 rl:+dark-green+ :size 28))
```

Compile it, and in the REPL open a window that is drawn by `frame`:

```common-lisp
(rl:start 'garden::frame :title "Garden")
```

`start` runs the window in a thread of its own, so the REPL stays free. On macOS
only the first thread of a process may open a window; type
`(rl:run 'garden::frame)` in the terminal where `just dev` runs instead.

`frame` is called for every frame, sixty times a second on most screens, and draws
the whole window each time. Nothing is remembered between frames but what you
remember yourself. That sounds wasteful and is not; and it means that what you see is
always what your data says now.

**Leave the window open.** Change the colour in `frame` and compile the function
again (`C-c C-c` in SLY). The window changes at once. You passed `run` the *name*
of a function, and it looks the name up each frame. The rest of this tutorial is
done that way.

Colours are integers, `#xRRGGBBAA`. There are named ones such as `rl:+dark-green+`,
and `rl:rgba` and `rl:hsv` make them from parts.

## Something to look at

Flowers are data. Each has a place, a size and a hue:

```lisp
(defstruct flower x y (size 5.0) (hue 340) (petals 6))

(defvar *flowers* '())

(defun draw-flower (flower)
  (let ((x (flower-x flower)) (y (flower-y flower)) (size (flower-size flower)))
    (rl:draw-line x y x (+ y (* 3 size)) rl:+dark-green+ :thickness (/ size 6))
    (dotimes (i (flower-petals flower))
      (let ((angle (* 2 pi (/ i (flower-petals flower)))))
        (rl:draw-circle (+ x (* size 0.8 (cos angle))) (+ y (* size 0.8 (sin angle)))
                        (* size 0.55) (rl:hsv (flower-hue flower) 0.6 0.95))))
    (rl:draw-circle x y (* size 0.5) rl:+gold+)))
```

The window's top left is 0, 0; x grows to the right and y downwards. Any real
number will do for a place or a size.

## Input

Plant a flower where the mouse is clicked, and let it grow:

```lisp
(defun plant ()
  (when (rl:mouse-pressed-p)
    (push (make-flower :x (rl:mouse-x) :y (rl:mouse-y) :hue (random 360) :petals (+ 5 (random 4)))
          *flowers*)))

(defun grow ()
  (dolist (flower *flowers*)
    (when (< (flower-size flower) 30)
      (incf (flower-size flower) (* 12 (rl:frame-time))))))

(defun frame ()
  (plant)
  (grow)
  (rl:clear #xDDE8D0FF)
  (rl:draw-text "A garden" 30 24 rl:+dark-green+ :size 28)
  (mapc #'draw-flower *flowers*))
```

`mouse-pressed-p` is true in the one frame in which the button goes down;
`mouse-down-p` is true as long as it is held. `frame-time` is the time since the last
frame, in seconds. Multiply speeds by it, and things move as fast on every screen.

## Mistakes

Make one: change `(incf (flower-size flower)` to `(incf (flower-size nil)` and
compile. The debugger opens, and the window waits. Among the restarts are:

- `RETRY-FRAME` draws the frame again. Mend the function, compile it, choose this,
  and go on where you were. Your flowers are still there.
- `SKIP-FRAME` gives this frame up and goes on with the next.
- `CLOSE-WINDOW` closes the window.

You can always look at the flowers, or change them, from the REPL:

```common-lisp
(setf (flower-hue (first *flowers*)) 200)
(rl:call-in-window (lambda () (setf *flowers* '())))
```

A single `setf` is fine from another thread. For more than that,
`call-in-window` has a function called at the beginning of the next frame.

## Widgets

Now tools for the gardener. Everything from `raclette.ui` goes inside `with-ui`,
and widgets go inside a window:

```lisp
(defvar *hue* 340)
(defvar *speed* 12.0)
(defvar *chosen* nil)

(defun tools ()
  (ui:window ("Garden" :x 540 :y 30 :width 240 :height 380)
    (ui:slider "Hue" *hue* 0 360)
    (ui:slider "Growth" *speed* 0.0 60.0 :format "~,1F")
    (when (ui:button "Pull them all up") (setf *flowers* '() *chosen* nil))
    (ui:separator "Flowers")
    (loop for flower in *flowers* for i from 1
          do (ui:with-id (flower)
               (when (ui:selectable (format nil "Flower ~D" i) (eq flower *chosen*))
                 (setf *chosen* flower))))))
```

Three things to see here:

- **There are no widget objects.** `(ui:button "Pull them all up")` draws a button
  and returns true if it was just clicked. If the button should not be there, do not
  call the function.
- **A slider takes a place,** as `setf` and `incf` do: `*hue*`, `(flower-size f)`,
  `(gethash :volume settings)`. It shows what is there and changes it. An integer
  stays an integer.
- **Widgets are told apart by their labels.** In a list, labels may be the same, so
  `with-id` adds something that is not: here, the flower itself.

A click on the tools should not plant a flower behind them. `ui:wants-mouse-p` says
whether the mouse is busy with the user interface:

```lisp
(defun plant ()
  (when (and (rl:mouse-pressed-p) (not (ui:wants-mouse-p)))
    (push (make-flower :x (rl:mouse-x) :y (rl:mouse-y) :hue *hue* :petals (+ 5 (random 4)))
          *flowers*)))

(defun grow ()
  (dolist (flower *flowers*)
    (when (< (flower-size flower) 30)
      (incf (flower-size flower) (* *speed* (rl:frame-time))))))

(defun frame ()
  (plant)
  (grow)
  (rl:clear #xDDE8D0FF)
  (rl:draw-text "A garden" 30 24 rl:+dark-green+ :size 28)
  (mapc #'draw-flower *flowers*)
  (when *chosen*
    (rl:draw-circle (flower-x *chosen*) (flower-y *chosen*) (+ 14 (flower-size *chosen*)) rl:+orange+ :outline 2))
  (ui:with-ui ()
    (tools)
    (when *chosen*
      (ui:window ("Flower" :x 540 :y 420)
        (ui:slider "Size" (flower-size *chosen*) 5.0 60.0)
        (ui:slider "Petals" (flower-petals *chosen*) 3 12)
        (ui:inspect-object *chosen* :label "as an object")))))
```

`inspect-object` shows any Lisp object and lets you change what is in it. It is the
quickest tool there is: with one line you have an editor for your own structures.

## Keep it

```lisp
(defun main ()
  (rl:run 'frame :title "Garden" :width 800 :height 600 :idle nil))
```

For a tool, rather than something that moves, give `:idle t`: a frame is then drawn
only when something happens, and the program costs nothing while it waits.

## From here

- [Drawing](drawing.md) and [User interfaces](ui.md) go through all there is.
- Run `(raclette-examples.widgets:main)` and press `M-.` on `ui:demo`: it holds every
  widget, and its source is the shortest answer to "how do I make one of those".
- [bricks](../examples/bricks.lisp) is a game and [tasks](../examples/tasks.lisp) a
  tool, both short.
- [Shipping](shipping.md) makes one file of it that you can give away.
