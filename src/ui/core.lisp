(in-package #:raclette.ui)

;;; The immediate mode. A widget is a function that is called in every frame:
;;; it draws itself, looks at the mouse and keyboard, and returns what
;;; happened. The program keeps its own data in its own variables, and there
;;; are no widget objects to keep in step with it. What must be remembered
;;; from one frame to the next is here, and is little: which widget the mouse
;;; holds, which has the keyboard, and where the windows are.

(defstruct (pane (:copier nil))
  "An area that widgets are laid out in: a window, a part of one that scrolls,
a popup or a tooltip."
  (id 0 :type fixnum)
  (name nil)                            ; what the program calls it
  (title "" :type string)
  (kind :window :type (member :window :child :popup :tooltip :bar :dock))
  (parent nil) (root nil)               ; the pane it is in, and the outermost one
  (depth 0 :type fixnum)                ; how many popups are open at or below it
  (x 0.0 :type single-float) (y 0.0 :type single-float)
  (width 0.0 :type single-float) (height 0.0 :type single-float)
  ;; The part inside the title bar and scroll bars.
  (inner-x 0.0 :type single-float) (inner-y 0.0 :type single-float)
  (inner-width 0.0 :type single-float) (inner-height 0.0 :type single-float)
  (content-width 0.0 :type single-float) (content-height 0.0 :type single-float) ; as of last time
  (scroll-x 0.0 :type single-float) (scroll-y 0.0 :type single-float)
  (scroll-goal nil :type (or null single-float)) ; where scrolling is on its way to
  (stick nil)                           ; it is at its end, and is to stay there
  ;; Where the next widget goes.
  (left 0.0 :type single-float)         ; where lines begin
  (top 0.0 :type single-float)
  (cursor-x 0.0 :type single-float) (cursor-y 0.0 :type single-float)
  (line-height 0.0 :type single-float)
  (last-x 0.0 :type single-float) (last-y 0.0 :type single-float) (last-height 0.0 :type single-float)
  (text-start nil :type (or null fixnum)) ; the first vertex of a line that is only text so far
  (max-x 0.0 :type single-float) (max-y 0.0 :type single-float)
  (item-width nil)
  (padding nil) (gap nil)               ; if not those of the style
  (draw-list nil)
  (frame -1 :type fixnum)               ; when it was last there
  (hidden nil)                          ; it is laid out but not shown, to find its size
  (fits nil)                            ; it takes the size of what is in it
  (collapsed nil) (full-height 0.0 :type single-float) ; its height when it is not collapsed
  (dock nil)                            ; the leaf of the dock it is in
  (close nil))                          ; what its close button calls, or nil

(defstruct (popup (:copier nil))
  (id 0 :type fixnum) (x 0.0) (y 0.0) (modal nil) (pane nil) (frame 0 :type fixnum)
  (owner nil)                           ; the widget the keyboard goes back to when it closes
  (menu nil)                            ; it is that of a MENU
  (flip nil))                           ; where its right edge goes if there is no room to the right of X

(defstruct (stop (:copier nil))
  "A widget the keyboard can go to, and where it was drawn: see keys.lisp."
  (id 0 :type fixnum) (pane nil)
  (x 0.0 :type single-float) (y 0.0 :type single-float)
  (width 0.0 :type single-float) (height 0.0 :type single-float)
  (keys '())                            ; the arrows it uses itself, or T for all keys but Tab
  (kind nil)                            ; :BAR for a menu in a bar, :CHOSEN for the choice in a list
  (line nil))                           ; the line of a DO-VISIBLE it is in: (list . index)

(defstruct (ui (:copier nil))
  "All that a user interface remembers."
  (frame 0 :type fixnum)
  (panes (make-hash-table) :type hash-table)
  (order '() :type list)                ; the outermost panes, from back to front
  (hot nil) (hot-before nil)            ; the widget under the mouse
  (hot-count 0 :type fixnum)            ; how many widgets had the id in HOT this frame
  (active nil) (active-seen nil)        ; the widget that holds the mouse
  (active-pull nil)                     ; which way it can be pulled: see INTERACT
  (panning nil)                         ; the pane that a finger scrolls
  (grab-x 0.0 :type single-float) (grab-y 0.0 :type single-float) ; where in it, or its value then
  (grabbed nil)
  (keyboard nil) (keyboard-seen nil)    ; the widget that has the keyboard
  (keyboard-shown nil)                  ; it came there by a key, so show where
  (stops '() :type list)                ; where the keyboard can go in this frame, the last first
  (last-stop nil)                       ; where it was in the last frame
  (alt nil)                             ; Alt went down, and nothing else has happened since
  (before-menu nil)                     ; what had the keyboard before the menu bar did
  (menu-to-open nil)                    ; the id of the menu the arrows have gone to
  (entering nil)                        ; the window the keyboard is on its way to, and until when
  (windows '() :type list)              ; the windows of this frame, the last first
  (hovered nil)                         ; the outermost pane under the mouse
  (focused nil)                         ; the window last worked in
  (moving nil)                          ; the window being moved
  (wheel-taken nil)                     ; the widget under the mouse uses the wheel, so nothing scrolls
  (cargo nil)                           ; what is dragged from one widget to another: see drag.lisp
  (popups '() :type list)               ; the open popups, each opened from the one before it
  (popups-before '() :type list)        ; those open at the end of the last frame
  (closed '() :type list)               ; the ids of popups that the last click closed
  (memory (make-hash-table) :type hash-table) ; what widgets remember, by id, each with the frame it was last asked for
  (item-id nil) (item-hovered nil) (item-clicked nil) (item-changed nil) (item-entered nil)
  (item-x 0.0) (item-y 0.0) (item-width 0.0) (item-height 0.0)
  (hover-time 0.0 :type single-float)   ; how long the mouse has been over the same widget
  ;; The same for a widget that the mouse can do nothing with, such as text, which is known by its place.
  (linger nil) (linger-time 0.0 :type single-float) (linger-frame -1 :type fixnum)
  (work-x 0.0) (work-y 0.0) (work-width 0.0) (work-height 0.0) ; the window less its menu bar
  (dock nil) (dock-pane nil)            ; see dock.lisp
  (dock-given nil)                      ; the dock has been given a layout, which may be none
  (cancelled nil)                       ; Escape called off a drag in this frame, and does nothing more
  (editor nil))                         ; see edit.lisp

(defconstant +first-id+ 5381 "The id that all others begin with.")

(defvar *ui* (make-ui)
  "The user interface that widgets belong to. A window in memory has one of its
own; the window on the desktop has this one.")
(defvar *pane* nil "The pane that widgets are put in.")
;; A frame of another window, drawn inside the body of a pane of this one, is in no pane.
(keep-by-window '*pane* (constantly nil))
(defvar *id* +first-id+ "The id that the ids of widgets begin with.")
(declaim (type ui *ui*) (type fixnum *id*))

(keep-by-window '*ui* 'make-ui)

;;; Identity. The widget that is held must be told from the others in the next
;;; frame, though it is not an object: by its label, and by the labels and
;;; WITH-ID it is inside.

(defvar *object-numbers* (tg:make-weak-hash-table :weakness :key :test #'eq))
(defvar *object-counter* 0)

(defun object-number (object)
  "A number for OBJECT that stays the same as long as it lives."
  (or (gethash object *object-numbers*)
      (setf (gethash object *object-numbers*) (incf *object-counter*))))

(defconstant +id-mask+ #+emscripten #x1FFFFFFF #-emscripten #xFFFFFFFF
  "The bits of an id: 32, or as many as a fixnum has in a web page, where a word is 32 bits.")

;; An id that has an object in it, or above it, is below zero: the object may go, and then what is known
;; by the id can never be asked for again. See FORGET-MEMORY.
(declaim (inline of-object mix-id))
(defun of-object (id)
  (declare (type fixnum id))
  (logior id (lognot +id-mask+)))

(defun mix-id (id number)
  (declare (type fixnum id number))
  (let ((mixed (logand +id-mask+ (* 16777619 (logxor (logand id +id-mask+) (logand number +id-mask+))))))
    (if (minusp id) (of-object mixed) mixed)))

;; The product is too large for a fixnum in a web page, but C lets go of what is too much.
#+ecl
(define-compiler-macro mix-id (id number)
  `(ffi:c-inline (,id ,number +id-mask+) (:fixnum :fixnum :fixnum) :fixnum
                 "(cl_fixnum)((((uint64_t)16777619 * (((uint64_t)#0 ^ (uint64_t)#1) & #2)) & #2) | (#0 < 0 ? ~#2 : 0))"
                 :one-liner t :side-effects nil))

(defun make-id (thing &optional (id *id*))
  "The id for THING inside ID. Strings, symbols, numbers and lists are the same
when they are EQUAL; any other object is the same only as itself, and its id, and those inside it, are below zero."
  (declare (type fixnum id))
  (etypecase thing
    (string (let ((id (mix-id id 1)))
              (loop for char across thing do (setf id (mix-id id (char-code char))))
              id))
    ;; MIX-ID sees as much of a number as an id has bits, so a large one is given to it in two parts.
    (fixnum (let ((id (mix-id (mix-id id 2) thing)))
              (if (<= 0 thing +id-mask+) id (mix-id id (ash thing (- (integer-length +id-mask+)))))))
    (keyword (mix-id (mix-id id 3) (sxhash thing)))
    ;; SXHASH may know a symbol by its name alone, and A is not :A, nor the A of another package.
    (symbol (let ((package (symbol-package thing)))
              (mix-id (mix-id (mix-id id 3) (sxhash thing)) (if package (sxhash (package-name package)) 1))))
    ((or number character) (mix-id (mix-id id 3) (sxhash thing)))
    (cons (list-id thing id))
    (t (of-object (mix-id (mix-id id 5) (object-number thing))))))

(defun list-id (list id)
  "The id for LIST inside ID. Past a thousand conses, what is left is known only as itself, so that
a list may go in circles."
  (declare (type fixnum id))
  (let ((left 1000))
    (declare (type fixnum left))
    (labels ((walk (thing id)
               (declare (type fixnum id))
               (cond ((atom thing) (make-id thing id))
                     ((minusp (decf left)) (of-object (mix-id (mix-id id 5) (object-number thing))))
                     (t (walk (cdr thing) (walk (car thing) (mix-id id 4)))))))
      (walk list id))))

(defmacro with-id ((thing) &body body)
  "Keep the widgets in BODY apart from others with the same labels. THING may be
any object: in a list of things, use each thing itself."
  `(let ((*id* (make-id ,thing))) ,@body))

(defun remembered (id &optional default)
  "What was remembered under ID, or DEFAULT. Setf-able. It is kept for as long as the program runs, unless ID was
made of an object or inside one, as in WITH-ID: then it is forgotten when nothing has asked for it in ten minutes
of frames, since the object may be gone."
  (let* ((ui *ui*) (cell (gethash id (ui-memory ui))))
    (cond (cell (setf (car cell) (ui-frame ui))
                (cdr cell))
          (t default))))
(defun (setf remembered) (value id &optional default)
  (declare (ignore default))
  (let* ((ui *ui*) (cell (gethash id (ui-memory ui))))
    (if cell
        (setf (car cell) (ui-frame ui) (cdr cell) value)
        (setf (gethash id (ui-memory ui)) (cons (ui-frame ui) value)))
    value))

(defun forget-memory (ui)
  "Forget what was remembered under the id of an object, or of something inside one, and not asked for in 36000
frames. An id does not say which object it came of, so it is not known whether that is gone; but a tree that was
collapsed for a while is not to find its nodes closed, so this waits much longer than FORGET-PANES."
  (let ((frame (ui-frame ui)) (memory (ui-memory ui)))
    (loop for id being the hash-keys of memory using (hash-value cell)
          when (and (minusp id) (< (car cell) (- frame 36000)))
            do (remhash id memory))))

;;; Places. A widget that changes a value is a macro that takes the place the
;;; value is in, as SETF does.

(defun place-parts (place environment)
  "What a macro needs to read and write PLACE with the forms in it evaluated
once, as values: bindings for a LET*, a form that reads the place, and a
function that makes the form that stores in it what another form returns."
  (multiple-value-bind (variables values stores setter getter) (get-setf-expansion place environment)
    (values (mapcar #'list variables values)
            getter
            (lambda (form) `(multiple-value-bind ,stores ,form ,setter)))))

;;; Layout: where the next widget goes.

(defun pane-right (pane)
  "Where the room for widgets ends on the right."
  (- (+ (pane-inner-x pane) (pane-inner-width pane)) (style-padding pane)))

(defun style-padding (pane)
  "The room between the edge of PANE and the widgets in it."
  (f32 (or (pane-padding pane)
               (style (if (member (pane-kind pane) '(:bar :tooltip)) :field-x :padding)))))

(defun available-width ()
  "How much room there is to the right of where the next widget goes."
  (max 1.0 (- (pane-right *pane*) (pane-cursor-x *pane*))))

(defun available-height ()
  "How much room there is below where the next widget goes, without scrolling."
  (max 1.0 (- (+ (pane-inner-y *pane*) (pane-inner-height *pane*))
              (style-padding *pane*) (pane-cursor-y *pane*))))

(defun place-item (width height &key text)
  "Take room for a widget; return its left and top as values. If TEXT, it is a
piece of text, and is put in the middle of a line with taller things on it,
whether they come before or after."
  (let* ((pane *pane*) (ui *ui*) (width (f32 width)) (height (f32 height))
         (x (pane-cursor-x pane)) (y (pane-cursor-y pane)) (line (pane-line-height pane)))
    (cond ((and text (> line height)) (incf y (fround (/ (- line height) 2))))
          ((and (pane-text-start pane) (> height line) (plusp line))
           (move-vertices (pane-text-start pane) 0 (fround (/ (- height line) 2)))
           (setf (pane-text-start pane) nil)))
    (cond ((not text) (setf (pane-text-start pane) nil))
          ((zerop line) (setf (pane-text-start pane) (vertex-count))))
    (let ((line (max line height)))
      (setf (ui-item-x ui) x (ui-item-y ui) y (ui-item-width ui) width (ui-item-height ui) height
            (ui-item-id ui) nil (ui-item-hovered ui) nil (ui-item-clicked ui) nil
            (ui-item-changed ui) nil (ui-item-entered ui) nil
            (pane-max-x pane) (max (pane-max-x pane) (+ x width))
            (pane-max-y pane) (max (pane-max-y pane) (+ (pane-cursor-y pane) line))
            (pane-last-x pane) (+ x width) (pane-last-y pane) (pane-cursor-y pane)
            (pane-last-height pane) line
            (pane-cursor-x pane) (pane-left pane)
            (pane-cursor-y pane) (+ (pane-cursor-y pane) line (or (pane-gap pane) (style :gap-y)))
            (pane-line-height pane) 0.0))
    (values x y)))

(defun same-line (&key gap at)
  "Put the next widget to the right of the last one, GAP from it, or AT that far
from where lines begin."
  (let ((pane *pane*))
    (setf (pane-cursor-x pane) (if at
                                   (+ (pane-left pane) (f32 at))
                                   (+ (pane-last-x pane) (f32 (or gap (style :gap-x)))))
          (pane-cursor-y pane) (pane-last-y pane)
          (pane-line-height pane) (pane-last-height pane)))
  nil)

(defun spacing (&optional (height (style :gap-y)))
  "Leave HEIGHT empty."
  (place-item 0 height)
  nil)

(defun gap (width height)
  "Take room for a widget without drawing one."
  (place-item width height)
  nil)

(defun call-with-indent (function width)
  (let ((pane *pane*) (width (f32 width)))
    (incf (pane-left pane) width)
    (incf (pane-cursor-x pane) width)
    (unwind-protect (funcall function)
      (decf (pane-left pane) width)
      (setf (pane-cursor-x pane) (pane-left pane)))))

(defmacro indent ((&optional (width '(style :indent))) &body body)
  "Put the widgets in BODY farther to the right."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-indent #'body ,width)))

(defun call-with-group (function)
  (let* ((pane *pane*) (ui *ui*) (x (pane-cursor-x pane)) (y (pane-cursor-y pane))
         (line (pane-line-height pane)) (left (pane-left pane)) (text (pane-text-start pane))
         (max-x (pane-max-x pane)) (max-y (pane-max-y pane)))
    (setf (pane-left pane) x (pane-max-x pane) x (pane-max-y pane) y (pane-line-height pane) 0.0)
    (multiple-value-prog1 (funcall function)
      (let ((width (- (pane-max-x pane) x)) (height (- (pane-max-y pane) y)))
        (setf (pane-left pane) left (pane-cursor-x pane) x (pane-cursor-y pane) y
              (pane-line-height pane) line (pane-text-start pane) text
              (pane-max-x pane) max-x (pane-max-y pane) max-y)
        (when (pane-text-start pane) (setf (pane-text-start pane) nil))
        (place-item width height)
        (setf (ui-item-hovered ui) (mouse-over-p x y width height))))))

(defmacro group (() &body body)
  "Lay out the widgets in BODY as one, so that SAME-LINE puts something beside
all of them, and the ITEM- functions are about all of them."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-group #'body)))

(defun measured-p ()
  "True if the present pane takes its size from what is in it."
  (loop for pane = *pane* then (pane-parent pane)
        while pane
          thereis (or (pane-fits pane) (member (pane-kind pane) '(:popup :tooltip :bar)))
        while (eq (pane-kind pane) :child)))

(defun resolve-width (width &optional (label-room 0))
  "The width of a field: WIDTH, or if it is nil, what the pane says; :FILL is all
there is, and a negative number all but that much."
  (let* ((available (- (available-width) label-room))
         (width (or width (pane-item-width *pane*)
                    (if (measured-p)    ; a share of the width would chase itself
                        (* 15 (style :font-size))
                        (* 0.62 (- (pane-right *pane*) (pane-left *pane*)))))))
    (f32 (max 20 (fround (cond ((eq width :fill) available)
                                   ((minusp width) (+ available width))
                                   (t width)))))))

(defun resolve-height (height)
  "The height that HEIGHT, a number, :FILL or a negative number, stands for."
  (f32 (cond ((eq height :fill) (available-height))
                 ((minusp height) (max 1.0 (+ (available-height) height)))
                 (t height))))

(defmacro with-width ((width) &body body)
  "Make the fields in BODY that wide. WIDTH is a number; :FILL, all the room
there is; or a negative number, all but that much."
  (let ((pane (gensym)) (before (gensym)))
    `(let* ((,pane *pane*) (,before (pane-item-width ,pane)))
       (setf (pane-item-width ,pane) ,width)
       (unwind-protect (progn ,@body)
         (setf (pane-item-width ,pane) ,before)))))

(defmacro with-disabled ((&optional (when t)) &body body)
  "If WHEN is true, draw the widgets in BODY faint and let them do nothing."
  `(let ((*disabled* (or ,when *disabled*))) ,@body))

;;; The mouse and keyboard.

(defun mouse-over-p (x y width height)
  "True if the mouse is over the rectangle, in the present pane, and nothing is
in between."
  (let ((mx (rl:mouse-x)) (my (rl:mouse-y)) (clip (current-clip)))
    (and (eq (pane-root *pane*) (ui-hovered *ui*))
         (<= x mx) (< mx (+ x width)) (<= y my) (< my (+ y height))
         (or (null clip)
             (destructuring-bind (x0 y0 x1 y1) clip
               (and (<= x0 mx) (< mx x1) (<= y0 my) (< my y1)))))))

(defun activate (id)
  "Let the widget ID hold the mouse."
  (setf (ui-active *ui*) id (ui-active-seen *ui*) t
        (ui-grab-x *ui*) (rl:mouse-x) (ui-grab-y *ui*) (rl:mouse-y)
        (ui-grabbed *ui*) nil))

(defun activate-keyboard (id &key shown)
  "Give the keyboard to the widget ID, or to none."
  (setf (ui-keyboard *ui*) id (ui-keyboard-seen *ui*) t (ui-keyboard-shown *ui*) shown))

(defun keyboard-used-p ()
  "True if a widget has the keyboard and it came there by a key."
  (and (ui-keyboard *ui*) (ui-keyboard-shown *ui*) t))

(defun keyboard-on-p (id)
  "True if the widget ID has the keyboard and it came there by a key."
  (and (keyboard-used-p) (eql id (ui-keyboard *ui*))))

(defun key-clicked-p (id)
  "True if the widget ID is used with the keyboard as if it were clicked."
  (and (keyboard-on-p id)
       (or (rl:key-pressed-p :space) (rl:key-pressed-p :return) (rl:key-pressed-p :keypad-enter))))

(defvar *line* nil "The line of a DO-VISIBLE that widgets are in: (list . index).")

(defun note-stop (id x y width height &key keys kind)
  "Let the keyboard come to the widget ID in the rectangle."
  (when (eql id (ui-keyboard *ui*)) (setf (ui-keyboard-seen *ui*) t))
  (push (make-stop :id id :pane *pane* :x (f32 x) :y (f32 y) :width (f32 width) :height (f32 height) :keys keys :kind kind
                   :line *line*)
        (ui-stops *ui*)))

(defun interact (id x y width height &key (tab t) (button :left) keys kind pull)
  "Let the mouse and keyboard work on the widget ID in the rectangle. Returns
true, as values, if it was clicked, is under the mouse, and is held down. Unless
TAB is nil, the keyboard can come to it; KEYS and KIND are as in STOP. A finger that
moves scrolls the pane, and lets go of the widget, unless PULL says that the widget is
pulled that way: :X, or T for any, or :HELD for any after it has rested a moment."
  (let* ((ui *ui*) (clicked nil) (hovered nil))
    (when (eql id (ui-active ui))
      ;; A widget that is disabled while it is held lets go: it would not hear of the button being let go.
      (if *disabled*
          (setf (ui-active ui) nil)
          (setf (ui-active-seen ui) t (ui-active-pull ui) pull)))
    (when (eql id (ui-keyboard ui)) (setf (ui-keyboard-seen ui) t))
    (setf (ui-item-id ui) id
          (ui-item-hovered ui) (mouse-over-p x y width height))
    (when (and (ui-item-hovered ui) (eql id (ui-hot ui))) (incf (ui-hot-count ui)))
    (unless *disabled*
      (when tab (note-stop id x y width height :keys keys :kind kind))
      (setf hovered (and (ui-item-hovered ui)
                         (null (ui-moving ui))
                         (or (null (ui-active ui)) (eql id (ui-active ui)))
                         (or (null (ui-hot ui)) (eql id (ui-hot ui)))))
      (when hovered
        (unless (ui-hot ui) (setf (ui-hot ui) id (ui-hot-count ui) 1))
        (when (and (rl:mouse-pressed-p button) (null (ui-active ui)))
          (activate id)
          (setf (ui-active-pull ui) pull)
          (unless (eql id (ui-keyboard ui)) (activate-keyboard nil))))
      (when (and (eql id (ui-active ui)) (rl:mouse-released-p button))
        ;; To carry something from here and let it go is not a click.
        (setf clicked (and hovered (null (ui-cargo ui))) (ui-active ui) nil))
      (when (and tab (not (eq keys t)) (key-clicked-p id)) (setf clicked t))
      (setf (ui-item-clicked ui) clicked))
    (values clicked hovered (and (eql id (ui-active ui)) t))))

(defun changed ()
  "Note that the last widget changed its value, and return true."
  (setf (ui-item-changed *ui*) t))

(defun draw-keyboard-ring (id x y width height)
  "Show that the widget ID has the keyboard, if it came there by a key."
  (when (keyboard-on-p id)
    (rl:draw-rectangle (- x 2) (- y 2) (+ width 4) (+ height 4) (ink :accent)
                       :radius (+ 2 (style :radius)) :outline 1.5)))

(defun shortcut-p (shortcut)
  "True in the frame in which the keys of SHORTCUT are pressed, a string such as
\"Ctrl+S\", \"Ctrl+Shift+Z\" or \"F5\". On a Mac, Ctrl is the command key."
  (let* ((parts (loop with start = 0
                      for end = (position #\+ shortcut :start (min (1+ start) (length shortcut)))
                      collect (subseq shortcut start end)
                      while end do (setf start (1+ end))))
         (key (intern (string-upcase (car (last parts))) :keyword)) (modifiers (butlast parts)))
    (flet ((wanted (name) (and (member name modifiers :test #'string-equal) t)))
      (and (rl:key-pressed-p key)
           (eq (wanted "Ctrl") (command-key-p))
           (eq (wanted "Shift") (rl:key-down-p :shift))
           (eq (wanted "Alt") (rl:key-down-p :alt))))))

(defun command-key-p ()
  "True while the key that shortcuts begin with is held."
  #+darwin (rl:key-down-p :super) #-darwin (rl:key-down-p :ctrl))

;;; Asking about the last widget.

(defun linger-time (ui)
  "For how long the mouse has been over the last widget, which is not the hot one. It is the same widget as in
the frame before if it is in the same place."
  (let ((place (list (ui-item-x ui) (ui-item-y ui) (ui-item-width ui) (ui-item-height ui))))
    (unless (equal place (ui-linger ui)) (setf (ui-linger ui) place (ui-linger-time ui) 0.0))
    (setf (ui-linger-frame ui) (ui-frame ui))
    (ui-linger-time ui)))

(defun item-hovered-p (&key (after 0))
  "True if the mouse is over the last widget, and has been for AFTER seconds."
  (let ((ui *ui*))
    (and (ui-item-hovered ui)
         (or (not (plusp after))
             (>= (if (and (ui-item-id ui) (eql (ui-item-id ui) (ui-hot ui))) (ui-hover-time ui) (linger-time ui)) after)))))
(defconstant +long-press+ 0.5 "For how many seconds a finger rests before it is the right button.")

(defconstant +pick-up+ 0.25
  "For how many seconds a finger rests on something before it can be dragged: one that moves at once scrolls.")

(defun long-press-p ()
  "True in the frame in which a finger has rested so long that it is meant as the right button."
  (let ((held (finger-held)))
    (and held (rl:mouse-down-p) (not (nth-value 2 (finger-pan)))
         (<= +long-press+ held) (< (- held (rl:frame-time)) +long-press+))))

(defun item-clicked-p (&optional (button :left))
  "True in the frame in which BUTTON goes down over the last widget. A finger that rests
there for half a second is the right button."
  (and (ui-item-hovered *ui*)
       (or (rl:mouse-pressed-p button)
           (and (eq button :right) (long-press-p)
                ;; It is not to be a click as well when it is lifted.
                (progn (setf (ui-active *ui*) nil) t)))))
(defun item-active-p ()
  "True while the last widget is held by the mouse or has the keyboard."
  (let ((id (ui-item-id *ui*)))
    (and id (or (eql id (ui-active *ui*)) (eql id (ui-keyboard *ui*))) t)))
(defun item-entered-p ()
  "True in the frame in which Enter is pressed in the last widget, a field of text."
  (ui-item-entered *ui*))
(defun item-rectangle ()
  "Where the last widget is: x, y, width and height, as values."
  (values (ui-item-x *ui*) (ui-item-y *ui*) (ui-item-width *ui*) (ui-item-height *ui*)))

(defun set-item-rectangle (x y width height)
  "Say where the last widget is, when it is made of more than what last took room."
  (let ((ui *ui*))
    (setf (ui-item-x ui) x (ui-item-y ui) y (ui-item-width ui) width (ui-item-height ui) height)))

(defun call-keeping-item (function)
  "Call FUNCTION, which makes widgets, and let the last widget be the one it was before."
  (let ((ui *ui*))
    (multiple-value-bind (x y width height) (item-rectangle)
      (let ((id (ui-item-id ui)) (hovered (ui-item-hovered ui)) (clicked (ui-item-clicked ui))
            (changed (ui-item-changed ui)) (entered (ui-item-entered ui)))
        (multiple-value-prog1 (funcall function)
          (set-item-rectangle x y width height)
          (setf (ui-item-id ui) id (ui-item-hovered ui) hovered (ui-item-clicked ui) clicked
                (ui-item-changed ui) changed (ui-item-entered ui) entered))))))

(defun wants-mouse-p ()
  "True if the mouse is over the user interface or held by it, so that what is
drawn behind should leave it alone."
  (and (or (ui-hovered *ui*) (ui-active *ui*) (ui-moving *ui*)) t))
(defun wants-keyboard-p ()
  "True if a widget has the keyboard, so that the program should leave it alone."
  (and (ui-keyboard *ui*) t))
