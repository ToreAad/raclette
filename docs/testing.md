# Testing

raclette can draw without a window, in plain Lisp. So a program made with it can be
tested, buttons and all, on a machine with no display and no SDL.

## Pictures

`with-image` draws on a new image:

```lisp
(defun badge-image ()
  (rl:with-image (64 64)
    (rl:clear rl:+white+)
    (rl:draw-circle 32 32 24 rl:+red+)))

(assert (= rl:+red+ (rl:pixel (badge-image) 32 32)))
```

```common-lisp
(rl:save-image (badge-image) "badge.png")
```

## Programs

`make-offscreen-window` makes a window that is only an image, and `frame` draws one
frame in it. After the function come the events that happen before the frame. `frame`
returns the picture.

```lisp
(defvar *clicks* 0)
(defvar *where* nil)

(defun view ()
  (rl:clear rl:+black+)
  (ui:with-ui ()
    (ui:window ("Test" :x 20 :y 20)
      (when (ui:button "Press") (incf *clicks*))
      (multiple-value-bind (x y width height) (ui:item-rectangle)
        (setf *where* (list (+ x (/ width 2)) (+ y (/ height 2))))))))

(let ((window (rl:make-offscreen-window 400 300)))
  (rl:frame window 'view)
  (rl:frame window 'view)
  (rl:frame window 'view (list* :mouse-move *where*))
  (rl:frame window 'view '(:mouse-down :left))
  (rl:frame window 'view '(:mouse-up :left))
  (assert (= 1 *clicks*)))
```

A frame offscreen always takes a sixtieth of a second, however fast it is drawn, so
what moves is at the same place every time.

Each such window has a user interface and a layout of its own, which begin empty. A test
starts from nothing, whatever the tests before it did, and it does not disturb a window
that is open on the desktop while it runs. So what the interface remembers is asked for
in a frame of the window, as `*where*` is above.

## Events

| | |
|---|---|
| `(:mouse-move x y)` | `(:mouse-move x y dx dy :touch)` is a finger |
| `(:mouse-down button)`, `(:mouse-up button)` | `(:mouse-down :left 2)` is a double click, `(:mouse-down :left 1 :touch x y)` a finger |
| `(:finger-down id x y)`, `(:finger-move id x y)`, `(:finger-up id)` | for `fingers`; the first finger also has the events of the mouse |
| `(:wheel x y)` | y is positive away from the user |
| `(:key-down key)`, `(:key-up key)` | `(:key-down key repeated character modifiers)`: whether it repeats, the sign printed on it, and a list of what is held: `:shift`, `:ctrl`, `:alt`, `:altgr`, `:super` |
| `(:text string)` | what is typed in a text field |
| `(:drop-file path)` | also what `choose-file` brings on [Android](android.md) |
| `(:gamepad-down id button)`, `(:gamepad-up id button)`, `(:gamepad-axis id axis value)` | |
| `(:resize width height density)`, `(:focus)`, `(:focus-lost)`, `(:exposed)`, `(:sound-device-added)`, `(:close)` | |
| `(:background)`, `(:foreground)`, `(:keyboard-hidden)`, `(:back)` | on [Android](android.md) |

Two things to know. A user interface needs a frame or two before windows that fit their
contents have found their size, so draw a few before you click. And a click takes
separate frames for down and up, as it does in life.

## What it cannot show

There are no shaders offscreen. Everything else is drawn as OpenGL would, but not to the
last bit: the edges of shapes may differ by a shade. `tests/gl.lisp` compares the two, and
[tests.lisp](../tests/tests.lisp) is a larger example of all of the above.
