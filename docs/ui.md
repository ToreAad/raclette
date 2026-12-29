# User interfaces

All of this is in the package `raclette.ui`, nicknamed `ui`. It is for tools:
editors, debuggers, inspectors, the panel of sliders beside a game. For a program
that is to look like nothing but itself, see [Layout](layout.md); the two go together.

![Every widget](images/widgets.png)

- [The idea](#the-idea) · [Windows](#windows) · [Widgets](#widgets) · [Places](#places) · [Identity](#identity)
- [Where things go](#where-things-go) · [Trees, tabs and long lists](#trees-tabs-and-long-lists) · [Tables](#tables)
- [Menus and popups](#menus-and-popups) · [Drag and drop](#drag-and-drop) · [Selecting many](#selecting-many) · [Plots](#plots) · [The keyboard](#the-keyboard) · [Docking](#docking) · [Inspecting objects](#inspecting-objects)
- [Style](#style) · [Widgets of your own](#widgets-of-your-own) · [When something is odd](#when-something-is-odd)

## The idea

You call a function, and there is a button. It returns true if it was clicked. In the
next frame you call it again. If you do not, there is no button.

```lisp
(defvar *count* 0)

(defun frame ()
  (rl:clear #x30343CFF)
  (ui:with-ui ()
    (ui:window ("Counter" :x 40 :y 40)
      (ui:text "Counted to ~D" *count*)
      (when (ui:button "One more") (incf *count*))
      (when (> *count* 10)
        (ui:colored-text :warning "That will do.")))))
```

This is called immediate mode. There is no tree of widgets to build and keep in step
with your data, no callbacks and no events to connect. The window shows what your
data is, because it is made from it sixty times a second. raclette remembers only what is
nobody else's business: where a window is, how far it is scrolled, where the cursor
is in a text.

Use `with-ui` once a frame, after drawing what is to be behind it.

## Windows

```lisp
(defvar *show-help* t)

(ui:with-ui ()
  (ui:window ("Fits what is in it") (ui:text "Small"))
  (ui:window ("Has a size at first" :x 300 :y 40 :width 260 :height 200)
    (ui:text "Move it by the title, resize it at the edges, double-click to collapse it."))
  (ui:window ("Can be closed" :open *show-help*)
    (ui:text "The button in the corner sets *show-help* to nil."))
  (ui:window ("Status" :x 0 :y 400 :width 300 :height 40 :fixed t :title-bar nil)
    (ui:text "Stays where it is put")))
```

`:x`, `:y`, `:width` and `:height` count the first time. After that the user decides,
unless the window is `:fixed`. The body of a window that is collapsed, or behind another
tab, is not run.

A window is known by its title. If the title changes, give it an `:id` that does not:

```lisp
(defun document-window (path saved)
  (ui:window ((format nil "~A~:[ *~;~]" path saved) :id (list :document path))
    (ui:text "...")))
```

Where the user put a window is remembered for as long as the program runs, also while the window is not there,
if it is known by something that can be written down: a string, a number, a symbol, or a list of them. The `:id`
may also be an object of your own. Such a window is forgotten some seconds after it was last shown, so that the
object is not kept alive by it. `reset-ui` forgets all of it at once, as when a program begins anew, and
`focus-window` puts a window in front by its name.

When a click belongs to the user interface, your program should leave it alone.
`wants-mouse-p` and `wants-keyboard-p` say so.

## Widgets

The source of `ui:demo`, in [demo.lisp](../src/ui/demo.lisp), uses every one of these.

| | |
|---|---|
| Text | `text`, `dim-text`, `colored-text`, `wrapped-text`, `bullet-text`, `heading`, `value-text` |
| To click | `button`, `small-button`, `arrow-button`, `image-button`, `link`, `selectable` |
| To choose | `checkbox`, `radio-button`, `combo`, `list-box` |
| Numbers | `slider`, `drag`, `number-field`, `progress-bar` |
| To write | `text-field`, `text-area` |
| Colours | `color-field`, `color-picker` |
| Pictures | `image`, `plot`, `plot-lines`, `plot-bars` |

After a widget, these say more about it: `item-hovered-p`, `item-clicked-p` (with any
button), `item-active-p`, `item-entered-p` (Return was pressed) and `item-rectangle`.
`hint` shows a line of help when the mouse rests on it.

```lisp
(defvar *query* "")

(ui:with-ui ()
  (ui:window ("Find")
    (ui:text-field nil *query* :hint "Search")
    (when (ui:item-entered-p) (print *query*))
    (ui:with-disabled ((string= *query* ""))
      (ui:button "Find" :primary t))
    (ui:hint "Return does the same")
    (ui:text "~D letters" (length *query*))
    (when (ui:item-hovered-p)
      (ui:tooltip ()                                ; any widgets, beside the mouse
        (ui:text "Of at most 40:")
        (ui:progress-bar (/ (length *query*) 40) :width 120)))))
```

`tooltip` is what `hint` is made of: it shows the widgets in it beside the mouse, in the frames where it is called.

Double-click a slider or a drag to type a number. Text is edited as elsewhere: words
with Ctrl and the arrows, Ctrl+Z and Ctrl+Y, the clipboard, a double click for a word.
What is in a `:password` field cannot be copied.

## Places

A widget that changes something takes a place, like `setf`:

```lisp
(defstruct ship (name "Beagle") (speed 10.0) (armed nil))
(defvar *ship* (make-ship))
(defvar *settings* (make-hash-table))

(ui:with-ui ()
  (ui:window ("Ship")
    (ui:text-field "Name" (ship-name *ship*))
    (ui:slider "Speed" (ship-speed *ship*) 0 30)
    (ui:checkbox "Armed" (ship-armed *ship*))
    (ui:combo "Language" (gethash :language *settings*) '(:norsk :english) :key #'string-capitalize)))
```

It returns true in a frame in which the user changed the place. A number keeps its
kind: a slider from 0 to 30 gives whole numbers if the place holds one. A number that the program
has put outside the limits is shown as it is, and held to them once the user moves it. The forms in a
place are evaluated once in a frame, as `incf` has it, so `(aref boxes (next-index))` is safe.

If something is to happen when a value is set, make a `(setf name)` function, and the
widget will call it. There is no need for anything more.

## Identity

raclette tells widgets apart by their label and what they are inside. Two with the same
label in the same window are one to it, and it draws a warning over them to say so.
Give one of them an `:id`, or put them inside `with-id`:

```lisp
(defvar *fleet* (list (make-ship :name "Fram") (make-ship :name "Gjøa")))

(ui:with-ui ()
  (ui:window ("Fleet")
    (dolist (ship *fleet*)
      (ui:with-id (ship)
        (ui:text-field nil (ship-name ship) :width 120)
        (ui:same-line)
        (when (ui:button "Sink") (setf *fleet* (remove ship *fleet*)))))))
```

An id may be any object. Strings, numbers, symbols and lists are the same id when they
are `equal`; anything else is only the same as itself. In a list of things, use the
thing: then what belongs to it stays with it when the list is sorted.

## Where things go

Widgets go below each other. `same-line` puts the next beside the last:

```lisp
(ui:with-ui ()
  (ui:window ("Places" :width 320 :height 260)
    (ui:button "Left") (ui:same-line) (ui:button "Right")
    (ui:separator "A name for what follows")
    (ui:indent () (ui:text "Further in"))
    (ui:group ()                                   ; two lines that count as one widget
      (ui:text "One")
      (ui:text "Two"))
    (ui:same-line)
    (ui:button "Beside both")
    (ui:button "As wide as the window" :width :fill)
    (ui:spacing)                                   ; a little air, or (ui:spacing 20) for more
    (ui:gap 60 20)                                 ; the room of a widget, with nothing in it
    (ui:same-line)
    (ui:text "60 from the left")
    (ui:child ("scrolls" :height -30)              ; all the height but 30
      (dotimes (i 40) (ui:text "Line ~D" i)))
    (ui:text "Below it")))
```

A `:width` or `:height` is a number, `:fill`, or a negative number: all the room but so
much. `with-width` sets the width for many fields at once. `available-width` and
`available-height` say how much room there is, and `text-height` and `field-height` how high a line of text and
a button are in the style of the moment.

`child` is a part of a window that scrolls by itself. `:stick t` keeps it at its end
while lines are added, as a log should. The program scrolls a window or a child from inside it: `scroll-to-here` so
that the last widget is seen, and `scroll-to` to so far from the top.

```lisp
(defvar *wanted* nil "The line to show, when one was asked for.")

(ui:with-ui ()
  (ui:window ("Lines" :width 240 :height 220)
    (when (ui:button "Line 150") (setf *wanted* 150))
    (ui:same-line)
    (when (ui:button "The top") (setf *wanted* :top))
    (ui:child ("lines" :height :fill)
      (when (eq *wanted* :top) (ui:scroll-to 0))
      (dotimes (i 200)
        (ui:text "Line ~D" i)
        (when (eql i *wanted*) (ui:scroll-to-here)))   ; in the middle; :at 0 is the top
      (setf *wanted* nil))))
```

## Trees, tabs and long lists

```lisp
(defun show-tree (tree)
  (if (consp tree)
      (ui:tree-node ((princ-to-string (first tree)) :open t)
        (loop for branch in (rest tree) for i from 0
              do (ui:with-id (i) (show-tree branch))))
      (ui:tree-node ((princ-to-string tree) :leaf t))))

(ui:with-ui ()
  (ui:window ("Tree" :width 300 :height 400)
    (show-tree '(+ 1 (* 2 3) (sqrt 16)))
    (ui:section ("Can be folded" :open t) (ui:text "Inside"))
    (ui:tabs ("pages")
      (ui:tab ("First") (ui:text "One"))
      (ui:tab ("Second") (ui:text "Two")))))
```

The body of a node that is closed is not run, so a tree may be endless.

`do-visible` runs its body only for the lines that can be seen. A million are as quick
as ten:

```lisp
(ui:with-ui ()
  (ui:window ("A million" :width 200 :height 300)
    (ui:do-visible (i 1000000) (ui:text "Line ~:D" i))))
```

All lines must be as high as each other: a line of text, or `:height`.

## Tables

```lisp
(defvar *planets* '(("Mercury" 0.06 0) ("Venus" 0.82 0) ("Earth" 1.0 1) ("Mars" 0.11 2) ("Jupiter" 317.8 95)))
(defvar *order* nil)
(defvar *planet* nil)

(ui:with-ui ()
  (ui:window ("Planets" :width 360 :height 240)
    (ui:table ("planets" '("Name" ("Mass" :width 80 :align :right) ("Moons" :width 60 :align :right))
                         :height :fill :sort *order*)
      (dolist (planet (ui:sort-rows *planets* *order* #'first #'second #'third))
        (when (ui:row (:id (first planet) :clickable t :selected (eq planet *planet*))
                (ui:cell () (ui:text "~A" (first planet)))
                (ui:cell () (ui:text "~,2F" (second planet)))
                (ui:cell () (ui:text "~D" (third planet))))
          (setf *planet* planet))))))
```

The user can drag the lines between columns, and click a name to sort. raclette does not
sort for you: it puts `(column . :up)` or `(column . :down)` in the place after `:sort`.
`sort-rows` then does it, by a key for each column. A cell may hold any widget.
`do-visible-rows` is for tables with very many rows.

## Menus and popups

```lisp
(defvar *grid* t)

(ui:with-ui ()
  (ui:main-menu-bar ()
    (ui:menu ("File")
      (when (ui:menu-item "Save" :shortcut "Ctrl+S") (print :save))
      (ui:separator)
      (when (ui:menu-item "Quit") (rl:close-window)))
    (ui:menu ("View")
      (ui:menu-toggle "Grid" *grid*)))
  (when (ui:shortcut-p "Ctrl+S") (print :save))      ; the menu only shows it

  (ui:window ("Popups" :x 40 :y 80)
    (ui:menu-bar ()                                  ; the same, for one window
      (ui:menu ("Edit")
        (ui:menu-item "Undo" :shortcut "Ctrl+Z")))
    (ui:button "Press my right button")
    (ui:context-menu ()
      (ui:menu-item "Cut")
      (ui:menu-item "Copy"))
    (when (ui:button "Delete...") (ui:open-popup "Really?"))
    (ui:modal ("Really?")
      (ui:text "It will be gone.")
      (when (ui:button "Delete" :primary t) (print :gone) (ui:close-popup))
      (ui:same-line)
      (when (ui:button "Keep") (ui:close-popup)))))
```

`main-menu-bar` is along the top of everything, and `menu-bar` is the first thing in a window.

A popup is opened by name once, and then shown for as long as it is open, which `popup-open-p` tells. `popup` is
the plain one, which a click elsewhere closes; `modal` waits for an answer.

## Drag and drop

`drag-source`, after a widget, lets it be dragged with any object. `drop-target`, after
another, runs its body when something is dropped there:

```lisp
(defvar *crew* (list "Ada" "Grace" "Barbara"))
(defvar *captain* nil)

(defun move-beside (item place side list)
  "LIST with ITEM moved to before or after PLACE."
  (if (eq item place)
      list
      (loop for other in (remove item list)
            when (and (eq other place) (eq side :before)) collect item
            collect other
            when (and (eq other place) (eq side :after)) collect item)))

(ui:with-ui ()
  (ui:window ("Crew" :width 240 :height 200)
    (dolist (name *crew*)
      (ui:selectable name nil)
      (ui:drag-source (name) (ui:text "~A goes where?" name))     ; what follows the mouse
      (ui:drop-target (other :test #'stringp :side side)          ; between the rows
        (setf *crew* (move-beside other name side *crew*))))
    (ui:button (format nil "Captain: ~A" *captain*))
    (ui:drop-target (name :test #'stringp)                        ; on the button
      (setf *captain* name))))
```

`:test` says what may be dropped: nothing else lights the target up. With `:side`, a
variable, a line is drawn above or below the widget, and the variable is `:before` or
`:after`. Escape calls it off.

## Selecting many

`multi-select` keeps a list of what is selected in a place. Give it all there is to select
from, in the order it is shown, and after each widget say with `select-item` what it stands for:

```lisp
(defvar *files* '("clip.wav" "notes.org" "photo.png" "todo.org"))
(defvar *selected* '())

(ui:with-ui ()
  (ui:window ("Files" :width 240 :height 200)
    (ui:multi-select ("files" *selected* *files*)
      (dolist (file *files*)
        (ui:selectable file (member file *selected* :test #'equal))
        (ui:select-item file)))
    (ui:text "~D selected" (length *selected*))))
```

A click selects one line, with Ctrl one more or one less, and with Shift all from the one
clicked before. Dragging the mouse draws a box, from a line or from the empty room beside
them, and with Ctrl or Shift it adds to what is selected. Space does what a click does.

It works for a `row` that is `:clickable` too, and with `do-visible`: a range goes through
lines that are not drawn. If the lines are numbered, give the number of them, as in
`(ui:multi-select ("lines" *selected* 1000000) ...)`. A line that is also a `drag-source`
is dragged, and the box then begins beside it.

## Plots

`plot-lines` and `plot-bars` are for a glance. `plot` has axes, for measuring. It takes a list
of lines, each a label, its values, and options:

```lisp
(defvar *seconds* '(0 1 2 3 4 5 6))
(defvar *celsius* '(18.2 18.9 21.4 nil 25.0 24.1 22.8))       ; nil is a gap

(ui:with-ui ()
  (ui:window ("Oven" :width 420 :height 300)
    (ui:plot "temperature" (list (list "Inside" *celsius* :xs *seconds*)
                                 (list "Wanted" '(20 25) :xs '(0 6) :color rl:+gold+)
                                 (list "By hand" '(19 24.5) :xs '(1.5 4.2) :kind :points))
             :height :fill :low 15 :format "~,1F °C")))
```

The wheel zooms around the mouse, and dragging moves the plot; on the numbers of an axis they
change only that axis. A double click goes back to what the program asked for: all there is,
or what `:low`, `:high`, `:x-low` and `:x-high` say. Pointing at the plot shows the
values there. The numbers in `:xs` must not get smaller along the way. When there are more
points than pixels no peak is left out. Only points in view cost time: ten thousand take a
millisecond or two, and a hundred thousand most of a frame.

For data that keeps coming, draw the plot from where you gather it, and let `:x-low` and
`:x-high` follow the clock: see [signals](../examples/signals.lisp).

## The keyboard

Everything but moving, resizing and dragging can be done without the mouse:

| | |
|---|---|
| Tab, Shift+Tab | to the next widget of the window, and the one before |
| Arrows | to the widget in that direction; in a number, left and right change it; in a tree, they open and close |
| Space, Return | use the widget: press, tick, choose, open; in a number, type it |
| Page Up, Page Down | scroll |
| Alt | to the menu bar, and back |
| Ctrl+Tab, Ctrl+Shift+Tab | to the next window, and the one before |
| Menu, Shift+F10 | what the right button does, for `context-menu` |
| Delete | close a tab that can be closed |
| Escape | leave a field, close a popup, let go of the keyboard |

The widget that has the keyboard gets a ring around it. The arrows do nothing until Tab,
Alt or Ctrl+Tab has given the keyboard to a widget, so a game beside a panel can use them.
In a field of text they move the cursor, and Tab leaves it. In `do-visible` and
`do-visible-rows` the arrows go from line to line, and Tab past all of them.

A widget of your own made with `invisible-button` takes part like the others.

## Fingers

A finger that moves scrolls the pane under it, and what it came down on is not clicked. A slider is pulled sideways,
and what is a [drag source](#drag-and-drop) is picked up by resting on it a moment. To rest half a second is the right
button, as `item-clicked-p :right` and `context-menu` have it. A tap on a `drag` or a `number-field` lets it be typed.

`*touch-sizes*` has measures that fingers can hit. On [Android](android.md) they are in the style from the start; on a
computer with a touch screen, put them there:

```lisp
(setf ui:*style* (append ui:*touch-sizes* ui:*dark-style*))
```

## Docking

`dock-space` gives the window over to a dock. Any window can then be dragged into it, by
its title, and beside or into another. The layout is a list, and this is how a program
starts out:

```lisp
(defun frame ()
  (rl:clear #x16181DFF)
  (ui:with-ui ()
    (ui:dock-space :layout '(:row 0.25                 ; a quarter to the left
                             ("Files" "Outline")       ; two tabs
                             (:column 0.7              ; 70% above
                              ("Source")
                              ("Console"))))
    (ui:window ("Files") (ui:text "files"))
    (ui:window ("Outline") (ui:text "outline"))
    (ui:window ("Source" :padding 0) (ui:text "source"))
    (ui:window ("Console") (ui:text "console"))))
```

A window whose name is in the layout is docked there; the others float. `(dock-layout)`
is the layout as it is now, and can be set. `save-layout` and `load-layout` keep it in a
file, with the places of floating windows and which of them are collapsed, so the user finds everything
as it was. The layout given to `dock-space` is for when there is no such file.
[workbench](../examples/workbench.lisp) is a whole program made in this way.

## Inspecting objects

```lisp
(ui:with-ui ()
  (ui:window ("Inspector" :width 340 :height 300)
    (ui:inspect-object *ship* :label "*ship*" :open t)))
```

Structures, instances, lists, vectors and hash tables open up as trees, and numbers,
strings and booleans in them can be changed. To show a class in your own way, define a
method that lists its parts:

```lisp
(defmethod ui:object-parts ((ship ship))
  (list (list "name" (ship-name ship) (lambda (new) (setf (ship-name ship) new)))
        (list "arrives in" (/ 1000 (max 1 (ship-speed ship)))))) ; no setter: it is only shown
```

## Style

A style is a plist of colours and measures. `*dark-style*` and `*light-style*`, in
[style.lisp](../src/ui/style.lisp), list all the names.

```common-lisp
(setf ui:*style* ui:*light-style*)
(setf ui:*style* (list* :accent #xE07A5FFF :radius 0 :font-size 16 ui:*dark-style*))
```

```lisp
(ui:with-ui ()
  (ui:window ("Careful")
    (ui:with-style (:button #x8C2F39FF :button-hot #xB23A48FF)   ; only here
      (ui:button "Format the disk"))))
```

## Widgets of your own

A widget is a function. `invisible-button` takes the room and listens to the mouse;
`item-rectangle` says where it is; the drawing is `rl` as usual, with colours from the
style by `ink`.

```lisp
(defun toggle-switch (label on)
  "A switch. Returns what it is now set to."
  (when (ui:invisible-button label 40 22) (setf on (not on)))
  (multiple-value-bind (x y width height) (ui:item-rectangle)
    (rl:draw-rectangle x y width height (if on (ui:ink :accent) (ui:ink (if (ui:item-hovered-p) :field-hot :field)))
                       :radius (/ height 2))
    (rl:draw-circle (if on (- (+ x width) 11) (+ x 11)) (+ y 11) 8 rl:+white+))
  (ui:same-line)
  (ui:text "~A" label)
  on)

(defvar *wifi* t)

(ui:with-ui ()
  (ui:window ("Switch") (setf *wifi* (toggle-switch "Wireless" *wifi*))))
```

If it must remember something from frame to frame, use `(remembered (make-id label))`,
which is a place. It is kept for as long as the program runs; but what is remembered inside `with-id` of an object, or
under an `:id` that is one, is forgotten when it has not been shown for ten minutes or so, since the object may be gone. To draw something large, such as a graph or a level, do the same with a
large `invisible-button` and `rl:with-clip` around the drawing.

## When something is odd

- **A widget changes when another is used, or a warning is drawn over two:** they have
  the same id. See [Identity](#identity).
- **"The window ... is there twice":** two calls to `window` have the same title.
- **A value jumps back:** something in your program sets it again in every frame.
- **The mouse does something behind the window:** ask `wants-mouse-p` first.
- **With `:idle t` something does not move:** call `rl:request-frame` while it does.
