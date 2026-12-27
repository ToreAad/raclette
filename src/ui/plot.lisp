(in-package #:raclette.ui)

;;; Pictures of numbers: small ones for a glance, PLOT-LINES and PLOT-BARS, and
;;; PLOT, with axes, to measure in.

(defun plot-range (values low high)
  "The least and greatest of VALUES, where LOW and HIGH do not say otherwise."
  (let ((least (or low (reduce #'min values :initial-value most-positive-single-float)))
        (greatest (or high (reduce #'max values :initial-value most-negative-single-float))))
    (cond ((< least greatest) (values (f32 least) (f32 greatest)))
          ((= least greatest) (values (- (f32 least) 1.0) (+ (f32 greatest) 1.0)))
          (t (values 0.0 1.0)))))

(defun %plot (label values kind width height low high overlay color)
  (let* ((values (coerce values 'vector)) (n (length values)) (width (resolve-width width)) (height (f32 height))
         (id (make-id label)))
    (multiple-value-bind (low high) (plot-range values low high)
      (multiple-value-bind (x y) (place-item width height)
        (multiple-value-bind (clicked hovered) (interact id x y width height :tab nil)
          (declare (ignore clicked))
          (rl:draw-rectangle x y width height (ink :field) :radius (style :radius))
          (let* ((left (+ x 6)) (top (+ y 6)) (w (- width 12)) (h (- height 12)) (color (or color (ink :accent)))
                 (step (if (eq kind :bars) (/ w (max 1 n)) (/ w (max 1 (1- n)))))
                 ;; The value the mouse points at: a bar it is in, or the nearest point of a line.
                 (at (when (and hovered (plusp n))
                       (rl:clamp (funcall (if (eq kind :bars) #'floor #'round) (- (rl:mouse-x) left) step) 0 (1- n)))))
            (flet ((y-of (value) (+ top (* h (- 1.0 (rl:clamp (/ (- (f32 value) low) (- high low)) 0.0 1.0))))))
              (ecase kind
                (:lines
                 ;; With more values than pixels, the ones between are left out.
                 (let ((stride (max 1 (floor n (max 1 (* 2 w))))))
                   (rl:path-begin)
                   (loop for i from 0 below n by stride do (rl:path-to (+ left (* i step)) (y-of (aref values i))))
                   (rl:stroke-path color :thickness 1.5)
                   (when at (rl:draw-circle (+ left (* at step)) (y-of (aref values at)) 3.5 color))))
                (:bars
                 (let ((zero (y-of (rl:clamp 0.0 low high))))
                   (dotimes (i n)
                     (let ((v (y-of (aref values i))))
                       (rl:draw-rectangle (+ left (* i step)) (min v zero) (max 1.0 (- step 1.0)) (max 1.0 (abs (- zero v)))
                                          (if (eql i at) (ink :accent-hot) color)))))))
              (when overlay (put-text overlay (+ x (/ (- width (width-of overlay)) 2)) (+ y 4) (ink :text-dim)))
              (when at
                (tooltip () (text "~D: ~A" at (number-text (aref values at) nil))))
              (set-item-rectangle x y width height)))))
      (put-label label)
      nil)))

(defun plot-lines (label values &key width (height 80) low high overlay color)
  "A line through VALUES, a sequence of numbers. LOW and HIGH are the bottom and top
of the plot, if not the least and greatest value. OVERLAY is a string to write on
it. Pointing at a value shows it."
  (%plot label values :lines width height low high overlay color))

(defun plot-bars (label values &key width (height 80) (low 0) high overlay color)
  "A bar for each of VALUES. The rest is as for PLOT-LINES."
  (%plot label values :bars width height low high overlay color))

;;; Plots with axes. Numbers are double floats until they are places on the
;;; screen, since a single float cannot tell one second of this year from the next.

(defstruct (curve (:copier nil))
  "A line in a plot."
  (label nil) (ys #() :type vector) (xs nil :type (or null vector)) (kind :lines) (color 0))

(defun make-curves (series)
  "The SERIES given to PLOT as curves, each with its colour."
  (loop for (label values . options) in series for i from 0
        collect (destructuring-bind (&key xs color (kind :lines)) options
                  (make-curve :label label :ys (coerce values 'vector) :xs (and xs (coerce xs 'vector)) :kind kind
                              ;; Colours that are used twice would say that two lines are the same.
                              :color (or color (nth i (style :plot-colors)) (ink :text-dim))))))

(defun curve-count (curve)
  (if (curve-xs curve) (min (length (curve-xs curve)) (length (curve-ys curve))) (length (curve-ys curve))))
(defun curve-x (curve i)
  (if (curve-xs curve) (float (aref (curve-xs curve) i) 1d0) (float i 1d0)))
(defun curve-y (curve i)
  "The value at I, or nil where there is none."
  (let ((y (aref (curve-ys curve) i))) (and y (float y 1d0))))

(defun curve-position (curve x)
  "The index of the first point of CURVE that is not to the left of X."
  (let ((low 0) (high (curve-count curve)))
    (loop while (< low high)
          do (let ((middle (floor (+ low high) 2)))
               (if (< (curve-x curve middle) x) (setf low (1+ middle)) (setf high middle))))
    low))

(defun nearest-point (curve x)
  "The index of the point of CURVE nearest to X that has a value, or nil."
  (let* ((n (curve-count curve)) (at (curve-position curve x))
         (after (loop for i from at below n when (curve-y curve i) return i))
         (before (loop for i from (1- at) downto 0 when (curve-y curve i) return i)))
    (if (and after before)
        (if (< (- (curve-x curve after) x) (- x (curve-x curve before))) after before)
        (or after before))))

(defun full-range (low high)
  "LOW and HIGH as a pair, farther apart if there is nothing between them."
  (let ((low (float low 1d0)) (high (float high 1d0)))
    (if (> (- high low) (* 1d-12 (max (abs low) (abs high))))
        (cons low high)
        (let ((more (max 1d0 (* 1d-6 (abs low))))) (cons (- low more) (+ low more))))))

(defun x-extent (curves low high)
  "The range of the x axis that shows all of CURVES, where LOW and HIGH do not say otherwise."
  (let ((curves (remove 0 curves :key #'curve-count)))
    (full-range (or low (loop for curve in curves minimize (curve-x curve 0)))
                (or high (loop for curve in curves maximize (curve-x curve (1- (curve-count curve))))))))

(defun y-extent (curves xs low high)
  "The range of the y axis that shows what CURVES have between XS, with a little air."
  (let ((least nil) (most nil))
    (dolist (curve curves)
      (loop for i from (curve-position curve (car xs)) below (curve-count curve)
            while (<= (curve-x curve i) (cdr xs))
            do (let ((y (curve-y curve i)))
                 (when y (setf least (min y (or least y)) most (max y (or most y)))))))
    (let ((air (if least (* 0.05d0 (- most least)) 0d0)))
      (full-range (or low (if least (- least air) 0)) (or high (if most (+ most air) (1+ (or low 0))))))))

;;; Round numbers.

(defun tick-step (span count)
  "The least of 1, 2 and 5 times a power of ten that goes into SPAN no more than COUNT
times, and how many decimals it takes to write it, as values."
  (let* ((raw (/ span (max 1 count))) (power (floor (log raw 10d0))) (unit (expt 10 power)))
    (loop for times in '(1 2 5 10)
          when (>= (* times unit) (* raw 0.999999d0))
            return (values (* times unit) (max 0 (- (if (= times 10) (1+ power) power)))))))

(defun ticks (range step)
  "The multiples of STEP in RANGE. They are rational, so nothing is lost in writing them."
  (loop for i from (ceiling (car range) step) to (floor (cdr range) step) collect (* i step)))

(defun axis-text (value decimals format)
  "VALUE as text by FORMAT, a string for FORMAT, a function, or nil for so many DECIMALS."
  (cond ((stringp format) (format nil format value))
        (format (funcall format value))
        ((zerop decimals) (format nil "~D" (round value)))
        (t (format nil "~,VF" decimals (float value 1d0)))))

(defun x-ticks (range width format)
  "The numbers to write along WIDTH: a list of (value . text), and their decimals, as values."
  (loop for count = (max 1 (floor width 70)) then (floor count 2)
        do (multiple-value-bind (step decimals) (tick-step (- (cdr range) (car range)) count)
             (let ((ticks (loop for value in (ticks range step) collect (cons value (axis-text value decimals format)))))
               (when (or (<= count 1)
                         (< (+ 14 (loop for (nil . text) in ticks maximize (width-of text)))
                            (* width (/ step (- (cdr range) (car range))))))
                 (return (values ticks decimals)))))))

(defun y-ticks (range height format)
  "As X-TICKS, for numbers above each other."
  (multiple-value-bind (step decimals)
      (tick-step (- (cdr range) (car range)) (max 1 (floor height (* 2.2 (text-height)))))
    (values (loop for value in (ticks range step) collect (cons value (axis-text value decimals format))) decimals)))

;;; Zoom and pan. What the user has zoomed to is remembered, as a list of the
;;; ranges of x and y; one that is nil follows the values.

(defun zoomed (range at factor)
  "RANGE made FACTOR times as long around the number AT."
  (let ((low (+ at (* factor (- (car range) at)))) (high (+ at (* factor (- (cdr range) at)))))
    ;; Beyond this, neighbouring numbers are the same.
    (if (< (* 1d-10 (max (abs low) (abs high))) (- high low) 1d200) (cons low high) range)))

(defun moved (range distance) (cons (+ (car range) distance) (+ (cdr range) distance)))

(defun change-view (id xs ys left top width height hovered held)
  "Zoom with the wheel and move with the mouse the plot ID, whose axes show XS and YS.
On the numbers of an axis, only that axis."
  (let* ((ui *ui*) (view (remembered id (list nil nil))) (new view)
         (x-only (> (if held (ui-grab-y ui) (rl:mouse-y)) (+ top height))) (y-only (< (if held (ui-grab-x ui) (rl:mouse-x)) left))
         (x-scale (/ (- (cdr xs) (car xs)) width)) (y-scale (/ (- (cdr ys) (car ys)) height)))
    (when hovered
      (setf (ui-wheel-taken ui) t)
      (unless (zerop (rl:mouse-wheel))
        (let ((factor (expt 0.85d0 (rl:mouse-wheel))))
          (setf new (list (if y-only (first new) (zoomed xs (+ (car xs) (* x-scale (- (rl:mouse-x) left))) factor))
                          (if x-only (second new) (zoomed ys (- (cdr ys) (* y-scale (- (rl:mouse-y) top))) factor)))))))
    (when held
      (let ((dx (rl:mouse-dx)) (dy (rl:mouse-dy)))
        (setf new (list (if (or y-only (zerop dx)) (first new) (moved (or (first new) xs) (- (* dx x-scale))))
                        (if (or x-only (zerop dy)) (second new) (moved (or (second new) ys) (* dy y-scale)))))))
    (when (and hovered (rl:double-clicked-p)) (setf new (list nil nil)))
    (unless (equal new view)
      (setf (remembered id) new)
      (rl:request-frame 2))))

;;; Drawing.

(defun draw-curve-line (curve first end x-of y-of width)
  "The line of CURVE from the point FIRST to before END, broken where there is no value."
  (let ((last-x nil) (last-y nil) (dx 0.0) (dy 0.0))
    (labels ((finish ()
               (rl:stroke-path (curve-color curve) :thickness 1.75)
               (setf last-x nil dx 0.0 dy 0.0))
             (point (i)
               (let ((x (funcall x-of (curve-x curve i))) (y (funcall y-of (curve-y curve i))))
                 (when last-x
                   (let ((new-dx (- x last-x)) (new-dy (- y last-y)))
                     ;; Where a line turns back on itself, its two sides would meet and leave it
                     ;; thin just at a peak. There it ends, and another begins.
                     (when (minusp (+ (* dx new-dx) (* dy new-dy)))
                       (rl:stroke-path (curve-color curve) :thickness 1.75)
                       (rl:path-to last-x last-y))
                     (setf dx new-dx dy new-dy)))
                 (rl:path-to x y)
                 (setf last-x x last-y y))))
      (rl:path-begin)
      (if (<= (- end first) (* 2 width))
          (loop for i from first below end
                do (if (curve-y curve i) (point i) (finish)))
          ;; With more points than pixels, the least and the greatest in each column of
          ;; pixels are enough, and no peak is lost.
          (let ((column nil) (least nil) (most nil))
            (flet ((finish-column ()
                     (when least
                       (point (min least most))
                       (unless (= least most) (point (max least most))))
                     (setf least nil most nil)))
              (loop for i from first below end
                    do (let ((y (curve-y curve i)) (now (floor (funcall x-of (curve-x curve i)))))
                         (unless (eql now column) (finish-column) (setf column now))
                         (cond ((null y) (finish-column) (finish))
                               ((null least) (setf least i most i))
                               ((< y (curve-y curve least)) (setf least i))
                               ((> y (curve-y curve most)) (setf most i)))))
              (finish-column))))
      (finish))))

(defun draw-curve (curve xs x-of y-of width)
  "The points of CURVE between XS, and the lines to those just outside."
  (let ((first (max 0 (1- (curve-position curve (car xs)))))
        (end (min (curve-count curve) (+ 2 (curve-position curve (cdr xs))))))
    (ecase (curve-kind curve)
      (:lines (draw-curve-line curve first end x-of y-of width))
      (:points (loop for i from first below end
                     do (when (curve-y curve i)
                          (rl:draw-circle (funcall x-of (curve-x curve i)) (funcall y-of (curve-y curve i)) 3 (curve-color curve))))))))

(defun draw-line-sample (color x y)
  "A piece of the line of COLOR, beside a line of text at Y."
  (rl:draw-rectangle x (+ y (/ (text-height) 2) -1.5) 14 3 color :radius 1.5))

(defun draw-legend (curves x y width)
  (let ((right (+ x width)))
    (dolist (curve curves)
      (let* ((text (or (curve-label curve) "")) (end (+ x 20 (width-of text))))
        (when (<= end right)
          (draw-line-sample (curve-color curve) x y)
          (put-text text (+ x 20) y (ink :text-dim)))
        (setf x (+ end 16))))))

(defun point-at-values (curves xs at x-of y-of top height x-text y-text)
  "Show what CURVES are where the mouse is, at AT on the x axis: in the curve with the
point nearest to that, and in the others what is there or close by."
  (let* ((mouse (rl:mouse-x)) (best nil) (distance nil))
    (flet ((place (curve i) (funcall x-of (curve-x curve i))))
      (dolist (curve curves)
        (let ((i (nearest-point curve at)))
          (when (and i (<= (car xs) (curve-x curve i) (cdr xs)))
            (let ((away (abs (- (place curve i) mouse))))
              (when (or (null distance) (< away distance)) (setf best (curve-x curve i) distance away))))))
      (when best
        (rl:draw-rectangle (fround (funcall x-of best)) top 1 height (ink :text-dim))
        (let ((points (loop for curve in curves for i = (nearest-point curve best)
                            when (and i (< (abs (- (place curve i) (funcall x-of best))) 6)) collect (cons curve i))))
          (loop for (curve . i) in points
                do (rl:draw-circle (place curve i) (funcall y-of (curve-y curve i)) 4.5 (curve-color curve)))
          (call-keeping-item
           (lambda ()
             (tooltip ()
               (dim-text "~A" (funcall x-text best))
               (loop for (curve . i) in points
                     do (multiple-value-bind (x y) (place-item 14 (text-height)) (draw-line-sample (curve-color curve) x y))
                        (same-line)
                        (text "~A~@[  ~A~]" (funcall y-text (aref (curve-ys curve) i)) (curve-label curve)))))))))))

(defun plot (name series &key (width :fill) (height 200) low high x-low x-high format x-format)
  "A plot with axes. SERIES is a list of lines, each a list (label values &key xs
color kind): VALUES are the heights, a sequence in which NIL is a gap; XS, as many
numbers that never get smaller, are where they are, if not at 0, 1, 2 and so on; KIND
is :LINES or :POINTS. NAME tells the plot from others and is not shown.

LOW, HIGH, X-LOW and X-HIGH are the ends of the axes; without them everything is in
view. The wheel zooms and the mouse moves the plot, on the numbers of an axis only
that axis; a double click goes back. Pointing at it shows the values there. FORMAT and
X-FORMAT say how to write numbers: a string for CL:FORMAT, or a function that returns one."
  (let* ((id (make-id name)) (curves (make-curves series)) (width (resolve-width width)) (height (resolve-height height))
         (legend (if (some #'curve-label curves) (+ 6.0 (text-height)) 0.0))
         (plot-height (max 10.0 (- height legend (text-height) 14)))
         (view (remembered id))
         (xs (or (first view) (x-extent curves x-low x-high))) (ys (or (second view) (y-extent curves xs low high))))
    (multiple-value-bind (x y) (place-item width height)
      (multiple-value-bind (y-ticks y-decimals) (y-ticks ys plot-height format)
        (let* ((margin (+ 10.0 (loop for (nil . text) in y-ticks maximize (width-of text))))
               (left (+ x margin)) (top (+ y legend 4)) (plot-width (max 10.0 (- width margin 8))))
          (multiple-value-bind (x-ticks x-decimals) (x-ticks xs plot-width x-format)
            (labels ((place (value range from length)
                       (f32 (rl:clamp (+ from (* length (/ (- value (car range)) (- (cdr range) (car range))))) -1d5 1d5)))
                     (x-of (value) (place value xs left plot-width))
                     (y-of (value) (place value ys (+ top plot-height) (- plot-height))))
              (multiple-value-bind (clicked hovered held) (interact id x y width height :tab nil)
                (declare (ignore clicked))
                (rl:draw-rectangle left top plot-width plot-height (ink :field) :radius 3)
                (draw-legend (remove nil curves :key #'curve-label) left y plot-width)
                (loop for (value . text) in y-ticks
                      do (rl:draw-rectangle left (fround (y-of value)) plot-width 1 (ink :border))
                         (put-text text (- left 6 (width-of text)) (- (y-of value) (/ (text-height) 2)) (ink :text-dim)))
                (loop for (value . text) in x-ticks
                      do (rl:draw-rectangle (fround (x-of value)) top 1 plot-height (ink :border))
                         (put-text text (rl:clamp (- (x-of value) (/ (width-of text) 2)) x (max x (- (+ x width) (width-of text))))
                                   (+ top plot-height 4) (ink :text-dim)))
                (rl:with-clip (left top plot-width plot-height)
                  (dolist (curve curves) (draw-curve curve xs #'x-of #'y-of plot-width))
                  (when (and hovered (not held) (rl:point-in-rectangle-p (rl:mouse-x) (rl:mouse-y) left top plot-width plot-height))
                    (point-at-values curves xs (rl:remap (rl:mouse-x) left (+ left plot-width) (car xs) (cdr xs)) #'x-of #'y-of top plot-height
                                     (lambda (value) (axis-text value (+ 2 x-decimals) x-format))
                                     (lambda (value) (axis-text value (if (integerp value) 0 (+ 2 y-decimals)) format)))))
                (change-view id xs ys left top plot-width plot-height hovered held)))))))
    nil))
