(in-package #:raclette.ui)

;;; Tables. The columns are set out from left to right, and rows are drawn as
;;; they come. What a row's ground looks like depends on how high it becomes,
;;; so room is kept for it in the draw list and filled in when that is known:
;;; see RESERVE-RECTANGLE.

(defstruct (table (:copier nil))
  (id 0) (names #()) (lefts #()) (widths #()) (aligns #())
  (x 0.0) (width 0.0)
  (row 0 :type fixnum) (column 0 :type fixnum)
  (row-top 0.0) (row-bottom 0.0)
  (striped nil) (lines nil)
  (first-index 0 :type fixnum))

(defvar *table* nil "The table around the present row.")

(defun column-spec (column)
  "COLUMN, a string or (string &key width weight align), as four values."
  (destructuring-bind (name &key width weight (align :left)) (if (listp column) column (list column))
    (values name width (or weight 1) align)))

(defun dragged-widths (table)
  "The widths the user has dragged the columns of TABLE to, a vector, or nil. Setf-able."
  (remembered (make-id :widths (table-id table))))

(defun (setf dragged-widths) (widths table)
  (setf (remembered (make-id :widths (table-id table))) widths))

(defun lay-out-columns (table columns width gap)
  "Give the columns of TABLE their places. Widths the user has dragged to come first."
  (let* ((n (length columns)) (dragged (dragged-widths table)) (fixed 0) (weights 0)
         (wanted (make-array n)) (names (make-array n)) (aligns (make-array n)))
    ;; A column wants a width, or less than nothing: its weight, negated.
    (loop for column in columns for i from 0
          do (multiple-value-bind (name width weight align) (column-spec column)
               (let ((width (or (and dragged (= (length dragged) n) (aref dragged i)) width)))
                 (setf (aref names i) name
                       (aref aligns i) align
                       (aref wanted i) (if width (f32 width) (- (f32 weight))))
                 (if width (incf fixed width) (incf weights weight)))))
    (let* ((room (max 0.0 (- width fixed (* gap n)))) (x (table-x table))
           (lefts (make-array n)) (widths (make-array n)))
      (dotimes (i n)
        (let ((w (if (minusp (aref wanted i)) (max 24.0 (* room (/ (- (aref wanted i)) weights))) (aref wanted i))))
          (setf (aref lefts i) (fround x) (aref widths i) (fround w))
          (incf x (+ (fround w) gap))))
      (setf (table-names table) names (table-aligns table) aligns
            (table-lefts table) lefts (table-widths table) widths))))

(defun drag-column-edge (table i gap y height)
  "Let the mouse drag the line between column I and the next, to make it wider or narrower."
  (let* ((n (length (table-names table))) (left (aref (table-lefts table) i))
         (edge (+ left (aref (table-widths table) i) (/ gap 2))))
    (multiple-value-bind (clicked hovered held)
        (interact (make-id i (make-id :edge (table-id table))) (- edge 4) y 8 height :tab nil :pull t)
      (declare (ignore clicked))
      (when (or hovered held)
        (rl:set-cursor :resize-x)
        (rl:draw-rectangle (- edge 1) y 2 height (ink :accent)))
      (when held
        ;; Once one is dragged, all but the last keep their widths.
        ;; The widths of another number of columns, under the same name, are of no use.
        (let* ((kept (dragged-widths table))
               (dragged (if (and kept (= (length kept) n)) kept (copy-seq (table-widths table)))))
          (setf (aref dragged i) (max 24.0 (f32 (- (rl:mouse-x) left (/ gap 2))))
                (aref dragged (1- n)) nil
                (dragged-widths table) dragged))))
    (rl:draw-rectangle (fround edge) (+ y 3) 1 (- height 6) (ink :border))))

(defun draw-table-header (table sort gap resizable)
  "The names of the columns. Returns the new SORT, if a name is clicked."
  (let* ((n (length (table-names table))) (height (+ 2 (line-height))) (result sort))
    (multiple-value-bind (x y) (place-item 0 height)
      (declare (ignore x))
      (rl:draw-rectangle (table-x table) y (table-width table) height (ink :header) :radius 3)
      (dotimes (i n)
        (let* ((left (aref (table-lefts table) i)) (width (aref (table-widths table) i))
               (name (aref (table-names table) i)) (sorted (and (consp sort) (eql (car sort) i))))
          (when (and resizable (< i (1- n)))
            (drag-column-edge table i gap y height))
          (when (listp sort)
            (multiple-value-bind (clicked hovered)
                (interact (make-id i (make-id :name (table-id table))) (- left (/ gap 2)) y (+ width gap) height)
              (draw-keyboard-ring (make-id i (make-id :name (table-id table))) (- left (/ gap 2)) y (+ width gap) height)
              (when hovered (rl:draw-rectangle (- left (/ gap 2)) y (+ width gap) height (ink :hot) :radius 3))
              (when clicked (setf result (cons i (if (and sorted (eq (cdr sort) :up)) :down :up))))))
          (let* ((arrow (if sorted 14 0)) (text (fit-text name (- width arrow))))
            (put-text text
                      (if (eq (aref (table-aligns table) i) :right) (- (+ left width) (width-of text) arrow) left)
                      (+ y (/ (- height (text-height)) 2)) (ink :text-dim)))
          (when sorted
            (draw-arrow (- (+ left width) 13) (+ y (/ (- height 13) 2)) 13 (if (eq (cdr sort) :up) :up :down)
                        (ink :text-dim))))))
    result))

(defun call-with-table (function name columns
                        &key height (header t) (striped t) lines (resizable t) (sort :none) fit)
  (let* ((id (make-id name)) (gap (* 2.0 (style :field-x))) (new-sort sort)
         (table (make-table :id id :striped striped :lines lines)))
    (flet ((set-out (width)
             (setf (table-x table) (pane-cursor-x *pane*) (table-width table) width)
             (lay-out-columns table columns width gap)
             (map-into (table-lefts table) (lambda (left) (+ left (/ gap 2))) (table-lefts table)))
           (rows ()
             (let ((*table* table) (*id* id)) (with-style (:gap-y 0) (funcall function)))))
      (group ()
        (with-style (:gap-y 2)
          (set-out (available-width))
          (when header (setf new-sort (draw-table-header table sort gap resizable)))
          (if (or height fit)
              (child ((list :rows name) :height height :fit fit :border nil :background nil)
                ;; The rows begin where the pane does, under their names.
                (let ((padding (style-padding *pane*)))
                  (decf (pane-left *pane*) padding)
                  (decf (pane-cursor-x *pane*) padding)
                  (decf (pane-cursor-y *pane*) padding)
                  (setf (pane-max-y *pane*) (- (pane-max-y *pane*) padding))
                  (rows)
                  (setf (pane-max-y *pane*) (- (pane-max-y *pane*) (* 2 padding)))))
              (rows)))))
    new-sort))

(defmacro table ((name columns &rest options &key height header striped lines resizable sort fit) &body body
                 &environment environment)
  "A table; BODY makes its ROWs. COLUMNS is a list of names, or of (name &key width
weight align): WIDTH fixes a column, the rest share what is left by WEIGHT, and
ALIGN is :LEFT, :CENTER or :RIGHT. With HEIGHT, as for CHILD, the rows scroll
under the names. SORT is a place that holds nil or (column . :up or :down), set
when a name is clicked: see SORT-ROWS. HEADER, STRIPED and RESIZABLE are true if
not given; LINES draws lines between rows."
  (declare (ignore height header striped lines resizable fit))
  (let ((options (loop for (name value) on options by #'cddr unless (eq name :sort) append (list name value))))
    (if sort
        (multiple-value-bind (bindings get set) (place-parts sort environment)
          (let ((old (gensym "OLD")) (new (gensym "NEW")))
            `(let* (,@bindings (,old ,get))
               (flet ((body () ,@body))
                 (declare (dynamic-extent #'body))
                 (let ((,new (call-with-table #'body ,name ,columns :sort ,old ,@options)))
                   (unless (equal ,new ,old) ,(funcall set new) t))))))
        `(flet ((body () ,@body))
           (declare (dynamic-extent #'body))
           (call-with-table #'body ,name ,columns ,@options)
           nil))))

(defun sort-rows (rows sort &rest keys)
  "A new list of ROWS in the order that SORT, the place given to TABLE, asks for.
KEYS are functions, one for each column, that return a number or a string."
  (if (null sort)
      (coerce rows 'list)
      (destructuring-bind (column . direction) sort
        (flet ((before (a b)
                 (if (and (realp a) (realp b))
                     (< a b)
                     (and (string-lessp (princ-to-string a) (princ-to-string b)) t))))
          (stable-sort (copy-list (coerce rows 'list))
                       (if (eq direction :up) #'before (lambda (a b) (before b a)))
                       :key (or (nth column keys) #'identity))))))

(defun row-height () "The height of a table row with one line of text." (+ 4.0 (line-height)))

(defun call-with-row (function &key selected clickable id)
  (let* ((table (or *table* (error "ROW works only inside TABLE."))) (pane *pane*)
         (x (table-x table)) (width (table-width table)) (top (pane-cursor-y pane))
         ;; The ground is under the cells, but how high it is they decide.
         (ground (reserve-rectangle)))
    (setf (table-column table) 0 (table-row-top table) top (table-row-bottom table) (+ top (row-height)))
    (let ((*id* (make-id (or id (list :row (table-row table))))) (clicked nil) (hovered nil))
      (funcall function)
      (let ((height (- (table-row-bottom table) top)))
        (when clickable
          (multiple-value-setq (clicked hovered) (interact (make-id :row) x top width height :kind (when selected :chosen)))
          (draw-keyboard-ring (make-id :row) x top width height))
        (set-rectangle ground x top width height
                       (cond (selected (ink :selected))
                             (hovered (ink :hot))
                             ((and (table-striped table) (oddp (table-row table))) (ink :stripe))
                             (t rl:+blank+)))
        (when (table-lines table)
          (rl:draw-rectangle x (+ top height -1) width 1 (ink :border)))
        (incf (table-row table))
        (setf (pane-cursor-x pane) (pane-left pane) (pane-cursor-y pane) (+ top height) (pane-line-height pane) 0.0
              (pane-max-y pane) (max (pane-max-y pane) (+ top height)))
        (set-item-rectangle x top width height)
        (setf (ui-item-hovered *ui*) (mouse-over-p x top width height)))
      clicked)))

(defmacro row ((&rest options &key selected clickable id) &body body)
  "A row of a TABLE; BODY makes its CELLs. SELECTED lights it up. If CLICKABLE, all
of it can be clicked, and ROW returns true when it is. ID, any object, tells rows
apart if their order changes."
  (declare (ignore selected clickable id))
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-row #'body ,@options)))

(defun call-with-cell (function)
  (let* ((table (or *table* (error "CELL works only inside ROW."))) (i (table-column table)) (pane *pane*))
    (when (< i (length (table-names table)))
      (let* ((left (aref (table-lefts table) i)) (width (aref (table-widths table) i)) (top (table-row-top table))
             (start (vertex-count)) (pane-left (pane-left pane)) (inner-width (pane-inner-width pane))
             (max-x (pane-max-x pane)) (*id* (make-id i)))
        (setf (pane-left pane) left (pane-cursor-x pane) left (pane-cursor-y pane) (+ top 4) (pane-line-height pane) 0.0
              (pane-text-start pane) nil (pane-max-x pane) left
              (pane-inner-width pane) (+ (- (+ left width) (pane-inner-x pane)) (style-padding pane)))
        (rl:with-clip (left -1e6 (+ width 4) 2e6)
          (with-style (:gap-y 4) (funcall function)))
        ;; Aligned to the right or middle by moving what was drawn.
        (let ((room (max 0.0 (- (+ left width) (pane-max-x pane)))))
          (ecase (aref (table-aligns table) i)
            (:left)
            (:right (move-vertices start (fround room) 0))
            (:center (move-vertices start (fround (/ room 2)) 0))))
        (setf (table-row-bottom table) (max (table-row-bottom table)
                                            (fround (+ (pane-last-y pane) (pane-last-height pane) 4)))
              (pane-left pane) pane-left (pane-inner-width pane) inner-width (pane-max-x pane) max-x)))
    (incf (table-column table))
    nil))

(defmacro cell (() &body body)
  "The next cell of a ROW. Widgets in BODY can be as wide as the column."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-cell #'body)))

(defmacro do-visible-rows ((index count) &body body)
  "Run BODY, which makes one ROW of one line, with INDEX from 0 below COUNT, but only
for rows that are seen. For tables with a HEIGHT and very many rows."
  `(flet ((body (,index)
            (setf (table-row *table*) ,index)
            ,@body))
     (declare (dynamic-extent #'body))
     (with-style (:gap-y 0) (call-with-visible #'body ,count (row-height)))))
