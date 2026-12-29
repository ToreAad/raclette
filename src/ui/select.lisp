(in-package #:raclette.ui)

;;; Selecting many. The program keeps a list of what is selected, and all there
;;; is to select from; MULTI-SELECT changes the first by where the user clicks
;;; and with which keys. Each widget is told what it stands for by SELECT-ITEM,
;;; right after it, as with DRAG-SOURCE. Since the order is known from the
;;; program's own sequence, a range may go through lines that are not drawn.

(defstruct (marquee (:copier nil))
  "The box that is drawn with the mouse over what it selects. Its corner is kept
from where the widgets begin, so it stays on them when they scroll."
  (x 0.0 :type single-float) (y 0.0 :type single-float)
  (base '() :type list)                 ; what was selected before, and stays so
  (inside (make-hash-table) :type hash-table) ; for the index of each item that was drawn, whether it is in
  (changed t))

(defstruct (selecting (:copier nil))
  "The MULTI-SELECT that widgets are in, during a frame."
  (items nil) (test #'equal)
  (x 0.0 :type single-float) (y 0.0 :type single-float) ; where the widgets begin
  (marquee nil)
  (last 0 :type fixnum)                 ; the index found last, as the next is likely to be after it
  (clicked nil)                         ; the item that was clicked, in a list
  (held nil))                           ; the mouse holds one of the widgets

(defvar *selecting* nil)

(defun item-index (selecting item)
  "Where ITEM is among all the items, or nil."
  (let ((items (selecting-items selecting)) (test (selecting-test selecting)) (last (selecting-last selecting)))
    (if (integerp items)
        (and (integerp item) (< -1 item items) item)
        (let ((index (or (and (<= last (length items)) (position item items :test test :start last))
                         (position item items :test test))))
          (when index (setf (selecting-last selecting) index))))))

(defun items-between (selecting first last)
  "A list of the items from the index FIRST to LAST, both with them."
  (let ((items (selecting-items selecting)))
    (if (integerp items)
        (loop for i from first to last collect i)
        (coerce (subseq items first (1+ last)) 'list))))

(defun select-item (item)
  "Say that the last widget, a SELECTABLE or a clickable ROW, stands for ITEM of the
MULTI-SELECT it is in."
  (let* ((ui *ui*) (selecting (or *selecting* (error "SELECT-ITEM works only inside MULTI-SELECT.")))
         (marquee (selecting-marquee selecting)))
    (when (ui-item-clicked ui) (setf (selecting-clicked selecting) (list item)))
    (when (and (ui-item-id ui) (eql (ui-item-id ui) (ui-active ui))) (setf (selecting-held selecting) t))
    (when marquee
      (let ((index (item-index selecting item)))
        (when index
          (multiple-value-bind (x y width height) (marquee-rectangle selecting)
            (let ((in (multiple-value-call #'rl:rectangles-overlap-p x y width height (item-rectangle))))
              (multiple-value-bind (before known) (gethash index (marquee-inside marquee))
                (unless (and known (eq in before))
                  (setf (gethash index (marquee-inside marquee)) in
                        (marquee-changed marquee) t))))))))
    nil))

(defun marquee-rectangle (selecting)
  "Where the box is now: from where the mouse went down to where it is."
  (let* ((marquee (selecting-marquee selecting))
         (x (+ (selecting-x selecting) (marquee-x marquee))) (y (+ (selecting-y selecting) (marquee-y marquee))))
    (values (min x (rl:mouse-x)) (min y (rl:mouse-y)) (abs (- (rl:mouse-x) x)) (abs (- (rl:mouse-y) y)))))

(defun add-items (items list test)
  "LIST with those of ITEMS that it does not have yet at its end."
  (append list (if list (remove-if (lambda (item) (member item list :test test)) items) items)))

(defun marquee-items (selecting)
  "What is selected with the box as it is."
  (let* ((marquee (selecting-marquee selecting)) (first nil) (last nil)
         (items (selecting-items selecting)) (count (if (integerp items) items (length items))))
    (loop for index being the hash-keys of (marquee-inside marquee) using (hash-value in)
          ;; There may be fewer items now than when the box was begun.
          when (and in (< index count)) do (setf first (min index (or first index)) last (max index (or last index))))
    ;; What scrolled past too quickly to be drawn is in the box if it is between others that are.
    (add-items (when first
                 (loop for item in (items-between selecting first last) for index from first
                       when (multiple-value-bind (in known) (gethash index (marquee-inside marquee)) (or in (not known)))
                         collect item))
               (marquee-base marquee) (selecting-test selecting))))

(defun click-items (selecting value anchor-id)
  "What is selected after a click, where VALUE was. Shift takes all from the item
clicked before, which is remembered under ANCHOR-ID; Ctrl adds, or takes one out."
  (let* ((item (first (selecting-clicked selecting))) (test (selecting-test selecting)) (add (command-key-p))
         (anchor (remembered anchor-id)) (index (item-index selecting item))
         (from (and index anchor (rl:key-down-p :shift) (item-index selecting (first anchor)))))
    (unless from (setf (remembered anchor-id) (list item)))
    (cond (from (add-items (items-between selecting (min from index) (max from index)) (if add value '()) test))
          ((not add) (list item))
          ((member item value :test test) (remove item value :test test))
          (t (append value (list item))))))

(defun draw-marquee (selecting)
  (multiple-value-bind (x y width height) (marquee-rectangle selecting)
    (rl:draw-rectangle x y width height (rl:fade (ink :accent) 0.15))
    (rl:draw-rectangle x y width height (ink :accent) :outline 1)))

(defun scroll-with-marquee ()
  "Scroll the pane while the mouse holds the box beyond its edge."
  (let ((top (pane-inner-y *pane*)) (y (rl:mouse-y)))
    (cond ((< y top) (scroll-by *pane* -12.0))
          ((> y (+ top (pane-inner-height *pane*))) (scroll-by *pane* 12.0)))))

(defun move-marquee (selecting id)
  "Begin, go on with or end the box, whose id is ID. Returns true if it changed what
is selected, and then a list of that."
  (let* ((ui *ui*) (pane *pane*) (x (selecting-x selecting)) (y (selecting-y selecting))
         (width (max 0.0 (- (pane-right pane) x))) (height (max 0.0 (- (pane-cursor-y pane) y)))
         (marquee (selecting-marquee selecting)) (drawn (and marquee (eql id (ui-active ui)))))
    ;; Beside the widgets, the box can begin where there is nothing.
    (interact id x y width height :tab nil)
    (set-item-rectangle x y width height)
    (cond (drawn
           (draw-marquee selecting)
           (scroll-with-marquee)
           (unless (eql id (ui-active ui)) (setf (remembered id) nil))
           (when (shiftf (marquee-changed marquee) nil) (values t (marquee-items selecting))))
          (t
           (when marquee (setf (remembered id) nil))
           ;; It can begin on a widget too, unless that is a DRAG-SOURCE.
           (when (and (or (selecting-held selecting) (eql id (ui-active ui))) (null (ui-cargo ui)) (rl:mouse-down-p)
                      (> (+ (abs (- (rl:mouse-x) (ui-grab-x ui))) (abs (- (rl:mouse-y) (ui-grab-y ui)))) 4))
             (setf (remembered id) (make-marquee :x (- (ui-grab-x ui) x) :y (- (ui-grab-y ui) y)))
             (activate id)
             (rl:request-frame 2))
           nil))))

(defun call-with-multi-select (function name value items test)
  (let* ((id (make-id name)) (box-id (make-id :box id)) (before (remembered box-id))
         (selecting (make-selecting :items items :test test :marquee before
                                    :x (pane-cursor-x *pane*) :y (pane-cursor-y *pane*))))
    (let ((*selecting* selecting) (*id* id)) (funcall function))
    (multiple-value-bind (changed new) (move-marquee selecting box-id)
      (let ((begun (remembered box-id)))
        ;; With Ctrl or Shift, the box adds to what there is.
        (when (and begun (not (eq begun before)) (or (command-key-p) (rl:key-down-p :shift)))
          (setf (marquee-base begun) value)))
      (when (selecting-clicked selecting)
        (setf changed t new (click-items selecting value (make-id :anchor id))))
      (if (and changed (not (equal new value)))
          (progn (rl:request-frame 2) (values (changed) new))
          (values nil value)))))

(defmacro multi-select ((name place items &key (test '#'equal)) &body body &environment environment)
  "Let the user select many of ITEMS. PLACE holds a list of those that are
selected, in no particular order. BODY makes a SELECTABLE or a clickable ROW for
each item, lit up if it is in the list, and after it calls SELECT-ITEM. ITEMS is a
sequence in the order they are shown, or a number, for the numbers from 0 below it.

A click selects one, with Ctrl one more or one less, and with Shift all from the one
clicked before; Space does the same with the keyboard. Dragging the mouse draws a box
that selects what it touches. Returns true when PLACE changes."
  (multiple-value-bind (bindings get set) (place-parts place environment)
    (let ((changed (gensym "CHANGED")) (value (gensym "VALUE")))
      `(let* ,bindings
         (flet ((body () ,@body))
           (declare (dynamic-extent #'body))
           (multiple-value-bind (,changed ,value) (call-with-multi-select #'body ,name ,get ,items ,test)
             (when ,changed ,(funcall set value))
             ,changed))))))
