(in-package #:raclette.layout)

;;; Boxes inside boxes, that find their own sizes and places: a port of Nic
;;; Barker's Clay. A layout is made anew in each frame. While the body of
;;; WITH-LAYOUT runs, the boxes in it are put in a tree; at its end the tree is
;;; measured and drawn:
;;;
;;;   1. from the inside out, each box finds the size its content needs;
;;;   2. from the outside in, widths are settled: boxes that grow share what is
;;;      left over, and if there is too little room, the widest give way first;
;;;   3. text is broken into lines, now that its width is known, and the
;;;      heights that follow from that go from the inside out;
;;;   4. heights are settled as widths were;
;;;   5. places follow, and everything is drawn, floating boxes last.

(defstruct (axis (:copier nil))
  "One of the two directions of a box: across, or down."
  (kind :fit :type (member :fit :grow :percent :fixed))
  (low 0.0 :type single-float)          ; the limits of its size
  (high 1e9 :type single-float)
  (share 0.0 :type single-float)        ; for :percent, 0 to 1
  (size 0.0 :type single-float)
  (least 0.0 :type single-float)        ; what it can be pressed together to
  (before 0.0 :type single-float) (after 0.0 :type single-float) ; padding
  (place 0.0 :type single-float)
  (align :start :type (member :start :center :end))
  (scroll nil)
  (content 0.0 :type single-float))     ; the size of what is in it, for scrolling

(defstruct (item (:copier nil))
  (id 0 :type fixnum)
  (parent nil)
  (children '() :type list)             ; the last first, until the box is closed
  (count 0 :type fixnum)
  (across (make-axis) :type axis)
  (down (make-axis) :type axis)
  (along :across :type (member :across :down)) ; the direction its children go in
  (gap 0.0 :type single-float)
  (aspect nil)
  (float nil :type list) (z 0 :type fixnum)
  (anchor nil)                          ; the box that it floats from, once that is found
  (background nil) (radius 0) (border nil) (image nil) (tint rl:+white+) (draw nil)
  ;; Only for text:
  (string nil) (lines nil) (font nil) (font-size 0) (color 0) (wrap t)
  (text-align :left :type (member :left :center :right))
  (line-height 0.0 :type single-float))

(defstruct (memory (:copier nil))
  "What is remembered of a box until the next frame."
  (x 0.0) (y 0.0) (width 0.0) (height 0.0) (clip nil) (layer 0)
  (scroll-x 0.0 :type single-float) (scroll-y 0.0 :type single-float) (goal-y nil)
  (limit-x 0.0 :type single-float) (limit-y 0.0 :type single-float)
  (frame 0)                             ; the frame it was last drawn in
  (seen 0)                              ; the frame it last scrolled in, drawn or not
  (layout 0)                            ; the layout that last had a box of its name
  (told nil))                           ; true once a warning has been given about it

(defstruct (layers (:copier nil))
  "The floating boxes of a frame lie in layers, counted through all its layouts, and the rest in layer 0. The
mouse is over the highest only."
  (frame -1 :type fixnum)               ; the frame that COUNT and OVER are of
  (count 0 :type fixnum)                ; how many layers it has so far
  (over 0 :type fixnum)                 ; the highest of them that the mouse is over
  (top 0 :type fixnum))                 ; what that was in the frame before, which is what boxes ask about

(defvar *memories* (make-hash-table) "The memories of the boxes of a window, by their ids.")
(defvar *layers* (make-layers) "The layers of the floating boxes of a window.")
(keep-by-window '*memories* 'make-hash-table)
(keep-by-window '*layers* 'make-layers)

(defun layers ()
  "The layers of this frame. Those of the last frame are put away the first time this is asked in a new one."
  (let ((layers *layers*) (frame (rl:frame-count)))
    (unless (= frame (layers-frame layers))
      (setf (layers-top layers) (if (= frame (1+ (layers-frame layers))) (layers-over layers) 0)
            (layers-frame layers) frame (layers-count layers) 0 (layers-over layers) 0))
    layers))

(defvar *layouts* 0 "How many layouts have been made.")
(defvar *layout* 0 "The number of the layout that is being made, by which a name that is used twice in it is found.")
(defvar *item* nil "The box that is open.")
(defvar *floating* '() "The floating boxes of this layout.")

(defmacro axis-of (item axis)
  `(if (eq ,axis :across) (item-across ,item) (item-down ,item)))

;;; Saying what a box is like.

(defun set-size (axis size)
  "Give AXIS the size that a program asked for: see BOX."
  (destructuring-bind (kind &optional a b) (if (listp size) size (list size))
    (cond ((realp kind)
           (setf (axis-kind axis) :fixed (axis-low axis) (f32 kind) (axis-high axis) (f32 kind)))
          ((eq kind :percent)
           (setf (axis-kind axis) :percent (axis-share axis) (/ (f32 a) 100.0)))
          ((member kind '(:fit :grow))  ; the lower limit counts if they are the wrong way round
           (setf (axis-kind axis) kind (axis-low axis) (f32 (or a 0))
                 (axis-high axis) (max (axis-low axis) (f32 (or b 1e9)))))
          (t (error "~S is not a size for a box: give a number, :FIT, :GROW, (:FIT low high), (:GROW low high) ~
                     or (:PERCENT n)."
                    size)))))

(defun set-padding (item padding)
  (destructuring-bind (left &optional (top left) (right left) (bottom top))
      (if (listp padding) padding (list padding))
    (setf (axis-before (item-across item)) (f32 left) (axis-after (item-across item)) (f32 right)
          (axis-before (item-down item)) (f32 top) (axis-after (item-down item)) (f32 bottom))))

;;; A box is known again in the next frame by its id: that of the name a
;;; program gave it, or else of where it is among the boxes around it.

(defun mix (a b)
  "A number of A and B, such that those of numbers near them are far from it: child 32 of one box is not child 1
of the next. After the last step of SplitMix64."
  (declare (type (and unsigned-byte fixnum) a b))
  (let* ((word #xFFFFFFFFFFFFFFFF)
         (h (logand word (* (logxor a (logand word (* b #x9E3779B97F4A7C15))) #xBF58476D1CE4E5B9))))
    (logand most-positive-fixnum (logxor h (ash h -31)))))

(defun name-hash (name)
  "A number for NAME, the same for names that are EQUAL. SXHASH is not asked about a list or a vector: it may
leave out all but the beginning of the one, and looks at nothing in the other."
  (typecase name
    (cons (loop with hash = 11
                for rest = name then (cdr rest)
                while (consp rest) do (setf hash (mix hash (name-hash (car rest))))
                finally (return (if rest (mix hash (name-hash rest)) hash))))
    ((and vector (not string)) (reduce #'mix name :key #'name-hash :initial-value 13))
    (t (sxhash name))))

(defun named-id (name)
  "The id of the box that a program calls NAME."
  (mix 7 (name-hash name)))

(defun tell (memory control &rest arguments)
  "Warn, the first time that there is something to say about the box of MEMORY."
  (unless (memory-told memory)
    (setf (memory-told memory) t)
    (apply #'warn control arguments)))

(defun open-box (name)
  "Begin a box inside *ITEM*."
  (let* ((parent *item*) (n (incf (item-count parent)))
         (item (make-item :parent parent :id (if name (named-id name) (mix (item-id parent) n)) :z (item-z parent))))
    (when name
      (let ((memory (memory-of item)))
        (when (= (memory-layout memory) *layout*)
          (tell memory "Two boxes of one layout have the :ID ~S, so what is remembered of the one, such as where it ~
                        is and how far it has scrolled, is of the other too." name))
        (setf (memory-layout memory) *layout*)))
    item))

(defun configure (item &key (direction :row) (width :fit) (height :fit) (padding 0) (gap 0)
                         (align-x :left) (align-y :top) background (radius 0) border image (tint rl:+white+)
                         draw scroll float aspect)
  (let ((across (item-across item)) (down (item-down item)))
    (set-size across width)
    (set-size down height)
    (set-padding item padding)
    (setf (item-along item) (ecase direction (:row :across) (:column :down))
          (item-gap item) (f32 gap)
          (axis-align across) (ecase align-x (:left :start) (:center :center) (:right :end))
          (axis-align down) (ecase align-y (:top :start) (:center :center) (:bottom :end))
          (item-background item) background (item-radius item) radius (item-border item) border
          (item-image item) image (item-tint item) tint (item-draw item) draw
          (item-aspect item) (and aspect (plusp aspect) aspect)
          (item-float item) float)
    (ecase scroll
      ((nil)) (:x (setf (axis-scroll across) t)) (:y (setf (axis-scroll down) t))
      ((t) (setf (axis-scroll across) t (axis-scroll down) t)))
    (when float (setf (item-z item) (+ (item-z item) (getf float :z 1)))))
  item)

(defun close-box (item)
  "End the box ITEM: find the size its content needs, and put it in its parent."
  (setf (item-children item) (nreverse (item-children item)))
  (dolist (direction '(:across :down)) (fit-item item direction))
  (fit-aspect item)
  (if (item-float item)
      (push item *floating*)
      (push item (item-children (item-parent item)))))

(defun limit (axis size) (max (axis-low axis) (min size (axis-high axis))))

(defun fit-item (item direction)
  "Give ITEM the size of its children and padding in DIRECTION, within its limits."
  (let* ((axis (axis-of item direction)) (padding (+ (axis-before axis) (axis-after axis))) (size 0.0) (least 0.0)
         (percent (eq (axis-kind axis) :percent))) ; its size comes from the box around it, later
    (declare (type single-float padding size least))
    (cond ((eq direction (item-along item))
           (dolist (child (item-children item))
             (incf size (axis-size (axis-of child direction)))
             (incf least (axis-least (axis-of child direction))))
           (let ((gaps (* (item-gap item) (max 0 (1- (length (item-children item)))))))
             (incf size gaps) (incf least gaps)))
          (t (dolist (child (item-children item))
               (setf size (max size (axis-size (axis-of child direction)))
                     least (max least (axis-least (axis-of child direction)))))))
    (setf (axis-size axis) (if percent 0.0 (limit axis (+ size padding)))
          (axis-least axis) (if percent 0.0 (limit axis (if (axis-scroll axis) padding (+ least padding)))))))

(defun fit-aspect (item)
  "Let the height of ITEM follow from its width, if its shape is given."
  (when (item-aspect item)
    (let ((width (axis-size (item-across item))) (height (axis-size (item-down item)))
          (aspect (f32 (item-aspect item))))
      (cond ((plusp width) (setf (axis-size (item-down item)) (/ width aspect)))
            ((plusp height) (setf (axis-size (item-across item)) (* height aspect)))))))

;;; Settling sizes, from the outside in.

(defun near (a b) (< (abs (- a b)) 0.01))

(defun compress (axes excess)
  "Make AXES smaller by EXCESS together: the largest first, until they are no
larger than the next, then those together, and none smaller than it can be."
  (loop while (and (> excess 0.01) axes)
        do (let* ((largest (reduce #'max axes :key #'axis-size))
                  (second (reduce #'max (remove largest axes :key #'axis-size :test #'near)
                                  :key #'axis-size :initial-value 0.0))
                  (all (remove-if-not (lambda (axis) (near (axis-size axis) largest)) axes))
                  (step (min (- largest second) (/ excess (length all)))))
             (dolist (axis all)
               (let ((new (max (axis-least axis) (- (axis-size axis) step))))
                 (decf excess (- (axis-size axis) new))
                 (setf (axis-size axis) new)
                 (when (<= new (axis-least axis)) (setf axes (remove axis axes))))))))

(defun expand (axes room)
  "Make AXES larger by ROOM together: the smallest first, until all are equal, and
none larger than it may be."
  (loop while (and (> room 0.01) axes)
        do (let* ((smallest (reduce #'min axes :key #'axis-size))
                  (second (reduce #'min (remove smallest axes :key #'axis-size :test #'near)
                                  :key #'axis-size :initial-value 1e9))
                  (all (remove-if-not (lambda (axis) (near (axis-size axis) smallest)) axes))
                  (step (min (- second smallest) (/ room (length all)))))
             (dolist (axis all)
               (let ((new (min (axis-high axis) (+ (axis-size axis) step))))
                 (decf room (- new (axis-size axis)))
                 (setf (axis-size axis) new)
                 (when (>= new (axis-high axis)) (setf axes (remove axis axes))))))))

(defun settle (item direction)
  "Settle the sizes of what is inside ITEM in DIRECTION, now that its own is known."
  (let* ((axis (axis-of item direction)) (children (item-children item)) (along (eq direction (item-along item)))
         (inner (- (axis-size axis) (axis-before axis) (axis-after axis)))
         (gaps (if along (* (item-gap item) (max 0 (1- (length children)))) 0.0)))
    (flet ((child-axis (child) (axis-of child direction)))
      (dolist (child children)
        (let ((axis (child-axis child)))
          (when (eq (axis-kind axis) :percent)
            (setf (axis-size axis) (max 0.0 (* (axis-share axis) (- inner gaps))))
            (when (eq direction :across) (fit-aspect child)))))
      (let* ((axes (mapcar #'child-axis children))
             (elastic (loop for child in children for a in axes
                            ;; Text that does not wrap keeps its width.
                            unless (or (member (axis-kind a) '(:percent :fixed))
                                       (and (item-string child) (not (item-wrap child)) (eq direction :across)))
                              collect a)))
        (cond (along
               (let ((room (- inner gaps (reduce #'+ axes :key #'axis-size))))
                 (cond ((minusp room) (unless (axis-scroll axis) (compress elastic (- room))))
                       (t (expand (remove :grow axes :key #'axis-kind :test-not #'eq) room)))))
              (t
               (let ((room (if (axis-scroll axis)
                               (max inner (reduce #'max axes :key #'axis-size :initial-value 0.0))
                               inner)))
                 (dolist (a elastic)
                   (when (eq (axis-kind a) :grow) (setf (axis-size a) (min room (axis-high a))))
                   (setf (axis-size a) (max (axis-least a) (min (axis-size a) room))))))))
      (dolist (child children) (settle child direction)))))

(defun whole-lines (string)
  "The lines that STRING has without being wrapped: a list of strings."
  (loop for start = 0 then (1+ end)
        for end = (position #\Newline string :start start)
        collect (subseq string start end)
        while end))

(defun break-lines (item)
  "Break the text inside ITEM into lines, and let heights follow, inside out."
  (cond ((item-string item)
         (let ((width (axis-size (item-across item))))
           (setf (item-lines item)
                 (if (item-wrap item)
                     (rl:wrap-text (item-string item) width :size (item-font-size item) :font (item-font item))
                     (whole-lines (item-string item)))
                 (axis-size (item-down item)) (* (item-line-height item) (length (item-lines item)))
                 (axis-least (item-down item)) (axis-size (item-down item)))))
        (t (mapc #'break-lines (item-children item))
           (fit-item item :down)
           (when (item-aspect item)
             (setf (axis-size (item-down item)) (/ (axis-size (item-across item)) (f32 (item-aspect item)))
                   (axis-least (item-down item)) (axis-size (item-down item))
                   (axis-kind (item-down item)) :fit)))))

;;; Places.

(defun memory-of (item)
  (or (gethash (item-id item) *memories*) (setf (gethash (item-id item) *memories*) (make-memory))))

(defun place (item direction at)
  "Put ITEM at AT in DIRECTION, and what is in it inside it."
  (let* ((axis (axis-of item direction)) (children (item-children item)) (along (eq direction (item-along item)))
         (inner (- (axis-size axis) (axis-before axis) (axis-after axis)))
         (content (cond ((null children) 0.0)
                        (along (+ (reduce #'+ children :key (lambda (c) (axis-size (axis-of c direction))))
                                  (* (item-gap item) (1- (length children)))))
                        (t (reduce #'max children :key (lambda (c) (axis-size (axis-of c direction)))))))
         (scroll (if (axis-scroll axis)
                     (let ((memory (memory-of item)) (limit (max 0.0 (- content inner))))
                       ;; A box that is out of view is not drawn, but how far it has scrolled is still wanted.
                       (setf (memory-seen memory) (rl:frame-count))
                       (if (eq direction :across)
                           (setf (memory-limit-x memory) limit
                                 (memory-scroll-x memory) (min limit (memory-scroll-x memory)))
                           (setf (memory-limit-y memory) limit
                                 (memory-scroll-y memory) (min limit (memory-scroll-y memory)))))
                     0.0)))
    (setf (axis-place axis) (f32 at) (axis-content axis) content)
    (flet ((start (size)
             (let ((free (max 0.0 (- inner size))))
               (+ at (axis-before axis) (- scroll)
                  (ecase (axis-align axis) (:start 0.0) (:center (/ free 2)) (:end free))))))
      (let ((next (if along (start content) 0.0)))
        (dolist (child children)
          (let ((size (axis-size (axis-of child direction))))
            (place child direction (fround (if along next (start size))))
            (when along (incf next (+ size (item-gap item))))))))))

(defun point-share (point) (ecase point ((:left :top) 0.0) (:center 0.5) ((:right :bottom) 1.0)))

(defun find-item (id item)
  (if (= id (item-id item)) item (some (lambda (child) (find-item id child)) (item-children item))))

(defun floating-around (item)
  "The floating box that ITEM is in, which may be itself, or nil."
  (loop for box = item then (item-parent box)
        while box
        when (item-float box) return box))

(defun anchor (item to root floating)
  "The box that the floating box ITEM is to float from, which the name TO may say."
  (cond ((eq to :root) root)
        ((null to) (item-parent item))
        ((let ((id (named-id to)))
           (or (find-item id root) (some (lambda (other) (find-item id other)) floating))))
        (t (tell (memory-of item) "A box is to float from the box ~S, and there is none: it floats from all of the layout."
                 to)
           root)))

(defun place-floating (item root floating)
  "Lay out the floating box ITEM beside the box it floats from. If that one floats too, it comes first."
  (unless (item-anchor item)
    (destructuring-bind (&key (x 0) (y 0) (at '(:left :top)) (point '(:left :top)) to &allow-other-keys) (item-float item)
      (let* ((box (setf (item-anchor item) (anchor item to root floating))) (holder (floating-around box)))
        (when holder (place-floating holder root floating))
        (flet ((take-size (direction)   ; what follows from the box around, which is not known before
                 (let ((axis (axis-of item direction)) (around (axis-size (axis-of box direction))))
                   (case (axis-kind axis)
                     (:grow (setf (axis-size axis) (limit axis around)))
                     (:percent (setf (axis-size axis) (* (axis-share axis) around)))))))
          (take-size :across)
          (settle item :across)
          (break-lines item)            ; which gives it the height of what is in it
          (take-size :down)
          (settle item :down))
        (loop for direction in '(:across :down) for offset in (list x y) for of-box in at for of-item in point
              for axis = (axis-of item direction) for around = (axis-of box direction)
              do (place item direction (fround (+ (axis-place around) (* (point-share of-box) (axis-size around))
                                                  (- (* (point-share of-item) (axis-size axis))) (f32 offset)))))))))

(defun cut-by (box)
  "The boxes that cut off what of BOX is outside them, since they scroll: the innermost first."
  (let ((around (if (item-float box) (and (getf (item-float box) :clip) (item-anchor box)) (item-parent box))))
    (cond ((null around) '())
          ((item-float box) (cut-by around)) ; what cuts the box it floats from, but not that box
          ((or (axis-scroll (item-across around)) (axis-scroll (item-down around))) (cons around (cut-by around)))
          (t (cut-by around)))))

(defun draw-floating (item layer)
  "Draw the floating box ITEM, which is in LAYER, whole, or if it asks for it, as much as is seen of the box it
floats from."
  (labels ((draw (boxes)
             (if boxes
                 (let ((across (item-across (first boxes))) (down (item-down (first boxes))))
                   (rl:with-clip ((axis-place across) (axis-place down) (axis-size across) (axis-size down))
                     (draw (rest boxes))))
                 (draw-item item (current-clip) layer))))
    (draw (cut-by item))))

;;; Drawing.

(defun draw-item (item clip layer)
  (let* ((across (item-across item)) (down (item-down item)) (x (axis-place across)) (y (axis-place down))
         (width (axis-size across)) (height (axis-size down)) (radius (item-radius item)))
    (unless (item-string item)
      (let ((memory (memory-of item)))
        (setf (memory-x memory) x (memory-y memory) y (memory-width memory) width (memory-height memory) height
              (memory-clip memory) clip (memory-layer memory) layer (memory-frame memory) (rl:frame-count))))
    ;; What is out of view is not drawn, but what floats from it may be.
    (when (or (null clip)
              (destructuring-bind (x0 y0 x1 y1) clip
                (and (< x x1) (> (+ x width) x0) (< y y1) (> (+ y height) y0))))
      (when (item-background item) (rl:draw-rectangle x y width height (item-background item) :radius radius))
      (when (item-image item)
        (rl:draw-image (item-image item) x y :width width :height height :tint (item-tint item)))
      (when (item-draw item) (funcall (item-draw item) x y width height))
      (when (item-lines item)
        (loop for line in (item-lines item) for top from y by (item-line-height item)
              do (let ((free (- width (rl:text-width line :size (item-font-size item) :font (item-font item)))))
                   (rl:draw-text line (+ x (ecase (item-text-align item) (:left 0) (:center (/ free 2)) (:right free)))
                                 top (item-color item) :size (item-font-size item) :font (item-font item)))))
      (flet ((children ()
               (dolist (child (item-children item))
                 (draw-item child (current-clip) layer))))
        (cond ((or (axis-scroll across) (axis-scroll down))
               (rl:with-clip (x y width height) (children))
               (draw-scrollbar item))
              (t (children))))
      (let ((border (item-border item)))
        (when border
          (destructuring-bind (thickness &optional (color #x00000030)) (if (listp border) border (list border))
            (rl:draw-rectangle x y width height color :radius radius :outline thickness)))))))

(defun draw-scrollbar (item)
  "A thin mark at the right of a box that scrolls, while the mouse is over it."
  (let* ((memory (memory-of item)) (limit (memory-limit-y memory)) (height (axis-size (item-down item))))
    (when (and (plusp limit) (over-p memory))
      (let* ((size (max 20.0 (/ (* height height) (+ height limit))))
             (y (* (- height size) (/ (memory-scroll-y memory) limit))))
        (rl:draw-rectangle (+ (axis-place (item-across item)) (axis-size (item-across item)) -7)
                           (+ (axis-place (item-down item)) y 2) 5 (- size 4) #x80808090 :radius 2.5)))))

;;; The mouse, by where boxes were in the last frame.

(defvar *pulled* nil "The memory of the box that a finger scrolls, or nil.")
(keep-by-window '*pulled* (constantly nil))

(defun over-p (memory)
  (let ((x (rl:mouse-x)) (y (rl:mouse-y)))
    (and (>= (memory-frame memory) (1- (rl:frame-count)))
         (rl:point-in-rectangle-p x y (memory-x memory) (memory-y memory) (memory-width memory) (memory-height memory))
         (or (null (memory-clip memory))
             (destructuring-bind (x0 y0 x1 y1) (memory-clip memory)
               (and (<= x0 x) (< x x1) (<= y0 y) (< y y1)))))))

(defun hovered-p (&optional id)
  "True if the mouse is over the box this is called in, or the box ID, and no box
floats in between. It works in the options of the box too:
(box (:background (if (hovered-p) light dark)) ...)."
  (let ((memory (gethash (if id (named-id id) (item-id *item*)) *memories*)))
    (and memory (>= (memory-layer memory) (layers-top (layers))) (over-p memory))))

(defun clicked-p (&optional id (button :left))
  "True in the frame in which BUTTON goes down over the box: see HOVERED-P. For a finger it is when it is lifted
again, unless it scrolled."
  (and (hovered-p id)
       (if (and (eq button :left) (eq (rl:pointer-kind) :touch))
           (and (rl:mouse-released-p) (null *pulled*))
           (rl:mouse-pressed-p button))))

(defun box-rectangle (id)
  "Where the box ID was in the last frame: x, y, width and height, as values, or nil."
  (let ((memory (gethash (named-id id) *memories*)))
    (when memory (values (memory-x memory) (memory-y memory) (memory-width memory) (memory-height memory)))))

(defun scroll-position (id)
  "How far down the box ID is scrolled. Setf-able."
  (let ((memory (gethash (named-id id) *memories*))) (if memory (memory-scroll-y memory) 0.0)))
(defun (setf scroll-position) (value id)
  (let* ((id (named-id id)) (memory (or (gethash id *memories*) (setf (gethash id *memories*) (make-memory)))))
    (setf (memory-goal-y memory) nil (memory-seen memory) (rl:frame-count) (memory-scroll-y memory) (f32 (max 0 value)))))

(defun approach-goal (memory)
  "Move the box of MEMORY some of the way to where the wheel sent it."
  (let ((goal (rl:clamp (memory-goal-y memory) 0.0 (memory-limit-y memory))))
    (setf (memory-scroll-y memory) (glide (memory-scroll-y memory) goal))
    (when (= (memory-scroll-y memory) goal) (setf (memory-goal-y memory) nil))))

(defun scrolling-under (items)
  "The memories of the innermost boxes under the mouse that can scroll sideways, and that can scroll down, and
true if the box that a finger pulls is among ITEMS: as values. The boxes that are on their way are moved."
  (let ((across nil) (down nil) (pulled nil) (top (layers-top (layers))))
    (labels ((visit (item)
               (when (or (axis-scroll (item-across item)) (axis-scroll (item-down item)))
                 (let ((memory (memory-of item)))
                   (when (memory-goal-y memory) (approach-goal memory))
                   (when (eq memory *pulled*) (setf pulled t))
                   (when (and (over-p memory) (>= (memory-layer memory) top))
                     (when (plusp (memory-limit-x memory)) (setf across memory))
                     (when (plusp (memory-limit-y memory)) (setf down memory)))))
               (mapc #'visit (item-children item))))
      (mapc #'visit items))
    (values across down pulled)))

(defun pull-box (across down mine)
  "Let a finger scroll the box under it that can go its way, ACROSS or DOWN, and then that box until it is lifted
and all is still. MINE is true if the box that it pulls now is of this layout: there may be others in the frame."
  (multiple-value-bind (dx dy held begun) (finger-pan)
    (cond (begun
           (let ((memory (if (eq begun :x) (or across down) (or down across))))
             (when (or memory mine) (setf *pulled* memory mine (and memory t)))))
          ((or (rl:mouse-pressed-p) (and (not held) (= 0 dx dy))) (setf *pulled* nil)))
    (let ((memory *pulled*))
      (when (and memory mine)
        (setf (memory-goal-y memory) nil
              (memory-scroll-y memory) (rl:clamp (- (memory-scroll-y memory) dy) 0.0 (memory-limit-y memory))
              (memory-scroll-x memory) (rl:clamp (- (memory-scroll-x memory) dx) 0.0 (memory-limit-x memory)))))))

(defun scroll-boxes (items)
  "Let the wheel and a finger scroll, and move the boxes that are on their way."
  (multiple-value-bind (across down mine) (scrolling-under items)
    (pull-box across down mine)
    (multiple-value-bind (up right) (rl:mouse-wheel)
      (when (and (or across down) (not (= 0 up right)))
        (if down
            (setf (memory-goal-y down)
                  (rl:clamp (- (or (memory-goal-y down) (memory-scroll-y down)) (* +wheel-step+ up))
                            0.0 (memory-limit-y down)))
            (decf right up))            ; a wheel that only turns one way scrolls sideways, if nothing can go down
        (when across
          (setf (memory-scroll-x across)
                (rl:clamp (+ (memory-scroll-x across) (* +wheel-step+ right)) 0.0 (memory-limit-x across))))
        (rl:request-frame 2)))))

;;; What programs write.

(defun call-with-layout (function &key (x 0) (y 0) (width (rl:window-width)) (height (rl:window-height)) id)
  (let* ((root (make-item :id (named-id (or id :root)) :along :down)) (*floating* '()) (*item* root)
         (*layout* (incf *layouts*)) (layers (layers)))
    (set-size (item-across root) width)
    (set-size (item-down root) height)
    (funcall function)
    (setf (item-children root) (nreverse (item-children root)))
    (dolist (direction '(:across :down)) (fit-item root direction))
    (settle root :across)
    (break-lines root)
    (settle root :down)
    (place root :across (f32 x))
    (place root :down (f32 y))
    ;; A box that floats from a floating box comes after it, and of two that are as high, the one made last.
    (let ((floating (stable-sort (reverse *floating*) #'< :key #'item-z)))
      (dolist (item floating) (place-floating item root floating))
      (scroll-boxes (cons root floating))
      (draw-item root (current-clip) 0)
      (dolist (item floating)
        (let ((layer (incf (layers-count layers))))
          (draw-floating item layer)
          (when (over-p (memory-of item)) (setf (layers-over layers) layer)))))
    ;; Forget boxes that have been gone for a while.
    (when (zerop (mod (rl:frame-count) 600))
      (let ((frame (rl:frame-count)))
        (maphash (lambda (id memory)
                   (when (< (max (memory-frame memory) (memory-seen memory)) (- frame 600)) (remhash id *memories*)))
                 *memories*)))
    (values (axis-size (item-across root)) (axis-size (item-down root)))))

(defmacro with-layout ((&rest options &key x y width height id) &body body)
  "Lay out the BOXes in BODY, below each other, and draw them. X, Y, WIDTH and HEIGHT
say where; without them, all of the window is used. WIDTH and HEIGHT may be :FIT.
Returns the width and height the layout had, as values. ID tells layouts in the
same frame apart."
  (declare (ignore x y width height id))
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-layout #'body ,@options)))

(defmacro box ((&rest options &key id direction width height padding gap align-x align-y background radius border
                                image tint draw scroll float aspect)
               &body body)
  "A box, with the boxes and TEXT in BODY inside it. All OPTIONS may be left out.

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
            may have the same"
  (declare (ignore direction width height padding gap align-x align-y background radius border image tint draw
                   scroll float aspect))
  `(let ((*item* (open-box ,id)))
     (configure *item* ,@(loop for (key value) on options by #'cddr unless (eq key :id) collect key and collect value))
     ,@body
     (close-box *item*)
     nil))

(defun text (string &key (size 16) (color rl:+black+) (font rl:*font*) (align :left) (wrap t) line-height)
  "Text in a BOX. It takes several lines if it must, unless WRAP is nil. ALIGN is
:LEFT, :CENTER or :RIGHT; LINE-HEIGHT is the distance between lines."
  (let* ((item (open-box nil)) (line-height (f32 (or line-height (rl:line-height :size size :font font))))
         (widest (f32 (ceiling (rl:measure-text string :size size :font font)))) (word 0.0))
    ;; It can be as narrow as its longest word.
    (loop with start = 0
          for end = (or (position-if (lambda (c) (member c '(#\Space #\Newline))) string :start start)
                        (length string))
          do (setf word (max word (rl:text-width string :start start :end end :size size :font font))
                   start (1+ end))
          until (>= end (length string)))
    (setf (item-string item) string (item-font item) font (item-font-size item) size (item-color item) color
          (item-text-align item) align (item-wrap item) wrap (item-line-height item) line-height
          (axis-size (item-across item)) widest
          (axis-least (item-across item)) (if wrap (min (f32 (ceiling word)) widest) widest)
          (axis-size (item-down item)) line-height (axis-least (item-down item)) line-height)
    (push item (item-children *item*))
    nil))
