(in-package #:raclette.ui)

;;; Panes: windows, areas that scroll, popups and tooltips; and the frame that
;;; they are all in.

(defun get-pane (id &rest initial)
  "The pane ID, made from INITIAL if it is new, and whether it was there in the
last frame."
  (let ((pane (gethash id (ui-panes *ui*))))
    (if pane
        (values pane (>= (pane-frame pane) (1- (ui-frame *ui*))))
        (values (setf (gethash id (ui-panes *ui*)) (apply #'make-pane :id id initial)) nil))))

(defun written-p (name)
  "True if NAME can be written to a file and read back as a name that is EQUAL: a string, a number, a character,
a symbol that has a package, or a list of such."
  (typecase name
    ((or string number character) t)
    (symbol (and (symbol-package name) t))
    (cons (and (written-p (car name)) (written-p (cdr name))))))

(defun forget-panes (ui)
  "Forget what can be of the panes that have not been there for 600 frames. A window whose name can be written
may be asked for again by that name, as may an area in it, which is perhaps only behind a tab: where the user put
the one and how far the other has scrolled is kept, but not what was drawn. A popup begins anew each time, and a
pane named by an object would keep that object, which there may never be again, from the garbage."
  (let ((frame (ui-frame ui)) (panes (ui-panes ui)))
    (flet ((kept-p (pane)
             (and (member (pane-kind pane) '(:window :child)) (written-p (pane-name pane))
                  (let ((root (pane-root pane))) (or (null root) (eq root (gethash (pane-id root) panes)))))))
      (loop for pane being the hash-values of panes using (hash-key id)
            when (< (pane-frame pane) (- frame 600))
              do (if (kept-p pane) (setf (pane-draw-list pane) nil) (remhash id panes))))))

(defun raise (pane)
  "Put the outermost pane PANE in front of the others."
  (setf (ui-order *ui*) (append (remove pane (ui-order *ui*)) (list pane))))

(defun focus-window (name)
  "Put the window called NAME in front, or if it is docked, show its tab."
  (let ((pane (find-window-pane name)))
    (when pane
      (raise pane)
      (setf (ui-focused *ui*) pane)
      (show-tab pane))
    nil))

(defun part-id (part pane)
  "The id of PART of PANE itself, a keyword such as :TITLE or :LEFT. It is not the id of a widget
in the pane that is called the same."
  (mix-id (make-id part (pane-id pane)) 6))

(defun window-id (name)
  "The id of the window called NAME, which is the same wherever in the program it is."
  (make-id name (make-id :window +first-id+)))

(defun find-window-pane (name)
  (gethash (window-id name) (ui-panes *ui*)))

;;; Filling a pane.

(defun scroll-limit (pane)
  "How far PANE can scroll down."
  (if (eq (pane-kind pane) :bar)
      0.0
      (max 0.0 (- (pane-content-height pane) (pane-inner-height pane)))))

(defun start-content (pane)
  "Get PANE ready for its first widget."
  (let* ((padding (style-padding pane)) (x (fround (- (+ (pane-inner-x pane) padding) (pane-scroll-x pane))))
         (y (fround (- (+ (pane-inner-y pane) (if (eq (pane-kind pane) :bar) 0.0 padding)) (pane-scroll-y pane)))))
    (setf (pane-left pane) x (pane-top pane) y
          (pane-cursor-x pane) x (pane-cursor-y pane) y
          (pane-line-height pane) 0.0 (pane-last-height pane) 0.0 (pane-last-x pane) x (pane-last-y pane) y
          (pane-text-start pane) nil
          (pane-max-x pane) x (pane-max-y pane) y
          (pane-item-width pane) nil)))

(defun finish-content (pane)
  "Note how large what was put in PANE is."
  (let ((padding (style-padding pane)))
    (setf (pane-content-width pane) (+ (- (pane-max-x pane) (pane-left pane)) (* 2 padding))
          (pane-content-height pane) (+ (- (pane-max-y pane) (pane-top pane)) (* 2 padding)))))

(defun animate-scroll (pane)
  "Move PANE towards where it is scrolling to."
  (let ((goal (pane-scroll-goal pane)) (limit (scroll-limit pane)))
    (when (and (pane-stick pane) (null goal)) (setf (pane-scroll-y pane) limit))
    (when goal
      (let ((goal (rl:clamp goal 0.0 limit)))
        (setf (pane-scroll-y pane) (glide (pane-scroll-y pane) goal))
        (when (= (pane-scroll-y pane) goal) (setf (pane-scroll-goal pane) nil))))
    (setf (pane-scroll-y pane) (rl:clamp (pane-scroll-y pane) 0.0 limit)
          (pane-scroll-x pane) (rl:clamp (pane-scroll-x pane) 0.0
                                         (max 0.0 (- (pane-content-width pane) (pane-inner-width pane)))))))

(defun scroll-to-here (&key (at 0.5))
  "Scroll the pane so that the last widget is seen; AT is where: 0 at the top, 1
at the bottom."
  (let* ((pane *pane*) (room (- (pane-inner-height pane) (ui-item-height *ui*))))
    (setf (pane-scroll-goal pane)
          (f32 (max 0.0 (- (+ (ui-item-y *ui*) (pane-scroll-y pane)) (pane-inner-y pane) (* at room))))
          (pane-stick pane) nil)
    nil))

(defun scroll-to (y)
  "Scroll the pane down to Y from the top of what is in it."
  (setf (pane-scroll-goal *pane*) (f32 (max 0 y)) (pane-stick *pane*) nil)
  nil)

(defun draw-scrollbar (pane)
  "The bar at the right of PANE, which can be dragged. Returns its width."
  (let ((limit (scroll-limit pane)))
    (when (plusp limit)
      (let* ((id (part-id :scrollbar pane)) (size (f32 (style :scrollbar-size)))
             (x (+ (pane-inner-x pane) (pane-inner-width pane))) (y (pane-inner-y pane)) (height (pane-inner-height pane))
             (thumb (max 24.0 (* height (/ height (pane-content-height pane))))) (track (- height thumb))
             (thumb-y (+ y (* track (/ (pane-scroll-y pane) limit)))))
        (multiple-value-bind (clicked hovered held) (interact id x y size height :tab nil :pull t)
          (declare (ignore clicked))
          (when held
            (unless (ui-grabbed *ui*)
              ;; A press beside the thumb brings its middle there.
              (setf (ui-grabbed *ui*)
                    (list (if (<= thumb-y (rl:mouse-y) (+ thumb-y thumb)) (- (rl:mouse-y) thumb-y) (/ thumb 2)))))
            (when (plusp track)
              (setf (pane-scroll-y pane)
                    (f32 (rl:clamp (* limit (/ (- (rl:mouse-y) (first (ui-grabbed *ui*)) y) track)) 0.0 limit))
                    (pane-scroll-goal pane) nil
                    (pane-stick pane) (and (pane-stick pane) (>= (pane-scroll-y pane) (- limit 1.0))))
              (setf thumb-y (+ y (* track (/ (pane-scroll-y pane) limit))))))
          (let ((wide (or hovered held)))
            (rl:draw-rectangle (+ x (if wide 2 4)) (+ thumb-y 2) (- size (if wide 4 6)) (- thumb 4)
                               (ink (if wide :scrollbar-hot :scrollbar)) :radius 4)))))))

(defun fill-pane (pane function)
  "Call FUNCTION to put widgets in PANE, whose place is known, and scroll them."
  (setf (pane-frame pane) (ui-frame *ui*))
  (let ((*pane* pane) (*id* (pane-id pane)) (shown-bar (plusp (scroll-limit pane))))
    (when shown-bar
      (decf (pane-inner-width pane) (style :scrollbar-size)))
    (animate-scroll pane)
    (start-content pane)
    (multiple-value-prog1
        (rl:with-clip ((pane-inner-x pane) (pane-inner-y pane) (pane-inner-width pane) (pane-inner-height pane))
          (funcall function))
      (finish-content pane)
      (when shown-bar (draw-scrollbar pane)))))

;;; Areas inside a pane.

(defun call-with-child (function name &key width height (border t) fit stick (background :child))
  (let* ((id (make-id name)) (parent *pane*) (width (resolve-width (or width :fill)))
         (pane (get-pane id :name name :kind :child))
         (height (cond (fit (let ((content (max 1.0 (pane-content-height pane))))
                              (if height (min content (resolve-height height)) content)))
                       (t (resolve-height (or height :fill)))))
         (radius (style :radius)))
    (multiple-value-bind (x y) (place-item width height)
      (let ((edge (if border 1.0 0.0)))
        (setf (pane-parent pane) parent (pane-root pane) (pane-root parent) (pane-depth pane) (pane-depth parent)
              (pane-x pane) x (pane-y pane) y (pane-width pane) width (pane-height pane) (f32 height)
              (pane-inner-x pane) (+ x edge) (pane-inner-y pane) (+ y edge)
              (pane-inner-width pane) (- width (* 2 edge)) (pane-inner-height pane) (max 0.0 (- (f32 height) (* 2 edge)))))
      (when background
        (rl:draw-rectangle x y width height (ink background) :radius radius))
      (setf (pane-stick pane)
            (and stick (or (< (pane-frame pane) 0) (pane-stick pane)
                           (and (null (pane-scroll-goal pane)) (>= (pane-scroll-y pane) (- (scroll-limit pane) 1.0))))))
      (multiple-value-prog1 (fill-child pane function)
        (when border
          (rl:draw-rectangle x y width height (ink :border) :radius radius :outline (style :border-size)))
        (draw-keyboard-ring id x y width height)
        (set-item-rectangle x y width (f32 height))
        (setf (ui-item-hovered *ui*) (mouse-over-p x y width height))))))

(defun fill-child (pane function)
  "Fill PANE. If it scrolls but has nothing in it that the keyboard can go to, let
it go to PANE itself, to scroll it."
  (let ((stops (ui-stops *ui*)))
    (multiple-value-prog1 (fill-pane pane function)
      (when (and (plusp (scroll-limit pane)) (eq stops (ui-stops *ui*)) (not *disabled*))
        (let ((*pane* pane))
          (note-stop (pane-id pane) (pane-inner-x pane) (pane-inner-y pane) (pane-inner-width pane) (pane-inner-height pane)))))))

(defmacro child ((name &rest options &key width height border fit stick background) &body body)
  "Put the widgets in BODY in an area of its own, which scrolls if they need more
room. WIDTH and HEIGHT are numbers, negative to leave that much free, or :FILL,
as without them, for all there is. FIT makes it as high as its content, up to HEIGHT.
STICK keeps it at its end while things are added there, as for a log. BORDER,
true if not given, and BACKGROUND, a colour of the style or nil, are its looks."
  (declare (ignore width height border fit stick background))
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-child #'body ,name ,@options)))

(defmacro do-visible ((index count &key height) &body body)
  "Run BODY with INDEX from 0 below COUNT, but only for the lines that are seen.
Every line must be of the same HEIGHT, which is that of a line of text if not
given. A list of a million lines is as quick as a list of ten."
  `(flet ((body (,index) ,@body))
     (declare (dynamic-extent #'body))
     (call-with-visible #'body ,count ,height)))

(defun call-with-visible (function count height)
  ;; Lines are a pixel apart or more. Their places are worked out in double floats: a single one cannot tell
  ;; the millionth line from the one after it.
  (let* ((pane *pane*) (pitch (max 1d0 (float (+ (or height (text-height)) (style :gap-y)) 1d0)))
         (start (float (pane-cursor-y pane) 1d0)))
    (destructuring-bind (x0 y0 x1 y1) (current-clip)
      (declare (ignore x0 x1))
      ;; One line more at each end is there for the arrow keys to go to.
      (let ((first (rl:clamp (1- (floor (- y0 start) pitch)) 0 count))
            (end (rl:clamp (1+ (ceiling (- y1 start) pitch)) 0 count)))
        (loop with *line* = (list (list count)) ; a new list, to tell this one from others
              for i from first below end
              do (setf (pane-cursor-y pane) (f32 (+ start (* pitch i)))
                       *line* (cons (car *line*) i))
                 (funcall function i))
        (when (plusp count)
          (setf (pane-cursor-y pane) (f32 (+ start (* pitch count)))
                (pane-cursor-x pane) (pane-left pane)
                (pane-max-y pane) (max (pane-max-y pane) (- (pane-cursor-y pane) (style :gap-y)))))
        nil))))

;;; Outermost panes.

(defun call-with-root (function pane)
  "Draw PANE, which is not inside another, with a draw list of its own."
  (unless (pane-draw-list pane) (setf (pane-draw-list pane) (make-draw-list)))
  (setf (pane-root pane) pane)
  (unless (member pane (ui-order *ui*)) (raise pane))
  (let ((*draw-list* (pane-draw-list pane)))
    (reset-draw-list *draw-list* (rl:window-density))
    (funcall function)))

(defun keep-on-screen (pane)
  "Move PANE, a popup or tooltip, so that all of it is seen."
  (setf (pane-x pane) (fround (max 4.0 (min (pane-x pane) (- (f32 (rl:window-width)) (pane-width pane) 4.0))))
        (pane-y pane) (fround (max 4.0 (min (pane-y pane) (- (f32 (rl:window-height)) (pane-height pane) 4.0))))))

(defun fit-pane (pane)
  "Give PANE the size of what was in it the last time. The first time that is not
known, and it is laid out without being shown."
  (let ((new (or (< (pane-frame pane) (1- (ui-frame *ui*))) (zerop (pane-content-width pane)))))
    (setf (pane-hidden pane) new)
    (when new
      (rl:request-frame 2)
      (setf (pane-content-width pane) 0.0 (pane-content-height pane) 0.0))
    (setf (pane-width pane) (max 24.0 (pane-content-width pane))
          (pane-height pane) (min (max 16.0 (pane-content-height pane)) (- (f32 (rl:window-height)) 8.0)))))

(defun draw-backdrop (pane radius color)
  "The shadow, ground and edge of PANE."
  (let ((x (pane-x pane)) (y (pane-y pane)) (width (pane-width pane)) (height (pane-height pane)))
    (loop for (spread . amount) in '((8 . 0.16) (5 . 0.25) (2 . 0.4))
          do (rl:draw-rectangle (- x spread) (- y spread -3) (+ width (* 2 spread)) (+ height (* 2 spread))
                                (rl:fade (style :shadow) amount) :radius (+ radius spread)))
    (rl:draw-rectangle x y width height (ink color) :radius radius)))

(defun draw-edge (pane radius)
  (rl:draw-rectangle (pane-x pane) (pane-y pane) (pane-width pane) (pane-height pane)
                     (ink :border) :radius radius :outline (style :border-size)))

(defun use-whole-pane (pane)
  (setf (pane-inner-x pane) (pane-x pane) (pane-inner-y pane) (pane-y pane)
        (pane-inner-width pane) (pane-width pane) (pane-inner-height pane) (pane-height pane)))

;;; Windows.

(defun draw-close-button (id x y size)
  "A cross that returns true when it is clicked."
  (multiple-value-bind (clicked hovered held) (interact id x y size size :tab nil)
    (when (or hovered held)
      (rl:draw-rectangle x y size size (ink (if held :button-active :button-hot)) :radius 4))
    (let ((a (* size 0.32)) (color (ink (if hovered :text :text-dim))))
      (rl:draw-line (+ x a) (+ y a) (- (+ x size) a) (- (+ y size) a) color :thickness 1.4)
      (rl:draw-line (- (+ x size) a) (+ y a) (+ x a) (- (+ y size) a) color :thickness 1.4))
    clicked))

(defun draw-arrow (x y size direction color)
  "A small arrowhead in the square at X, Y that points :RIGHT, :DOWN, :LEFT or :UP."
  (let* ((c (/ size 2)) (r (* size 0.2)) (cx (+ x c)) (cy (+ y c)))
    (flet ((arrow (&rest points)
             (rl:draw-lines (loop for (dx dy) on points by #'cddr append (list (+ cx (* r dx)) (+ cy (* r dy))))
                            color :thickness 1.6)))
      (ecase direction
        (:right (arrow -0.5 -1 0.5 0 -0.5 1))
        (:left (arrow 0.5 -1 -0.5 0 0.5 1))
        (:down (arrow -1 -0.5 0 0.5 1 -0.5))
        (:up (arrow -1 0.5 0 -0.5 1 0.5))))))

(defun resize-pane (pane min-width min-height)
  "Let the mouse drag the right and bottom edges and the lower corners of PANE."
  (let ((x (pane-x pane)) (y (pane-y pane)) (width (pane-width pane)) (height (pane-height pane)) (reach 5.0))
    (loop for (edge ex ey ew eh cursor)
            in `((:corner ,(- (+ x width) 12) ,(- (+ y height) 12) 16 16 :resize-nwse)
                 (:left-corner ,(- x 4) ,(- (+ y height) 12) 16 16 :resize-nesw)
                 (:right ,(- (+ x width) reach) ,y ,(* 2 reach) ,height :resize-x)
                 (:left ,(- x reach) ,y ,(* 2 reach) ,height :resize-x)
                 (:bottom ,x ,(- (+ y height) reach) ,width ,(* 2 reach) :resize-y))
          do (let ((id (part-id edge pane)))
               (multiple-value-bind (clicked hovered held) (interact id ex ey ew eh :tab nil :pull t)
                 (declare (ignore clicked))
                 (when (or hovered held) (rl:set-cursor cursor))
                 (when held
                   (unless (ui-grabbed *ui*)
                     (setf (ui-grabbed *ui*) (list x width height)))
                   (destructuring-bind (x0 width0 height0) (ui-grabbed *ui*)
                     (let ((dx (- (rl:mouse-x) (ui-grab-x *ui*))) (dy (- (rl:mouse-y) (ui-grab-y *ui*))))
                       (setf (pane-fits pane) nil)
                       (when (member edge '(:corner :right))
                         (setf (pane-width pane) (max min-width (+ width0 dx))))
                       (when (member edge '(:left :left-corner))
                         (setf (pane-width pane) (max min-width (- width0 dx))
                               (pane-x pane) (- (+ x0 width0) (pane-width pane))))
                       (when (member edge '(:corner :left-corner :bottom))
                         (setf (pane-height pane) (max min-height (+ height0 dy))))))))))))

(defun title-height () (+ (field-height) 4.0))

(defun draw-title-bar (pane fixed)
  "The title of the floating window PANE, by which it is moved."
  (let* ((x (pane-x pane)) (y (pane-y pane)) (width (pane-width pane)) (height (title-height))
         (radius (style :window-radius)) (focused (eq pane (ui-focused *ui*))) (button (- height 10)))
    (rl:draw-rectangle x y width height (ink (if focused :title-focused :title))
                       :radius (if (pane-collapsed pane) radius (list radius radius 0 0)))
    (multiple-value-bind (clicked) (interact (part-id :collapse pane) (+ x 5) (+ y 5) button button :tab nil)
      (when clicked (collapse-pane pane)))
    (draw-arrow (+ x 5) (+ y 5) button (if (pane-collapsed pane) :right :down) (ink :text-dim))
    (when (and (pane-close pane) (draw-close-button (part-id :close pane) (- (+ x width) button 5) (+ y 5) button))
      (funcall (pane-close pane)))
    (put-text (fit-text (pane-title pane) (- width (* 2 button) 20)) (+ x button 10) (+ y (/ (- height (text-height)) 2))
              (ink (if focused :text :text-dim)))
    (let ((id (part-id :title pane)))
      (multiple-value-bind (clicked hovered held) (interact id x y width height :tab nil :pull t)
        (declare (ignore clicked))
        (when (and hovered (rl:double-clicked-p)) (collapse-pane pane))
        (when (and held (not fixed)
                   (> (+ (abs (- (rl:mouse-x) (ui-grab-x *ui*))) (abs (- (rl:mouse-y) (ui-grab-y *ui*)))) 3))
          (start-moving pane (- (ui-grab-x *ui*) x) (- (ui-grab-y *ui*) y)))))))

(defun start-moving (pane dx dy)
  "Let the mouse carry PANE by the point DX, DY in it, until the button is let go."
  (setf (ui-moving *ui*) pane (ui-grabbed *ui*) (list dx dy) (ui-active *ui*) nil))

(defun call-with-window (function title &key id x y (width nil) (height nil) close (title-bar t) fit fixed
                                          padding (background :window))
  (let ((ui *ui*) (name (or id title)))
    (multiple-value-bind (pane was-there) (get-pane (window-id name) :name name :kind :window)
      (when (= (pane-frame pane) (ui-frame ui))
        (error "The window ~S is there twice in one frame. Give one of them another :ID." name))
      (push pane (ui-windows ui))
      ;; The first time, it goes where the program says; from then on the user decides.
      (when (or fixed (< (pane-frame pane) 0))
        ;; A place that is not given is found once, a little from that of the window before, and kept.
        (let ((n (mod (hash-table-count (ui-panes ui)) 8))
              (placed (or (>= (pane-frame pane) 0) (plusp (pane-width pane))))) ; in a frame, or from a file
          (unless (and (not fixed) (plusp (pane-width pane)))
            (setf (pane-x pane) (f32 (cond (x) (placed (pane-x pane)) (t (+ (ui-work-x ui) 40 (* 28 n)))))
                  (pane-y pane) (f32 (cond (y) (placed (pane-y pane)) (t (+ (ui-work-y ui) 40 (* 28 n)))))
                  (pane-width pane) (f32 (or width 0)) (pane-height pane) (f32 (or height 0))
                  (pane-fits pane) (or (null width) (null height))))))
      (setf (pane-title pane) title (pane-close pane) close (pane-padding pane) padding)
      (when fit (setf (pane-fits pane) t))
      (let ((leaf (find-leaf name)))
        (setf (pane-dock pane) leaf)
        (when leaf (setf (pane-fits pane) nil))
        (if leaf
            (call-with-docked-window function pane leaf was-there background)
            (call-with-floating-window function pane was-there title-bar fixed background width height))))))

(defun collapse-pane (pane)
  "Collapse the window PANE to its title, or bring it back."
  (cond ((pane-collapsed pane) (setf (pane-collapsed pane) nil (pane-height pane) (pane-full-height pane)))
        (t (setf (pane-collapsed pane) t (pane-full-height pane) (pane-height pane)))))

(defun call-with-floating-window (function pane was-there title-bar fixed background width height)
  (let* ((ui *ui*) (bar (if title-bar (title-height) 0.0)) (radius (style :window-radius))
         (collapsed (and title-bar (pane-collapsed pane))))
    (unless was-there
      (raise pane)
      (setf (ui-focused ui) pane))
    (cond (collapsed (setf (pane-height pane) bar))
          ((pane-fits pane)
           (fit-pane pane)
           (setf (pane-width pane) (if width
                                       (f32 width)
                                       (max (pane-width pane) (if title-bar (+ 80.0 (width-of (pane-title pane))) 0.0)))
                 (pane-height pane) (if height (f32 height) (+ bar (pane-height pane)))))
          (t (setf (pane-hidden pane) nil)))
    (when (eq pane (ui-moving ui)) (move-with-mouse pane))
    ;; Some of the title stays where the mouse can reach it, or on a small screen, all of the window.
    (cond
      (fixed)
      ((style :keep-inside)
       (let ((left (f32 (ui-work-x ui))) (top (f32 (ui-work-y ui))) (room-x (f32 (ui-work-width ui))) (room-y (f32 (ui-work-height ui))))
         (setf (pane-width pane) (min (pane-width pane) room-x)
               (pane-height pane) (min (pane-height pane) room-y)
               (pane-x pane) (rl:clamp (pane-x pane) left (- (+ left room-x) (pane-width pane)))
               (pane-y pane) (rl:clamp (pane-y pane) top (- (+ top room-y) (pane-height pane))))))
      (t (setf (pane-x pane) (rl:clamp (pane-x pane) (- 60.0 (pane-width pane)) (- (f32 (rl:window-width)) 40.0))
            (pane-y pane) (max (f32 (ui-work-y ui)) (min (pane-y pane) (- (f32 (rl:window-height)) 24.0))))))
    (setf (pane-x pane) (fround (pane-x pane)) (pane-y pane) (fround (pane-y pane)))
    (call-with-root
     (lambda ()
       (let ((*pane* pane))
         (setf (pane-frame pane) (ui-frame ui))
         (when background (draw-backdrop pane radius background))
         (unless (or fixed collapsed) (resize-pane pane 80.0 (+ bar 24.0)))
         (use-whole-pane pane)
         (incf (pane-inner-y pane) bar)
         (decf (pane-inner-height pane) bar)
         (when title-bar (draw-title-bar pane fixed))
         (multiple-value-prog1 (unless collapsed (fill-pane pane function))
           (when background (draw-edge pane radius)))))
     pane)))

(defun move-with-mouse (pane)
  (destructuring-bind (dx dy) (ui-grabbed *ui*)
    (setf (pane-x pane) (f32 (- (rl:mouse-x) dx)) (pane-y pane) (f32 (- (rl:mouse-y) dy)))))

(defmacro window ((title &rest options &key id open x y width height title-bar fit fixed padding background)
                  &body body &environment environment)
  "Put the widgets in BODY in a window called TITLE, and return what BODY does.
OPEN is a place: the window is there while it is true, and gets a button that
makes it false. X, Y, WIDTH and HEIGHT are where it is at first; the user moves
and resizes it from there, unless FIXED is true. Without a size, or with FIT, it
is as large as what is in it. ID tells windows with the same title apart, and
lets the title change. TITLE-BAR nil leaves the title out, PADDING is the room
around the widgets, and BACKGROUND a colour of the style, or nil for none.
BODY is not run while the window is collapsed or behind another tab."
  (declare (ignore id x y width height title-bar fit fixed padding background))
  (let ((options (loop for (name value) on options by #'cddr unless (eq name :open) append (list name value))))
    (if open
        (multiple-value-bind (bindings get set) (place-parts open environment)
          `(let* ,bindings
             (when ,get
               (flet ((body () ,@body))
                 (declare (dynamic-extent #'body))
                 (call-with-window #'body ,title :close (lambda () ,(funcall set nil)) ,@options)))))
        `(flet ((body () ,@body))
           (declare (dynamic-extent #'body))
           (call-with-window #'body ,title ,@options)))))

;;; Popups: what is open is a list, each opened from the one before it.

(defun current-depth () (if *pane* (pane-depth *pane*) 0))

(defun open-popup (name &key x y modal)
  "Open the popup NAME, which a POPUP or MODAL in the same place draws. It is put
at X, Y, or at the mouse, or under the last widget if that was used with the keyboard."
  (let* ((ui *ui*) (by-key (and (ui-item-id ui) (keyboard-on-p (ui-item-id ui)))))
    (open-popup-id (make-id name)
                   (or x (if by-key (ui-item-x ui) (rl:mouse-x)))
                   (or y (+ 2 (if by-key (+ (ui-item-y ui) (ui-item-height ui)) (rl:mouse-y))))
                   :modal modal)))

(defun open-popup-id (id x y &key modal menu flip (owner (and (keyboard-used-p) (ui-keyboard *ui*))))
  (setf (ui-popups *ui*)
        (append (subseq (ui-popups *ui*) 0 (min (current-depth) (length (ui-popups *ui*))))
                (list (make-popup :id id :x (f32 x) :y (f32 y) :modal modal :menu menu :owner owner :flip flip
                                  :frame (ui-frame *ui*)))))
  (rl:request-frame 2)
  nil)

(defun toggle-popup (id x y &rest options)
  "Open the popup ID at X, Y, unless it was open when the mouse went down, which
closed it: then that was the point of the click."
  (if (and (member id (ui-closed *ui*)) (rl:mouse-released-p))
      (setf (ui-closed *ui*) '())
      (apply #'open-popup-id id x y options)))

(defun find-popup (id) (find id (ui-popups *ui*) :key #'popup-id))
(defun popup-open-p (name) "True while the popup NAME is open." (and (find-popup (make-id name)) t))

(defun close-popup ()
  "Close the popup this is called in, and all menus around it."
  (let* ((popups (ui-popups *ui*)) (modal (position-if #'popup-modal popups :from-end t))
         (depth (1- (current-depth))))
    ;; A choice in a menu closes the whole menu, but not the dialog under it.
    (setf (ui-popups *ui*) (subseq popups 0 (max 0 (if (and modal (< modal depth)) (1+ modal) (if (eql modal depth) depth 0))))))
  nil)

(defun call-with-popup-pane (function id kind place &key (color :popup) (radius (style :radius)) min-width title)
  "Draw the pane ID, a popup or a tooltip, as large as its content. PLACE is
called with it once its size is known, to put it somewhere."
  (let ((pane (get-pane id :kind kind)) (parent-depth (current-depth)))
    (setf (pane-parent pane) *pane*
          (pane-depth pane) (if (eq kind :popup) (1+ parent-depth) parent-depth))
    (fit-pane pane)
    (when min-width (setf (pane-width pane) (max (pane-width pane) (f32 min-width))))
    (when title (incf (pane-height pane) (title-height))
      (setf (pane-width pane) (max (pane-width pane) (+ 40.0 (width-of title)))))
    (funcall place pane)
    (keep-on-screen pane)
    (call-with-root
     (lambda ()
       (let ((*pane* pane) (*disabled* nil))
         (draw-backdrop pane radius color)
         (use-whole-pane pane)
         (when title
           (rl:draw-rectangle (pane-x pane) (pane-y pane) (pane-width pane) (title-height) (ink :title-focused)
                              :radius (list radius radius 0 0))
           (put-text title (+ (pane-x pane) (style :padding)) (+ (pane-y pane) (/ (- (title-height) (text-height)) 2)) (ink :text))
           (incf (pane-inner-y pane) (title-height))
           (decf (pane-inner-height pane) (title-height)))
         (multiple-value-prog1 (fill-pane pane function)
           (draw-edge pane radius))))
     pane)))

(defun call-with-popup (function id &key place min-width)
  (let ((popup (find-popup id)))
    (when popup
      (setf (popup-frame popup) (ui-frame *ui*))
      (call-with-popup-pane function id :popup
                            (or place
                                (lambda (pane)
                                  ;; A menu in a menu that has no room at the right opens at the left, and
                                  ;; not on top of the one it is in.
                                  (let* ((room (- (f32 (rl:window-width)) 4.0 (pane-width pane))) (flip (popup-flip popup))
                                         (x (if (and flip (> (popup-x popup) room) (>= (- flip (pane-width pane)) 4.0))
                                                (- flip (pane-width pane))
                                                (popup-x popup))))
                                    (setf (popup-pane popup) pane (pane-x pane) x (pane-y pane) (popup-y popup)))))
                            :min-width min-width))))

(defmacro popup ((name) &body body)
  "While the popup NAME is open (see OPEN-POPUP), draw the widgets in BODY in it.
A click outside it, or Escape, closes it."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-popup #'body (make-id ,name))))

(defmacro context-menu ((&optional (name "context menu")) &body body)
  "A popup that opens when the last widget is clicked with the right button, or has
the keyboard when the menu key or Shift+F10 is pressed."
  `(progn
     (when (or (item-clicked-p :right) (menu-key-pressed-p)) (open-popup ,name))
     (popup (,name) ,@body)))

(defun menu-key-pressed-p ()
  "True when a key asks for the menu of the last widget."
  (and (ui-item-id *ui*) (keyboard-on-p (ui-item-id *ui*))
       (or (rl:key-pressed-p :menu) (and (rl:key-down-p :shift) (rl:key-pressed-p :f10)))))

(defun call-with-modal (function title)
  (let* ((id (make-id title)) (popup (find-popup id)))
    (when popup
      (setf (popup-frame popup) (ui-frame *ui*) (popup-modal popup) t)
      (call-with-popup-pane function id :popup
                            (lambda (pane)
                              (setf (popup-pane popup) pane
                                    (pane-x pane) (/ (- (f32 (rl:window-width)) (pane-width pane)) 2)
                                    (pane-y pane) (/ (- (f32 (rl:window-height)) (pane-height pane)) 2.5)))
                            :color :window :radius (style :window-radius) :title title))))

(defmacro modal ((title) &body body)
  "A dialog in the middle of the window, open after (open-popup TITLE) in the same
place. Nothing else can be used until CLOSE-POPUP is called in BODY."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-modal #'body ,title)))

(defun put-beside-mouse (pane)
  (setf (pane-x pane) (+ (rl:mouse-x) 14.0) (pane-y pane) (+ (rl:mouse-y) 18.0)))

(defun call-with-tooltip (function)
  (call-with-popup-pane function (make-id :tooltip +first-id+) :tooltip #'put-beside-mouse))

(defmacro tooltip (() &body body)
  "Draw the widgets in BODY beside the mouse. Call it when something is hovered,
as in (when (item-hovered-p) (tooltip () ...))."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-tooltip #'body)))

;;; The frame.

(defun find-hovered-pane ()
  "The outermost pane under the mouse that may be used."
  (let* ((ui *ui*) (x (rl:mouse-x)) (y (rl:mouse-y)) (modal (find-if #'popup-modal (ui-popups ui) :from-end t))
         (least (if modal (1+ (position modal (ui-popups ui))) 0)))
    (find-if (lambda (pane)
               (let ((reach (if (and (eq (pane-kind pane) :window) (null (pane-dock pane))) 4.0 0.0)))
                 (and (= (pane-frame pane) (1- (ui-frame ui)))
                      (not (pane-hidden pane)) (not (eq (pane-kind pane) :tooltip))
                      (not (eq pane (ui-moving ui)))
                      (<= (- (pane-x pane) reach) x) (< x (+ (pane-x pane) (pane-width pane) reach))
                      (<= (- (pane-y pane) reach) y) (< y (+ (pane-y pane) (pane-height pane) reach))
                      (or (not (eq (pane-kind pane) :dock)) (over-dock-p))
                      (>= (pane-depth pane) least))))
             (sorted-panes ui) :from-end t)))

(defun sorted-panes (ui)
  "The outermost panes from back to front: docked ones, floating ones, popups,
and tooltips."
  (flet ((layer (pane)
           (ecase (pane-kind pane)
             (:dock 0)
             (:window (if (pane-dock pane) 1 2))
             (:bar 3)
             (:popup (+ 4 (pane-depth pane)))
             (:tooltip 1000))))
    (stable-sort (copy-list (ui-order ui)) #'< :key #'layer)))

(defun begin-ui ()
  (let ((ui *ui*))
    (incf (ui-frame ui))
    (setf (ui-hot-before ui) (ui-hot ui) (ui-hot ui) nil (ui-hot-count ui) 0
          (ui-active-seen ui) nil (ui-keyboard-seen ui) nil (ui-stops ui) '() (ui-windows ui) '()
          (ui-wheel-taken ui) nil
          (ui-work-x ui) 0.0 (ui-work-y ui) 0.0
          (ui-work-width ui) (f32 (rl:window-width)) (ui-work-height ui) (f32 (rl:window-height)))
    ;; Panes that are gone make room.
    (when (zerop (mod (ui-frame ui) 600))
      (forget-panes ui)
      (forget-memory ui))
    (setf (ui-order ui) (delete-if (lambda (pane) (< (pane-frame pane) (- (ui-frame ui) 2))) (ui-order ui))
          (ui-popups ui) (let ((lost (position-if (lambda (popup) (< (popup-frame popup) (- (ui-frame ui) 2))) (ui-popups ui))))
                           (subseq (ui-popups ui) 0 lost)))
    (when (and (ui-moving ui) (not (rl:mouse-down-p)) (not (rl:mouse-released-p))) (setf (ui-moving ui) nil))
    (setf (ui-hovered ui) (find-hovered-pane))
    (scroll-with-finger)
    ;; Whoever puts the keyboard on the screen away is done with the field.
    (when (keyboard-hidden-p) (activate-keyboard nil))
    ;; Escape first calls off what is dragged, then leaves a field of text, then closes a popup.
    (setf (ui-cancelled ui) (forget-cargo))
    (when (and (not (ui-cancelled ui)) (rl:key-pressed-p :escape) (ui-popups ui)
               (or (null (ui-keyboard ui)) (and (keyboard-used-p) (not (editing-p))))
               (not (popup-modal (car (last (ui-popups ui))))))
      (setf (ui-popups ui) (butlast (ui-popups ui))))
    (when (or (rl:mouse-pressed-p) (rl:mouse-pressed-p :right))
      (let* ((pane (ui-hovered ui)) (depth (if pane (pane-depth pane) 0))
             (modal (position-if #'popup-modal (ui-popups ui) :from-end t)))
        ;; A click closes the popups in front of what is clicked.
        (let ((left (min (length (ui-popups ui)) (max depth (if modal (1+ modal) 0)))))
          (setf (ui-closed ui) (mapcar #'popup-id (nthcdr left (ui-popups ui)))
                (ui-popups ui) (subseq (ui-popups ui) 0 left)))
        (when (and pane (eq (pane-kind pane) :window))
          (setf (ui-focused ui) pane)
          (raise pane))
        (unless pane (setf (ui-focused ui) nil (ui-keyboard ui) nil))))))

(defun seen-under-mouse-p (pane)
  "True if the mouse is over PANE where it is seen: inside each of the panes that it is in."
  (let ((x (rl:mouse-x)) (y (rl:mouse-y)) (around (pane-parent pane)))
    (and (rl:point-in-rectangle-p x y (pane-x pane) (pane-y pane) (pane-width pane) (pane-height pane))
         (or (eq pane (pane-root pane)) (null around)
             (and (rl:point-in-rectangle-p x y (pane-inner-x around) (pane-inner-y around)
                                           (pane-inner-width around) (pane-inner-height around))
                  (seen-under-mouse-p around))))))

(defun pane-to-scroll (frame)
  "The innermost pane under the mouse that can scroll, of those there were in FRAME."
  (let ((ui *ui*) (best nil))
    (when (ui-hovered ui)
      (loop for pane being the hash-values of (ui-panes ui)
            when (and (= (pane-frame pane) frame) (eq (pane-root pane) (ui-hovered ui))
                      (plusp (scroll-limit pane))
                      (seen-under-mouse-p pane)
                      (or (null best) (< (* (pane-width pane) (pane-height pane)) (* (pane-width best) (pane-height best)))))
              do (setf best pane)))
    best))

(defun scroll-with-wheel ()
  "Turn the wheel of the mouse into scrolling of the innermost pane under it that
can scroll."
  (let* ((ui *ui*) (turned (rl:mouse-wheel))
         (pane (unless (or (zerop turned) (ui-wheel-taken ui)) (pane-to-scroll (ui-frame ui)))))
    (when pane
      (setf (pane-stick pane) nil
            (pane-scroll-goal pane)
            (rl:clamp (- (or (pane-scroll-goal pane) (pane-scroll-y pane)) (* turned +wheel-step+)) 0.0 (scroll-limit pane)))
      (rl:request-frame 2))))

(defun pulled-p (axis)
  "True if the widget that is held is one that is pulled along AXIS, :X or :Y."
  (and (ui-active *ui*)
       (case (ui-active-pull *ui*)
         ((t) t)
         (:held (>= (or (finger-held) 0) +pick-up+))
         (t (eq axis (ui-active-pull *ui*))))))

(defun scroll-with-finger ()
  "Let a finger pull the pane it is on, unless it is pulling a widget. This is before the widgets
of the frame, so that the one it came down on is let go of, and not clicked."
  (let ((ui *ui*))
    (when (rl:mouse-pressed-p) (setf (ui-panning ui) nil))
    (multiple-value-bind (dx dy down begun) (finger-pan)
      (when (and begun (null (ui-moving ui)) (null (ui-cargo ui)) (not (pulled-p begun)))
        (let ((pane (pane-to-scroll (1- (ui-frame ui)))))
          (when pane (setf (ui-panning ui) pane (ui-active ui) nil))))
      (let ((pane (ui-panning ui)))
        (cond ((null pane))
              ((and (not down) (= 0 dx dy)) (setf (ui-panning ui) nil))
              ;; The pane keeps within its limits by itself.
              (t (setf (pane-scroll-goal pane) nil
                       (pane-stick pane) nil)
                 (decf (pane-scroll-y pane) dy)
                 (decf (pane-scroll-x pane) dx)))))))

(defun end-ui (target)
  (let ((ui *ui*))
    (when (or (ui-cargo ui) (and (ui-popups ui) (not (popup-modal (car (last (ui-popups ui))))))) (rl:expect-back))
    (scroll-with-wheel)
    (move-keyboard)
    (finish-moving)
    (unless (ui-active-seen ui) (setf (ui-active ui) nil))
    (setf (ui-hover-time ui) (if (and (ui-hot ui) (eql (ui-hot ui) (ui-hot-before ui)))
                                 (+ (ui-hover-time ui) (rl:frame-time))
                                 0.0))
    (when (and (ui-hot ui) (< (ui-hover-time ui) 1.0)) (rl:request-frame)) ; for tooltips that wait
    (cond ((/= (ui-linger-frame ui) (ui-frame ui)) (setf (ui-linger ui) nil)) ; nothing asked: the mouse has left
          (t (incf (ui-linger-time ui) (rl:frame-time))
             (when (< (ui-linger-time ui) 1.0) (rl:request-frame))))
    (let ((modal (find-if #'popup-modal (ui-popups ui) :from-end t)))
      (dolist (pane (sorted-panes ui))
        (when (and (= (pane-frame pane) (ui-frame ui)) (not (pane-hidden pane)))
          (when (and modal (eq pane (popup-pane modal)))
            (let ((*draw-list* target))
              (rl:draw-rectangle 0 0 (rl:window-width) (rl:window-height) (style :dim-behind))))
          (append-draw-list target (pane-draw-list pane)))))
    (let ((*draw-list* target))
      (draw-dock-targets)
      (when (> (ui-hot-count ui) 1) (warn-of-same-id)))))

(defun warn-of-same-id ()
  "Tell the programmer that two widgets under the mouse cannot be told apart."
  (let* ((text "Two widgets here have the same id. Put WITH-ID around one of them, or give it an :ID.")
         (x (+ (rl:mouse-x) 14)) (y (- (rl:mouse-y) 34)))
    (rl:draw-rectangle x y (+ 16 (width-of text)) 26 (style :bad) :radius 4)
    (put-text text (+ x 8) (+ y 5) rl:+white+)))

(defun call-with-ui (function)
  (when *pane* (error "WITH-UI is inside another WITH-UI. Once in a frame is enough."))
  (let ((target *draw-list*) (*id* +first-id+))
    (begin-ui)
    (multiple-value-prog1 (funcall function)
      (end-ui target))))

(defmacro with-ui (() &body body)
  "Run BODY, in which the functions of raclette.ui make windows and widgets, and
draw them in front of what has been drawn in this frame. Use it once a frame."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-ui #'body)))

(defun reset-ui ()
  "Forget where windows are and what widgets remember, in the window that is
being drawn, or outside a frame, in the one on the desktop."
  (setf *ui* (make-ui))
  nil)
