(in-package #:raclette)

;;; Shapes. All of them go through a path: a list of points that is then
;;; filled or stroked. As in Dear ImGui, edges are smoothed in the triangles
;;; themselves: a fringe one pixel wide fades to clear. Shapes are thus
;;; smooth on every renderer, at every size, without multisampling.

(defun fringe ()
  "How wide one pixel of the screen is, in the units being drawn in."
  (let ((list *draw-list*))
    (/ (max 1e-6 (* (draw-list-scale list) (draw-list-density list))))))

(defun path-begin ()
  "Start a new path, with no points."
  (setf (draw-list-path-count *draw-list*) 0)
  nil)

(declaim (inline add-point))
(defun add-point (list x y)
  "Add the point X, Y to the path of the draw list LIST."
  (declare (type draw-list list) (type single-float x y))
  (let* ((n (draw-list-path-count list)) (at (* 2 n)) (path (draw-list-path list)))
    (declare (type f32-vector path) (type index n at))
    (when (> (+ at 2) (length path))
      (setf path (grown path (+ at 2)) (draw-list-path list) path))
    ;; A point on top of the last one has no direction to it, and is left out.
    (unless (and (plusp n)
                 (< (abs (- x (aref path (- at 2)))) 1e-4)
                 (< (abs (- y (aref path (- at 1)))) 1e-4))
      (setf (aref path at) x
            (aref path (1+ at)) y
            (draw-list-path-count list) (1+ n)))))

(defun path-to (x y)
  "Add the point X, Y to the path."
  (add-point *draw-list* (f32 x) (f32 y))
  nil)

(defun arc-steps (radius degrees)
  "How many straight lines an arc needs to be nowhere more than a fifth of a
pixel from round."
  (declare (type single-float radius degrees))
  (let* ((pixels (min 1e5 (abs (/ radius (the single-float (fringe)))))) (share (min 1e3 (/ (abs degrees) 360.0))))
    (declare (type (single-float 0.0 1e5) pixels) (type (single-float 0.0 1e3) share))
    (if (< pixels 0.5)
        1
        (max 1 (the fixnum (ceiling (* share (max 8.0 (* +pi+ (sqrt (* 2.5 pixels)))))))))))

(defun path-arc (x y radius start end)
  "Add an arc around X, Y to the path, from START to END degrees. Degrees go
clockwise from the direction of the x axis."
  (with-f32 (x y radius start end)
    (let* ((list *draw-list*) (steps (arc-steps radius (- end start)))
           (first (radians start)) (step (/ (radians (- end start)) steps))
           ;; Each point is the last one turned by STEP, which spares a sine and
           ;; a cosine for each.
           (turn-x (cos step)) (turn-y (sin step))
           (dx (* radius (cos first))) (dy (* radius (sin first))))
      (declare (type fixnum steps) (type single-float first step turn-x turn-y dx dy))
      (loop repeat (1+ steps)
            do (add-point list (+ x dx) (+ y dy))
               (psetf dx (- (* dx turn-x) (* dy turn-y))
                      dy (+ (* dx turn-y) (* dy turn-x)))))))

(defun path-curve (x1 y1 x2 y2 x y)
  "Add a cubic Bezier curve to the path, from its last point to X, Y, with the
control points X1, Y1 and X2, Y2."
  (when (zerop (draw-list-path-count *draw-list*))
    (error "PATH-CURVE goes on from the last point of the path, and there is none yet. Call PATH-TO first."))
  (with-f32 (x1 y1 x2 y2 x y)
    (let* ((list *draw-list*) (n (* 2 (draw-list-path-count list))) (path (draw-list-path list))
           (x0 (aref path (- n 2))) (y0 (aref path (- n 1)))
           (length (+ (abs (- x1 x0)) (abs (- y1 y0)) (abs (- x2 x1)) (abs (- y2 y1))
                      (abs (- x x2)) (abs (- y y2))))
           (steps (round (clamp (sqrt (/ length (fringe))) 4.0 64.0))))
      (loop for i from 1 to steps
            do (let* ((b (/ (f32 i) steps)) (a (- 1.0 b)))
                 (flet ((at (p0 p1 p2 p3)
                          (+ (* a a a p0) (* 3 a a b p1) (* 3 a b b p2) (* b b b p3))))
                   (path-to (at x0 x1 x2 x) (at y0 y1 y2 y))))))))

(defun path-rectangle (x y width height &optional (radius 0))
  "Add a rectangle to the path. RADIUS rounds its corners: a number, or a list
of four, for the top left, top right, bottom right and bottom left."
  (with-f32 (x y width height)
    ;; A size below zero goes the other way from X, Y, and the corners are the same four.
    (when (minusp width) (setf x (+ x width) width (- width)))
    (when (minusp height) (setf y (+ y height) height (- height)))
    (if (eql radius 0)
        (progn (path-to x y) (path-to (+ x width) y)
               (path-to (+ x width) (+ y height)) (path-to x (+ y height)))
        (let ((limit (/ (min (abs width) (abs height)) 2)))
          (flet ((corner (radius cx cy dx dy start)
                   (let ((r (min limit (f32 radius))))
                     (if (<= r 0.0)
                         (path-to cx cy)
                         (path-arc (+ cx (* dx r)) (+ cy (* dy r)) r start (+ start 90))))))
            (destructuring-bind (top-left top-right bottom-right bottom-left)
                (if (listp radius) radius (list radius radius radius radius))
              (corner top-left x y 1.0 1.0 180)
              (corner top-right (+ x width) y -1.0 1.0 270)
              (corner bottom-right (+ x width) (+ y height) -1.0 -1.0 0)
              (corner bottom-left x (+ y height) 1.0 -1.0 90)))))))

(defun same-point-p (path i j)
  "True if the points I and J of PATH are in the same place, or nearly."
  (declare (type f32-vector path) (type fixnum i j))
  (and (< (abs (- (aref path (* 2 i)) (aref path (* 2 j)))) 1e-4)
       (< (abs (- (aref path (1+ (* 2 i))) (aref path (1+ (* 2 j))))) 1e-4)))

(defun closed-count (path n)
  "How many of the N points of PATH a closed shape is made of: a path may end
where it began, and then the last point is one too many."
  (if (and (> n 2) (same-point-p path 0 (1- n))) (1- n) n))

(defun path-normals (list n closed)
  "The directions out of the lines of the path of LIST, from point I to the next."
  (declare (type fixnum n))
  (let ((path (draw-list-path list))
        (normals (setf (draw-list-normals list) (grown (draw-list-normals list) (* 2 (1+ n))))))
    (declare (type f32-vector path normals))
    (dotimes (i n normals)
      (let* ((j (if (= (1+ i) n) 0 (1+ i)))
             (dx (- (aref path (* 2 j)) (aref path (* 2 i))))
             (dy (- (aref path (1+ (* 2 j))) (aref path (1+ (* 2 i)))))
             (length (sqrt (the (single-float 0.0) (+ (* dx dx) (* dy dy))))))
        (cond ((and (= j 0) (not closed))
               ;; The end of an open line goes on as its last piece did.
               (when (plusp i)
                 (setf (aref normals (* 2 i)) (aref normals (- (* 2 i) 2))
                       (aref normals (1+ (* 2 i))) (aref normals (- (* 2 i) 1)))))
              ((zerop length)
               (setf (aref normals (* 2 i)) 0.0 (aref normals (1+ (* 2 i))) 0.0))
              (t
               (setf (aref normals (* 2 i)) (/ dy length)
                     (aref normals (1+ (* 2 i))) (- (/ dx length)))))))))

(declaim (inline joint))
(defun joint (normals before i)
  "The direction out of the corner between the lines BEFORE and I, long enough
that lines moved along it stay as far apart as they were."
  (declare (type f32-vector normals) (type fixnum before i))
  (let* ((x (* 0.5 (+ (aref normals (* 2 before)) (aref normals (* 2 i)))))
         (y (* 0.5 (+ (aref normals (1+ (* 2 before))) (aref normals (1+ (* 2 i))))))
         (square (+ (* x x) (* y y)))
         (factor (if (> square 1e-6) (min (/ square) 5.0) 0.0)))
    (values (* x factor) (* y factor))))

(declaim (inline sharp-p))
(defun sharp-p (normals before i)
  "True if the corner between the lines BEFORE and I is so sharp, under some 53 degrees, that a point
on it would stick far out. JOINT gives up there."
  (declare (type f32-vector normals) (type fixnum before i))
  (< (+ (* (aref normals (* 2 before)) (aref normals (* 2 i)))
        (* (aref normals (1+ (* 2 before))) (aref normals (1+ (* 2 i)))))
     -0.6))

(defun turn (path i j k)
  "Twice the area of the triangle of the points I, J and K of PATH: positive if it
goes clockwise, negative if not."
  (declare (type f32-vector path) (type index i j k))
  (let ((x (aref path (* 2 i))) (y (aref path (1+ (* 2 i)))))
    (- (* (- (aref path (* 2 j)) x) (- (aref path (1+ (* 2 k))) y))
       (* (- (aref path (* 2 k)) x) (- (aref path (1+ (* 2 j))) y)))))

(defun path-shape (path n)
  "Two values: whether the N points of PATH go clockwise, and whether triangles from
the first point to all the others fill it, as they do if it has no dents."
  (declare (type fixnum n))
  (let ((sum 0.0) (least 0.0) (most 0.0))
    (declare (type single-float sum least most))
    (loop for i of-type fixnum from 2 below n
          do (let ((area (turn path 0 (1- i) i)))
               (setf sum (+ sum area) least (min least area) most (max most area))))
    ;; What is this small comes from rounding.
    (let ((slack (* 1e-6 (abs sum))))
      (values (plusp sum) (if (plusp sum) (>= least (- slack)) (<= most slack))))))

(defun ear-p (path next a b c sign)
  "True if the triangle of the points A, B and C, which follow each other, is inside
the path, so that it can be cut off. NEXT holds the point after each that is left."
  (declare (type f32-vector path) (type u32-vector next) (type single-float sign) (type index a b c))
  (let ((area (* sign (turn path a b c))))
    (cond ((minusp area) nil)
          ((zerop area))                ; a point on a straight line
          (t (loop for p = (aref next c) then (aref next p)
                   until (= p a)
                   ;; A path may come back to where it was, as it does to go round a hole.
                   never (and (not (same-point-p path p a)) (not (same-point-p path p b)) (not (same-point-p path p c))
                              (>= (* sign (turn path a b p)) 0.0)
                              (>= (* sign (turn path b c p)) 0.0)
                              (>= (* sign (turn path c a p)) 0.0)))))))

(defun cut-ears (path n clockwise)
  "The corners of triangles that fill the N points of PATH, three for each. They are
found by cutting off one corner after another that has nothing else in it."
  (declare (type f32-vector path) (type index n))
  (let ((next (make-u32-vector n)) (triangles (make-u32-vector (* 3 (- n 2)))) (sign (if clockwise 1.0 -1.0))
        (left n) (a (1- n)) (missed 0) (at 0))
    (declare (type fixnum left missed at) (type index a))
    (dotimes (i n) (setf (aref next i) (if (= (1+ i) n) 0 (1+ i))))
    (loop while (> left 2)
          do (let* ((b (aref next a)) (c (aref next b)))
               ;; When no corner will do, the path crosses itself. Then any is taken, to come to an end.
               (cond ((or (= left 3) (>= missed left) (ear-p path next a b c sign))
                      (setf (aref triangles at) a (aref triangles (+ at 1)) b (aref triangles (+ at 2)) c
                            (aref next a) c
                            missed 0)
                      (incf at 3)
                      (decf left))
                     (t (incf missed)))
               (setf a (aref next a))))
    triangles))

(defun drawn-p (color)
  "True if drawing in COLOR changes anything: a clear colour does only where it replaces what is there."
  (or (plusp (alpha color)) (eq :replace (state-blend (draw-list-state *draw-list*)))))

(defun path-reach (path n x y dx dy)
  "How far the N points of PATH reach from the line through X, Y along DX, DY, times the length of DX, DY."
  (declare (type f32-vector path) (type index n) (type single-float x y dx dy))
  (loop for k of-type index below n
        for px = (aref path (* 2 k)) for py = (aref path (1+ (* 2 k)))
        maximize (abs (- (* dx (- py y)) (* dy (- px x))))))

(defun path-width (path n)
  "How wide the shape of the N points of PATH is where it is narrowest, if it has no dents: the least
that it reaches from the line through one of its sides."
  (declare (type f32-vector path) (type index n))
  (let ((width 1e30))
    (dotimes (i n width)
      (let* ((j (if (= (1+ i) n) 0 (1+ i)))
             (x (aref path (* 2 i))) (y (aref path (1+ (* 2 i))))
             (dx (- (aref path (* 2 j)) x)) (dy (- (aref path (1+ (* 2 j))) y))
             (length (sqrt (the (single-float 0.0) (+ (* dx dx) (* dy dy))))))
        (when (plusp length)
          (setf width (min width (/ (path-reach path n x y dx dy) length))))))))

(defun thin-width (path n fringe)
  "FRINGE, the width of a pixel, or how wide the shape of the N points of PATH is if that is less. Such a
shape is drawn fainter, and its points are moved in by half of its width only, or they would pass each other."
  (declare (type f32-vector path) (type index n) (type single-float fringe))
  (let ((sum 0.0) (around 0.0))
    (declare (type single-float sum around))
    (dotimes (i n)
      (let* ((j (if (= (1+ i) n) 0 (1+ i)))
             (x0 (aref path (* 2 i))) (y0 (aref path (1+ (* 2 i)))) (x1 (aref path (* 2 j))) (y1 (aref path (1+ (* 2 j)))))
        (incf sum (- (* x0 y1) (* x1 y0)))
        (incf around (sqrt (the (single-float 0.0) (+ (expt (- x1 x0) 2) (expt (- y1 y0) 2)))))))
    ;; Its area by half of what is around it is never more than its width, and costs less to find.
    (if (>= (abs sum) (* fringe around))
        fringe
        (min fringe (path-width path n)))))

(defun find-bridges (path n)
  "For each line of the N points of PATH, from its point to the next, the line that goes the same way back, or N
if none does. A path goes in to a hole and out again by two such lines, which are inside the shape and no edge of it."
  (declare (type f32-vector path) (type index n))
  (let ((twins (make-u32-vector n)))
    (fill twins n)
    (dotimes (i n twins)
      (let ((i1 (if (= (1+ i) n) 0 (1+ i))))
        (when (and (= (aref twins i) n) (not (same-point-p path i i1)))
          (loop for j of-type index from (1+ i) below n
                when (and (= (aref twins j) n) (same-point-p path i (if (= (1+ j) n) 0 (1+ j))) (same-point-p path i1 j))
                  do (setf (aref twins i) j (aref twins j) i)
                     (return)))))))

(declaim (inline lines-at))
(defun lines-at (twins i n)
  "The lines that come to the point I of N and leave it, as values. A bridge to a hole is no edge, so where one of
the two is a bridge, the edge goes on with the line beyond the other side of the bridge."
  (declare (type (or null u32-vector) twins) (type index i n))
  (let ((before (if (zerop i) (1- n) (1- i))) (after i))
    (declare (type index before after))
    (when twins
      ;; Beyond a bridge there may be another, where two holes hang by the same point.
      (loop repeat n
            for back = (aref twins before)
            while (< back n)
            do (setf before (if (zerop back) (1- n) (1- back))))
      (loop repeat n
            for out = (aref twins after)
            while (< out n)
            do (setf after (if (= (1+ out) n) 0 (1+ out)))))
    (values before after)))

(defun fill-path (color)
  "Fill the path with COLOR and start a new one. The path may have dents, but must not
cross itself."
  (let* ((list *draw-list*) (path (draw-list-path list)) (n (closed-count path (draw-list-path-count list)))
         (white +white-spot+) (fringe (fringe)) (width (if (>= n 3) (thin-width path n fringe) fringe))
         (color (if (< width fringe) (fade color (/ width fringe)) color)))
    (declare (type color color) (type f32-vector path) (type index n) (type single-float fringe width))
    (when (and (>= n 3) (drawn-p color))
      (use-atlas)
      (multiple-value-bind (clockwise fan) (path-shape path n)
        (let* ((normals (path-normals list n t)) (clear (logandc2 color 255))
               (triangles (if fan nil (cut-ears path n clockwise)))
               ;; Only a shape with dents can have a hole, and the edge has a rim where it is no bridge to one.
               (twins (if fan nil (find-bridges path n))) (edges (if twins (count n twins) n))
               (half (* (if clockwise 0.5 -0.5) width)) (beyond (- (if clockwise fringe (- fringe)) half)))
          (declare (type f32-vector normals) (type single-float half beyond) (type (or null u32-vector) triangles twins)
                   (type index edges))
          (with-geometry ((* 2 n) (+ (* 3 (- n 2)) (* 6 edges)))
            (dotimes (i n)
              (multiple-value-bind (before after) (lines-at twins i n)
                (multiple-value-bind (dx dy) (joint normals before after)
                  (let ((x (aref path (* 2 i))) (y (aref path (1+ (* 2 i)))))
                    (vertex (- x (* half dx)) (- y (* half dy)) 0.0 white white color)
                    (vertex (+ x (* beyond dx)) (+ y (* beyond dy)) 0.0 white white clear)))))
            (if triangles
                (loop for i across triangles do (corner (* 2 i)))
                (loop for i of-type index from 2 below n
                      do (corners 0 (* 2 (1- i)) (* 2 i))))
            (dotimes (i n)
              (let ((a (* 2 i)) (b (if (= (1+ i) n) 0 (* 2 (1+ i)))))
                (unless (and twins (< (aref twins i) n))
                  (corners a (1+ a) (1+ b) a (1+ b) b))))))))
    (path-begin)))

(declaim (inline line-before))
(defun line-before (i n closed)
  "The line that comes to the point I of N. An open path has none to its first point, and the one from it will do."
  (declare (type fixnum i n))
  (cond ((plusp i) (1- i)) (closed (1- n)) (t 0)))

(defun corner-reach (normals before i outer)
  "How far from the corner between the lines BEFORE and I their sides meet on the inside of it, OUTER from the
middle of each. That is nowhere if they go back the way they came."
  (declare (type f32-vector normals) (type index before i) (type single-float outer))
  (let* ((x (* 0.5 (+ (aref normals (* 2 before)) (aref normals (* 2 i)))))
         (y (* 0.5 (+ (aref normals (1+ (* 2 before))) (aref normals (1+ (* 2 i))))))
         (square (+ (* x x) (* y y))))
    (if (< square 1e-5)
        1e30
        (* outer (sqrt (the (single-float 0.0) (max 0.0 (- (/ square) 1.0))))))))

(defun inner-miter (path normals before i n closed outer)
  "Where the lines BEFORE and I, which make a sharp corner at the point I of the N of PATH, meet on the inside of it,
OUTER from the middle of each. Three values: the direction to there from the corner, as JOINT has it but as long as
it must be, and the side of the lines that is the inside, 1.0 or -1.0. The side is 0.0 if there is no such place:
if one of the lines is too short for it, with what the corner at its other end takes of it."
  (declare (type f32-vector path normals) (type index before i n) (type single-float outer))
  (flet ((left (line from to)           ; what the corner between the lines FROM and TO leaves of LINE
           (let* ((end (if (= (1+ line) n) 0 (1+ line)))
                  (dx (- (aref path (* 2 end)) (aref path (* 2 line))))
                  (dy (- (aref path (1+ (* 2 end))) (aref path (1+ (* 2 line))))))
             (- (sqrt (the (single-float 0.0) (+ (* dx dx) (* dy dy)))) (corner-reach normals from to outer)))))
    (let* ((ax (aref normals (* 2 before))) (ay (aref normals (1+ (* 2 before))))
           (bx (aref normals (* 2 i))) (by (aref normals (1+ (* 2 i))))
           (mx (* 0.5 (+ ax bx))) (my (* 0.5 (+ ay by))) (square (+ (* mx mx) (* my my)))
           (reach (corner-reach normals before i outer)) (next (if (and closed (= (1+ i) n)) 0 (1+ i))))
      (if (or (> reach (left before (line-before before n closed) before)) (> reach (left i i next)))
          (values 0.0 0.0 0.0)
          (values (/ mx square) (/ my square) (if (plusp (- (* ax by) (* ay bx))) -1.0 1.0))))))

(defun blunt-corner (x y ax ay bx by inner outer color miter)
  "Fill the gap on the outside of a sharp corner at X, Y, up to a tip half the thickness away.
AX, AY and BX, BY are the normals of the two lines, which end straight across there. If MITER, they
end on the inside where INNER-MITER says, and this fills what is between their ends there too."
  (declare (type single-float x y ax ay bx by inner outer) (type color color))
  (let* ((tx (- by ay)) (ty (- ax bx)) (length (sqrt (the (single-float 0.0) (+ (* tx tx) (* ty ty)))))
         (tx (/ tx length)) (ty (/ ty length)) (white +white-spot+) (clear (logandc2 color 255))
         (side (if (plusp (+ (* ax tx) (* ay ty))) 1.0 -1.0))
         (ax (* side ax)) (ay (* side ay)) (bx (* side bx)) (by (* side by)))
    (declare (type single-float tx ty side ax ay bx by))
    (with-geometry ((if miter 8 7) (if miter 24 18))
      (vertex x y 0.0 white white color)
      (macrolet ((edge (dx dy)
                   `(progn (vertex (+ x (* inner ,dx)) (+ y (* inner ,dy)) 0.0 white white color)
                           (vertex (+ x (* outer ,dx)) (+ y (* outer ,dy)) 0.0 white white clear))))
        (edge ax ay) (edge tx ty) (edge bx by))
      (corners 0 1 3 0 3 5
               1 2 4 1 4 3
               3 4 6 3 6 5)
      (when miter
        (let* ((mx (* 0.5 (+ ax bx))) (my (* 0.5 (+ ay by))) (square (+ (* mx mx) (* my my))))
          (vertex (- x (/ (* inner mx) square)) (- y (/ (* inner my) square)) 0.0 white white color)
          (corners 0 5 7 0 7 1))))))

(defun stroke-lines (path normals n sharp closed inner outer color)
  "Draw the lines between the N points of PATH. SHARP is how many of the corners are sharp: there
each line ends straight across, and others share an end."
  (declare (type f32-vector path normals) (type index n) (type fixnum sharp) (type single-float inner outer) (type color color))
  (let ((white +white-spot+) (clear (logandc2 color 255)) (at 0))
    (declare (type index at))
    (with-geometry ((* 4 (+ n sharp)) (* 18 (if closed n (1- n))))
      (macrolet ((across (dx dy &optional (ex dx) (ey dy)) ; four points, and AT is the first: two each way
                   `(progn (vertex (+ x (* outer ,dx)) (+ y (* outer ,dy)) 0.0 white white clear)
                           (vertex (+ x (* inner ,dx)) (+ y (* inner ,dy)) 0.0 white white color)
                           (vertex (- x (* inner ,ex)) (- y (* inner ,ey)) 0.0 white white color)
                           (vertex (- x (* outer ,ex)) (- y (* outer ,ey)) 0.0 white white clear)))
                 (join (a b)
                   `(dotimes (k 3)
                      (corners (+ ,a k) (+ ,b k) (+ ,b k 1) (+ ,a k) (+ ,b k 1) (+ ,a k 1)))))
        (dotimes (i n)
          (let ((x (aref path (* 2 i))) (y (aref path (1+ (* 2 i)))) (before (line-before i n closed)))
            (when (plusp i) (join (- at 4) at))
            (cond ((sharp-p normals before i)
                   ;; On the outside each line ends straight across. On the inside they end where they
                   ;; meet, if they do, so that neither lies on the other.
                   (multiple-value-bind (jx jy side) (inner-miter path normals before i n closed outer)
                     (let* ((ax (aref normals (* 2 before))) (ay (aref normals (1+ (* 2 before))))
                            (bx (aref normals (* 2 i))) (by (aref normals (1+ (* 2 i))))
                            (left (plusp side)) (right (minusp side)))
                       (across (if left jx ax) (if left jy ay) (if right jx ax) (if right jy ay))
                       (across (if left jx bx) (if left jy by) (if right jx bx) (if right jy by))))
                   (setf at (+ at 8)))
                  (t (multiple-value-bind (dx dy) (joint normals before i) (across dx dy))
                     (setf at (+ at 4))))))
        (when closed (join (- at 4) 0))))))

(defun stroke-path (color &key (thickness 1) closed)
  "Draw a line of COLOR along the path and start a new one. If CLOSED, the line
goes back to where it began. Corners are pointed, but very sharp ones are blunt."
  (with-f32 (thickness)
    (let* ((list *draw-list*) (path (draw-list-path list)) (n (draw-list-path-count list)) (fringe (fringe))
           ;; A line thinner than a pixel is a pixel wide and fainter.
           (color (if (< thickness fringe) (fade color (/ thickness fringe)) color))
           (inner (* 0.5 (max 0.0 (- thickness fringe)))) (outer (+ inner fringe)))
      (declare (type color color) (type f32-vector path) (type index n) (type single-float inner outer fringe))
      (when closed (setf n (closed-count path n)))
      (when (< n 3) (setf closed nil))  ; there and back again is the same line twice
      (when (and (>= n 2) (drawn-p color))
        (use-atlas)
        (let ((normals (path-normals list n closed)) (sharp 0))
          (declare (type f32-vector normals) (type fixnum sharp))
          (dotimes (i n)
            (let ((before (line-before i n closed)))
              (when (sharp-p normals before i)
                (incf sharp)
                (blunt-corner (aref path (* 2 i)) (aref path (1+ (* 2 i)))
                              (aref normals (* 2 before)) (aref normals (1+ (* 2 before)))
                              (aref normals (* 2 i)) (aref normals (1+ (* 2 i))) inner outer color
                              (/= 0.0 (nth-value 2 (inner-miter path normals before i n closed outer)))))))
          (stroke-lines path normals n sharp closed inner outer color)))
      (path-begin))))

(defun finish-path (color outline)
  "Fill the path, or if OUTLINE, a number, draw a line that thick around it."
  (if outline
      (stroke-path color :thickness outline :closed t)
      (fill-path color)))

;;; The shapes themselves.

(defun %quad (x0 y0 x1 y1 u0 v0 u1 v1 color)
  "Two triangles that cover the upright rectangle from X0, Y0 to X1, Y1."
  (declare (type single-float x0 y0 x1 y1 u0 v0 u1 v1) (type color color))
  (with-geometry (4 6)
    (vertex x0 y0 0.0 u0 v0 color) (vertex x1 y0 0.0 u1 v0 color)
    (vertex x1 y1 0.0 u1 v1 color) (vertex x0 y1 0.0 u0 v1 color)
    (corners 0 1 2 0 2 3)))

(defun draw-rounded (x y width height radius color outline)
  "Draw a rectangle whose corners all have the same RADIUS, or if OUTLINE, a line that
thick just inside its edge. A path would do the same, but which way is out is known
here at every point, which makes it many times quicker."
  (declare (type single-float x y width height radius) (type color color))
  (let* ((line (if outline (f32 outline) 0.0)) (inset (* 0.5 line)) (fringe (fringe))
         (radius (- (min radius (* 0.5 width) (* 0.5 height)) inset))
         (left (+ x inset radius)) (right (- (+ x width) inset radius))
         (top (+ y inset radius)) (bottom (- (+ y height) inset radius))
         ;; Points come in twos, one in COLOR and one that is clear, INNER and OUTER from
         ;; the edge, and a line has two more on its other side.
         (thin (if outline line (min width height))) ; and a shape thinner than a pixel has its points in its middle
         (inner (if outline (* 0.5 (max 0.0 (- line fringe))) (* -0.5 (min fringe thin)))) (outer (+ inner fringe))
         (color (if (< thin fringe) (fade color (/ thin fringe)) color)) (clear (logandc2 color 255))
         (steps (arc-steps radius 90.0)) (n (* 4 (1+ steps))) (each (if outline 4 2)) (white +white-spot+)
         (step (/ (* 0.5 +pi+) steps)) (turn-x (cos step)) (turn-y (sin step)))
    (declare (type single-float line inset fringe radius left right top bottom inner outer step turn-x turn-y thin)
             (type color color clear) (type (integer 1 100000) steps) (type (integer 8 1000000) n))
    (when (drawn-p color)
      (use-atlas)
      (with-geometry ((* each n) (if outline (* 18 n) (+ (* 3 (- n 2)) (* 6 n))))
        (dotimes (corner 4)
          (let* ((side-x (if (<= 1 corner 2) 1.0 -1.0)) (side-y (if (< corner 2) -1.0 1.0))
                 (cx (if (plusp side-x) right left)) (cy (if (plusp side-y) bottom top))
                 (dx (case corner (0 -1.0) (2 1.0) (t 0.0))) (dy (case corner (1 -1.0) (3 1.0) (t 0.0))))
            (declare (type single-float side-x side-y cx cy dx dy))
            (flet ((put (distance color)
                     (let ((r (+ radius distance)))
                       ;; Farther in than the middle of the arc, the corner is a sharp one.
                       (if (minusp r)
                           (vertex (+ cx (* r side-x)) (+ cy (* r side-y)) 0.0 white white color)
                           (vertex (+ cx (* r dx)) (+ cy (* r dy)) 0.0 white white color)))))
              (loop repeat (1+ steps)
                    do (put inner color)
                       (put outer clear)
                       (when outline
                         (put (- inner) color)
                         (put (- outer) clear))
                       (psetf dx (- (* dx turn-x) (* dy turn-y))
                              dy (+ (* dx turn-y) (* dy turn-x)))))))
        (unless outline
          (loop for i of-type index from 2 below n
                do (corners 0 (* 2 (1- i)) (* 2 i))))
        (dotimes (i n)
          (let ((a (* each i)) (b (if (= (1+ i) n) 0 (* each (1+ i)))))
            (corners a (1+ a) (1+ b) a (1+ b) b)
            (when outline
              (corners a (+ a 2) (+ b 2) a (+ b 2) b)
              (corners (+ a 2) (+ a 3) (+ b 3) (+ a 2) (+ b 3) (+ b 2)))))))
    nil))

(defun rounded-p (width height radius outline)
  "True if DRAW-ROUNDED can draw this."
  (let ((inset (if outline (/ outline 2) 0)))
    (and (realp radius) (< inset (min radius (/ width 2) (/ height 2))))))

(defun reserve-rectangle ()
  "Make room in the draw list, under what is drawn next, for a rectangle whose
place and colour are known only later, and return its mark. SET-RECTANGLE fills
it in."
  (use-atlas)
  (prog1 (vertex-count)
    (%quad 0.0 0.0 0.0 0.0 +white-spot+ +white-spot+ +white-spot+ +white-spot+ +blank+)))

(defun set-rectangle (mark x y width height color)
  "Put the rectangle of RESERVE-RECTANGLE there, in COLOR. It is not moved by
WITH-TRANSFORM, as what a user interface draws is not."
  (with-f32 (x y width height)
    (let ((floats (draw-list-floats *draw-list*)) (colors (draw-list-colors *draw-list*))
          (right (+ x width)) (bottom (+ y height)))
      (loop for i from mark
            for (px py) in (list (list x y) (list right y) (list right bottom) (list x bottom))
            do (setf (aref floats (* 5 i)) px
                     (aref floats (1+ (* 5 i))) py
                     (aref colors i) color)))))

(defun rectangle-around (function x y width height rotation origin)
  "Call FUNCTION with a left, top, width and height, so that what it draws there
is turned by ROTATION around ORIGIN, a point (x y) in the rectangle, which ends
up at X, Y."
  (destructuring-bind (ox oy) (or origin '(0 0))
    (if (zerop rotation)
        (funcall function (- x ox) (- y oy) width height)
        (with-transform (:x x :y y :rotation rotation)
          (funcall function (- ox) (- oy) width height)))))

(defun draw-pixel (x y color)
  "Fill the unit square at X, Y with COLOR."
  (draw-rectangle x y 1 1 color))

(defun draw-line (x1 y1 x2 y2 color &key (thickness 1))
  "Draw a straight line."
  (path-begin)
  (path-to x1 y1)
  (path-to x2 y2)
  (stroke-path color :thickness thickness))

(defun draw-lines (points color &key (thickness 1) closed)
  "Draw a line through POINTS, a sequence x1 y1 x2 y2 ... of numbers. If CLOSED,
it goes back to the first point."
  (path-begin)
  (etypecase points
    (list (loop for (x y) on points by #'cddr do (path-to x y)))
    (vector (loop for i from 0 below (1- (length points)) by 2
                  do (path-to (aref points i) (aref points (1+ i))))))
  (stroke-path color :thickness thickness :closed closed))

(defun draw-curve (x1 y1 cx1 cy1 cx2 cy2 x2 y2 color &key (thickness 1))
  "Draw a cubic Bezier curve from X1, Y1 to X2, Y2 with two control points."
  (path-begin)
  (path-to x1 y1)
  (path-curve cx1 cy1 cx2 cy2 x2 y2)
  (stroke-path color :thickness thickness))

(defun draw-rectangle (x y width height color &key (radius 0) outline (rotation 0) origin)
  "Draw a rectangle with its top left corner at X, Y.
RADIUS rounds the corners: a number, or a list of four, clockwise from the top
left. OUTLINE, a thickness, draws a line just inside the edge instead of
filling; one half as thick as the rectangle, or more, is all of it. ROTATION turns
the rectangle clockwise, in degrees, around ORIGIN, a point (x y) in the rectangle,
which is then what is placed at X, Y. A WIDTH or HEIGHT below zero goes left or up."
  (rectangle-around
   (lambda (x y width height)
     (with-f32 (x y width height)
       (when (minusp width) (setf x (+ x width) width (- width)))
       (when (minusp height) (setf y (+ y height) height (- height)))
       ;; A line just inside the edge that is half as thick as the rectangle is all of it.
       (when (and outline (>= (* 2 outline) (min width height))) (setf outline nil))
       (cond ((rounded-p width height radius outline)
              (draw-rounded x y width height (f32 radius) color outline))
             (outline
              (let ((inset (/ (f32 outline) 2)))
                (path-begin)
                (path-rectangle (+ x inset) (+ y inset) (- width (* 2 inset)) (- height (* 2 inset))
                                (cond ((listp radius) (mapcar (lambda (r) (max 0 (- r inset))) radius))
                                      ((plusp radius) (max 0 (- radius inset)))
                                      (t 0)))
                (stroke-path color :thickness outline :closed t)))
             ((and (eql radius 0) (zerop (aref (draw-list-transform *draw-list*) 1)))
              (use-atlas)
              (%quad x y (+ x width) (+ y height)
                     +white-spot+ +white-spot+ +white-spot+ +white-spot+ color))
             (t
              (path-begin)
              (path-rectangle x y width height radius)
              (fill-path color)))))
   x y width height rotation origin))

(defun draw-gradient (x y width height top-left top-right bottom-right bottom-left)
  "Fill a rectangle with a colour at each corner and blends between them."
  (with-f32 (x y width height)
    (use-atlas)
    (let ((white +white-spot+))
      (with-geometry (4 6)
        (vertex x y 0.0 white white top-left)
        (vertex (+ x width) y 0.0 white white top-right)
        (vertex (+ x width) (+ y height) 0.0 white white bottom-right)
        (vertex x (+ y height) 0.0 white white bottom-left)
        (corners 0 1 2 0 2 3)))))

(defun draw-circle (x y radius color &key outline (start 0) (end 360))
  "Draw a circle around X, Y, or the slice of it from START to END degrees,
clockwise from the direction of the x axis. OUTLINE, a thickness, draws a line
just inside the edge instead: a ring, or an arc."
  (with-f32 (x y radius start end)
    (let ((whole (>= (- end start) 360.0)) (outline (and outline (< outline radius) outline)))
      (path-begin)
      (cond ((and whole (rounded-p (* 2 radius) (* 2 radius) radius outline))
             (draw-rounded (- x radius) (- y radius) (* 2 radius) (* 2 radius) radius color outline))
            (outline
             (path-arc x y (max 0.0 (- radius (/ (f32 outline) 2))) start end)
             (stroke-path color :thickness outline :closed whole))
            (whole (path-arc x y radius start end) (fill-path color))
            (t
             ;; The triangles all start in the first point. From the middle,
             ;; they stay inside a slice of more than half the circle too.
             (path-to x y)
             (path-arc x y radius start end)
             (fill-path color))))))

(defun draw-ellipse (x y radius-x radius-y color &key outline)
  "Draw an ellipse around X, Y. OUTLINE is as for DRAW-CIRCLE."
  (with-f32 (x y radius-x radius-y)
    (let* ((outline (and outline (< outline (min radius-x radius-y)) outline))
           (inset (if outline (/ (f32 outline) 2) 0.0))
           (rx (- radius-x inset)) (ry (- radius-y inset)) (steps (arc-steps (max rx ry) 360.0)))
      (path-begin)
      (dotimes (i steps)
        (let ((angle (/ (* 2 +pi+ i) steps)))
          (path-to (+ x (* rx (cos angle))) (+ y (* ry (sin angle))))))
      (finish-path color outline))))

(defun draw-triangle (x1 y1 x2 y2 x3 y3 color &key outline)
  "Draw a triangle; its corners may come in either order. OUTLINE, a thickness,
draws a line along its edges instead of filling it."
  (path-begin)
  (path-to x1 y1)
  (path-to x2 y2)
  (path-to x3 y3)
  (finish-path color outline))

(defun draw-polygon (x y sides radius color &key (rotation 0) outline)
  "Draw a regular polygon around X, Y with its first corner at ROTATION degrees."
  (with-f32 (x y radius)
    (path-begin)
    (dotimes (i sides)
      (let ((angle (radians (+ rotation (/ (* 360.0 i) sides)))))
        (path-to (+ x (* radius (cos angle))) (+ y (* radius (sin angle))))))
    (finish-path color outline)))

(defun draw-image (image x y &key width height source (rotation 0) origin (tint +white+))
  "Draw IMAGE with its top left corner at X, Y.
WIDTH and HEIGHT are the size to draw it at; if only one is given, the shape is
kept. SOURCE, a list (x y width height), picks a part of the image, for sheets
of sprites; a negative width or height there mirrors it. ROTATION and ORIGIN
are as for DRAW-RECTANGLE. The colours are multiplied by TINT."
  (when (zerop (length (image-pixels image))) (return-from draw-image nil)) ; nothing of nothing
  (destructuring-bind (sx sy sw sh) (or source (list 0 0 (image-width image) (image-height image)))
    (let* ((natural-width (abs sw)) (natural-height (abs sh))
           (width (cond (width) (height (/ (* natural-width height) (max 1 natural-height))) (t natural-width)))
           (height (or height (/ (* natural-height width) (max 1 natural-width)))))
      (use-image *draw-list* image)
      (rectangle-around
       (lambda (x y width height)
         (with-f32 (x y width height sx sy sw sh)
           (let ((u0 (if (minusp sw) (- sx sw) sx)) (u1 (if (minusp sw) sx (+ sx sw)))
                 (v0 (if (minusp sh) (- sy sh) sy)) (v1 (if (minusp sh) sy (+ sy sh))))
             (%quad x y (+ x width) (+ y height) u0 v0 u1 v1 tint))))
       x y width height rotation origin)
      nil)))
