# Layout

`raclette.layout`, nicknamed `lay`, puts boxes inside boxes and works out how large each
is and where. It draws the boxes too. It comes from Clay, and is for programs that are to
look like nothing but themselves: a start screen, a reader, a shop, the score of a game.

![A page made of boxes](images/page.png)

The [example](../examples/page.lisp) above has no sizes worked out by hand. Make its
window narrow, and the cards go into one column.

## Boxes

```lisp
(defpackage #:my-page
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:lay #:raclette.layout) (#:ui #:raclette.ui)))
(in-package #:my-page)

(defun frame ()
  (rl:clear #xFBF7F0FF)
  (lay:with-layout ()
    (lay:box (:width :grow :height :grow :padding 16 :gap 16)
      (lay:box (:width 200 :height :grow :background rl:+white+ :radius 8 :padding 12)
        (lay:text "A side bar" :color rl:+dark-gray+))
      (lay:box (:width :grow :height :grow :background rl:+white+ :radius 8 :padding 12)
        (lay:text "The rest. This text is broken into lines that fit, and the box grows with it."
                  :color rl:+dark-gray+)))))
```

A box has options in the first parentheses and its contents after. As with
`raclette.ui`, it is all made anew for each frame, so `loop`, `when` and functions of
your own are how a layout is put together.

`with-layout` uses the whole window, or the part given by `:x`, `:y`, `:width` and
`:height`. What is in it goes from the top down.

## Sizes

`:width` and `:height` are each one of:

| | |
|---|---|
| `:fit` | as large as what is inside; this is so if nothing is said |
| `:grow` | takes what is left, shared evenly with others that grow |
| `200` | just that |
| `(:percent 30)` | a share of the box around, without its padding and gaps |
| `(:fit 100 300)`, `(:grow 100 300)` | the same, but no smaller and no larger; if the two disagree, the first counts |

If there is too little room, the largest boxes that can shrink do so first. Text shrinks
to its longest word, and gets more lines; with `:wrap nil` it keeps the lines it was written with. An empty box that grows pushes what follows
to the far end:

```lisp
(defun toolbar ()
  (lay:box (:width :grow :padding '(12 8) :gap 8 :align-y :center :background #xE8DDCFFF)
    (lay:text "Title" :size 20)
    (lay:box (:width :grow))
    (lay:text "right at the end")))
```

## Inside a box

- `:direction` is `:row`, side by side, or `:column`. A row is the default.
- `:padding` is a number, `(x y)` or `(left top right bottom)`. `:gap` is between things.
- `:align-x` and `:align-y` say where things go when there is room to spare.

```lisp
(defun in-the-middle ()
  (lay:box (:width :grow :height :grow :align-x :center :align-y :center)
    (lay:text "In the middle" :size 32)))
```

## How it looks

`:background`, `:radius`, `:border` (a thickness, or `(thickness color)`) and `:image`,
with `:aspect` to keep the image's shape. For anything else, `:draw` takes a function of
x, y, width and height, which may use all of `rl`:

```lisp
(defun meter (share)
  (lay:box (:width :grow :height 12
            :draw (lambda (x y width height)
                    (rl:draw-rectangle x y width height #xE8DDCFFF :radius 6)
                    (rl:draw-rectangle x y (* share width) height rl:+orange+ :radius 6)))))
```

## The mouse

`hovered-p` and `clicked-p` are about the box they are called in, also in its options:

```lisp
(defun push-button (label)
  "A button made from nothing. Returns true if it was clicked."
  (let ((clicked nil))
    (lay:box (:id label :padding '(14 8) :radius 6
              :background (if (lay:hovered-p) rl:+orange+ rl:+gold+))
      (when (lay:hovered-p) (rl:set-cursor :pointer))
      (when (lay:clicked-p) (setf clicked t))
      (lay:text label))
    clicked))
```

They go by where the box was in the last frame, since this one is not laid out yet. That
is not something one sees. Boxes are known by their place among the others; give an
`:id` to one that comes and goes, or that you want to ask about elsewhere.
`(box-rectangle id)` says where a box is.

An id is anything that is `equal` to itself in the next frame: a string, a keyword, a list such as
`(list :row 3 :cell 2)`. Each box of a layout must have its own, or what is remembered of one is of the
other too; there is a warning the first time two have the same, as two of the buttons above with one label would.

## Scrolling

`:scroll :y` lets what is inside be larger than the box, and the wheel moves it.
`scroll-position` is a place. A finger pulls what is inside along. Where a row that scrolls sideways is in a
page that scrolls down, the wheel moves the page, and a finger the one that can go the way it goes.

```lisp
(defun long-list (items)
  (lay:box (:id "items" :direction :column :width :grow :height :grow :scroll :y :gap 6)
    (dolist (item items) (lay:text item))))
```

## Floating

`:float` takes a box out of the row and puts it over the others: a badge, a menu, a
dialog. Its `:point` is put `:at` a point of the box it is in, then moved by `:x` and
`:y`:

```lisp
(defun badge (text)                                ; in the top right corner of the box around
  (lay:box (:float '(:at (:right :top) :point (:center :center)) :padding '(6 2) :radius 9 :background rl:+red+)
    (lay:text text :size 12 :color rl:+white+)))

(defun dialog ()                                   ; in the middle of the window
  (lay:box (:float '(:to :root :at (:center :center) :point (:center :center) :z 10) :padding 24 :radius 10
            :background rl:+white+ :border 1)
    (lay:text "Are you sure?")))
```

`:to` names another box to float from, by its id, which may float too. A higher `:z` is in front, and takes
the mouse from what is behind; of two that are as high, the later one is in front.

A floating box is drawn whole, wherever the box it floats from is: a menu may reach out of a list that scrolls.
A badge should not, and `:clip t` among its options cuts it off where the box it floats from is cut off.

## Several layouts

A frame may have more than one `with-layout`, each in its own part of the window, if all but one are given an
`:id`. The names of their boxes are still one set, and a floating box of one is in front of the others.

## Beside Clay

For those who know Clay, what is not the same:

- A layout is drawn at its end. There is no list of commands to draw from.
- A name given twice is warned of once, not in each frame, and so is a box to float from that is not there.
- `:wrap nil` is Clay's wrapping at newlines. There is no text that ignores them.
- The wheel and a finger scroll the innermost box that can go their way, not the innermost that scrolls.
- `:clip t` in `:float` is Clay's `clipTo` the attached parent. As in Clay, it must be asked for.
- There are no borders between children.

## Together with raclette.ui

Let the layout decide where, and put a `ui` window there:

```lisp
(defvar *volume* 0.5)

(defun frame ()
  (rl:clear #xFBF7F0FF)
  (lay:with-layout ()
    (lay:box (:width :grow :height :grow :gap 16 :padding 16)
      (lay:box (:id "stage" :width :grow :height :grow :background #xE8DDCFFF :radius 8))
      (lay:box (:id "tools" :width 260 :height :grow))))
  (ui:with-ui ()
    (multiple-value-bind (x y width height) (lay:box-rectangle "tools")
      (when x
        (ui:window ("Tools" :x x :y y :width width :height height :fixed t)
          (ui:slider "Volume" *volume* 0 1))))))
```
