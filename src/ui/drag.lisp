(in-package #:raclette.ui)

;;; Drag and drop. What is carried is a Lisp object, any at all, and there is
;;; one at a time. The widget it came from notices that the mouse pulls at it;
;;; the one it is dropped on asks what it is.

(defstruct (cargo (:copier nil))
  (id 0 :type fixnum)                   ; the widget it comes from
  (object nil)
  (taken nil))                          ; it has been dropped on something

(defun forget-cargo ()
  "At the start of a frame, see if what was carried has been let go, or Escape pressed.
Returns true if Escape was."
  (let* ((ui *ui*) (cancelled (and (ui-cargo ui) (rl:key-pressed-p :escape))))
    (when (or cancelled (not (or (rl:mouse-down-p) (rl:mouse-released-p))))
      (setf (ui-cargo ui) nil))
    (when cancelled (setf (ui-active ui) nil))
    cancelled))

(defun call-with-drag-source (function object)
  (let* ((ui *ui*) (id (ui-item-id ui)))
    ;; Text and pictures have no id, since the mouse does nothing to them; this gives them one.
    (unless id
      (setf id (make-id (list :drag object)))
      (multiple-value-call #'interact id (item-rectangle) :tab nil))
    (when (eql id (ui-active ui)) (setf (ui-active-pull ui) :held))
    (when (and (eql id (ui-active ui)) (null (ui-cargo ui)) (rl:mouse-down-p) (>= (or (finger-held) 1) +pick-up+)
               (> (+ (abs (- (rl:mouse-x) (ui-grab-x ui))) (abs (- (rl:mouse-y) (ui-grab-y ui)))) 4))
      (setf (ui-cargo ui) (make-cargo :id id :object object)))
    (when (and (ui-cargo ui) (eql id (cargo-id (ui-cargo ui))))
      (rl:set-cursor :move)
      (call-keeping-item
       (lambda () (call-with-popup-pane function (make-id :cargo +first-id+) :tooltip #'put-beside-mouse)))
      t)))

(defmacro drag-source ((object) &body body)
  "Let the last widget be dragged, and OBJECT, which may be anything, with it. BODY
makes the widgets that follow the mouse meanwhile; without it they are OBJECT as
text. Returns true while it is dragged. Escape calls it off."
  (let ((value (gensym "OBJECT")))
    `(let ((,value ,object))
       (flet ((body () ,@(or body `((text "~A" ,value)))))
         (declare (dynamic-extent #'body))
         (call-with-drag-source #'body ,value)))))

(defun drop-side (beside)
  "Which half of the last widget the mouse is in, if BESIDE."
  (when beside (if (< (rl:mouse-y) (+ (ui-item-y *ui*) (/ (ui-item-height *ui*) 2))) :before :after)))

(defun find-drop (test beside)
  "Whether something is dropped on the last widget, what, and on which side of it, as
values. While it is only held there, show that it can be dropped."
  (let* ((ui *ui*) (cargo (ui-cargo ui)))
    (when (and cargo (not (cargo-taken cargo)) (not *disabled*) (ui-item-hovered ui)
               (funcall test (cargo-object cargo)))
      (let ((side (drop-side beside)))
        (cond ((rl:mouse-released-p)
               (setf (cargo-taken cargo) t)
               (rl:request-frame 2)
               (values t (cargo-object cargo) side))
              (t
               (multiple-value-bind (x y width height) (item-rectangle)
                 (if side
                     (rl:draw-rectangle x (- (if (eq side :before) y (+ y height)) 1) width 2 (ink :accent))
                     (rl:draw-rectangle x y width height (ink :accent) :radius (style :radius) :outline 2)))
               nil))))))

(defmacro drop-target ((object &key (test '(constantly t)) side) &body body)
  "Run BODY when something is dropped on the last widget, with the variable OBJECT
bound to what a DRAG-SOURCE gave. TEST is a function that says if an object can be
dropped here. SIDE is for lists whose order can be changed: a variable that is
:BEFORE or :AFTER, by which half of the widget it was dropped on. Returns true
when something is dropped."
  (let ((dropped (gensym "DROPPED")) (which (or side (gensym "SIDE"))))
    `(multiple-value-bind (,dropped ,object ,which) (find-drop ,test ,(and side t))
       (declare (ignorable ,object ,which))
       (when ,dropped ,@body t))))
