(in-package #:raclette)

;;; Points in space, and the 4x4 matrices that move them. A matrix is a
;;; vector of 16 single floats in column-major order, as OpenGL reads it.

(defstruct (vec3 (:constructor %vec3 (x y z)) (:copier nil))
  "A point or direction in space."
  (x 0.0 :type f32 :read-only t)
  (y 0.0 :type f32 :read-only t)
  (z 0.0 :type f32 :read-only t))

(document vec3-x "How far to the right the vec3 is."
          vec3-y "How far up the vec3 is."
          vec3-z "How far towards one the vec3 is.")

(defmethod print-object ((v vec3) stream)
  (print-unreadable-object (v stream :type t)
    (format stream "~F ~F ~F" (vec3-x v) (vec3-y v) (vec3-z v))))

(defmethod make-load-form ((v vec3) &optional environment)
  (make-load-form-saving-slots v :environment environment))

(declaim (inline vec3))
(defun vec3 (x y z)
  "The point or direction X, Y, Z. A vec3 never changes."
  (%vec3 (f32 x) (f32 y) (f32 z)))

(defun v+ (&rest vectors)
  "The sum of VECTORS."
  (reduce (lambda (a b) (%vec3 (+ (vec3-x a) (vec3-x b)) (+ (vec3-y a) (vec3-y b)) (+ (vec3-z a) (vec3-z b))))
          vectors :initial-value (%vec3 0.0 0.0 0.0)))

(defun v- (a &optional b)
  "A minus B, or A turned around if there is no B."
  (if b
      (%vec3 (- (vec3-x a) (vec3-x b)) (- (vec3-y a) (vec3-y b)) (- (vec3-z a) (vec3-z b)))
      (%vec3 (- (vec3-x a)) (- (vec3-y a)) (- (vec3-z a)))))

(defun v* (v factor)
  "V with every component multiplied by FACTOR."
  (with-f32 (factor)
    (%vec3 (* factor (vec3-x v)) (* factor (vec3-y v)) (* factor (vec3-z v)))))

(defun v-dot (a b)
  "The dot product of A and B."
  (+ (* (vec3-x a) (vec3-x b)) (* (vec3-y a) (vec3-y b)) (* (vec3-z a) (vec3-z b))))

(defun v-cross (a b)
  "The cross product of A and B: a direction at right angles to both."
  (%vec3 (- (* (vec3-y a) (vec3-z b)) (* (vec3-z a) (vec3-y b)))
         (- (* (vec3-z a) (vec3-x b)) (* (vec3-x a) (vec3-z b)))
         (- (* (vec3-x a) (vec3-y b)) (* (vec3-y a) (vec3-x b)))))

(defun v-length (v)
  "The length of V."
  (sqrt (the (single-float 0.0) (v-dot v v))))

(defun v-normalize (v)
  "V scaled to length 1; a V of length 0 is returned as it is."
  (let ((length (v-length v)))
    (if (zerop length) v (v* v (/ length)))))

(defun v-lerp (a b amount)
  "The point AMOUNT (0 to 1) of the way from A to B."
  (v+ a (v* (v- b a) amount)))

;;; Matrices.

(deftype mat4 () '(simple-array single-float (16)))

(defun mat4 (&rest rows)
  "A matrix from its sixteen elements, written row by row."
  (let ((m (make-f32-vector 16)))
    (loop for element in rows
          for i from 0
          do (multiple-value-bind (row column) (floor i 4)
               (setf (aref m (+ row (* 4 column))) (f32 element))))
    m))

(defun mat4-identity ()
  "The matrix that moves nothing."
  (mat4 1 0 0 0  0 1 0 0  0 0 1 0  0 0 0 1))

(defun mat4* (a b)
  "The matrix that does B, then A."
  (declare (type mat4 a b))
  (let ((m (make-f32-vector 16)))
    (dotimes (column 4 m)
      (dotimes (row 4)
        (setf (aref m (+ row (* 4 column)))
              (loop for k of-type fixnum below 4
                    sum (* (aref a (+ row (* 4 k))) (aref b (+ k (* 4 column))))
                      of-type single-float))))))

(defun mat4-translate (x y z)
  "The matrix that moves by X, Y, Z."
  (mat4 1 0 0 x  0 1 0 y  0 0 1 z  0 0 0 1))

(defun mat4-scale (x y z)
  "The matrix that scales by X, Y, Z."
  (mat4 x 0 0 0  0 y 0 0  0 0 z 0  0 0 0 1))

(defun mat4-rotate (degrees axis)
  "The matrix that turns DEGREES around the direction AXIS."
  (let* ((axis (v-normalize axis)) (x (vec3-x axis)) (y (vec3-y axis)) (z (vec3-z axis))
         (s (sin (radians degrees))) (c (cos (radians degrees))) (d (- 1.0 c)))
    (mat4 (+ c (* x x d)) (- (* x y d) (* z s)) (+ (* x z d) (* y s)) 0
          (+ (* x y d) (* z s)) (+ c (* y y d)) (- (* y z d) (* x s)) 0
          (- (* x z d) (* y s)) (+ (* y z d) (* x s)) (+ c (* z z d)) 0
          0 0 0 1)))

(defun mat4-orthographic (left right bottom top near far)
  "The projection of a box in space to the screen, without perspective."
  (with-f32 (left right bottom top near far)
    (mat4 (/ 2 (- right left)) 0 0 (- (/ (+ right left) (- right left)))
          0 (/ 2 (- top bottom)) 0 (- (/ (+ top bottom) (- top bottom)))
          0 0 (/ -2 (- far near)) (- (/ (+ far near) (- far near)))
          0 0 0 1)))

(defun mat4-perspective (degrees aspect near far)
  "The perspective projection with a vertical field of view of DEGREES."
  (with-f32 (aspect near far)
    (let ((f (/ (tan (/ (radians degrees) 2)))))
      (mat4 (/ f aspect) 0 0 0
            0 f 0 0
            0 0 (/ (+ far near) (- near far)) (/ (* 2 far near) (- near far))
            0 0 -1 0))))

(defun mat4-look-at (eye target up)
  "The view from EYE towards TARGET, with UP upwards. Straight along UP, it is as if one had bowed down, or back."
  (let* ((back (v-normalize (v- eye target)))
         (side (v-cross up back))
         ;; Looking straight up or down, UP does not say which way is to the right.
         (side (if (< (v-length side) (* 1e-6 (v-length up)))
                   (v-cross (if (> (abs (vec3-z back)) 0.9) (vec3 0 1 0) (vec3 0 0 -1)) back)
                   side))
         (right (v-normalize side))
         (up (v-cross back right)))
    (mat4 (vec3-x right) (vec3-y right) (vec3-z right) (- (v-dot right eye))
          (vec3-x up) (vec3-y up) (vec3-z up) (- (v-dot up eye))
          (vec3-x back) (vec3-y back) (vec3-z back) (- (v-dot back eye))
          0 0 0 1)))

(declaim (inline %transform))
(defun %transform (m x y z)
  "The four coordinates M moves X, Y, Z to, as values."
  (declare (type mat4 m) (type single-float x y z))
  (macrolet ((row (r)
               (flet ((m (i) `(the single-float (aref m ,i))))
                 `(+ (* ,(m r) x) (* ,(m (+ r 4)) y) (* ,(m (+ r 8)) z) ,(m (+ r 12))))))
    (values (row 0) (row 1) (row 2) (row 3))))

(defun transform-point (matrix point)
  "The point MATRIX moves the vec3 POINT to, divided by its w."
  (multiple-value-bind (x y z w) (%transform matrix (vec3-x point) (vec3-y point) (vec3-z point))
    (if (or (= w 1.0) (zerop w))
        (%vec3 x y z)
        (%vec3 (/ x w) (/ y w) (/ z w)))))

(defun mat4-invert (matrix)
  "The matrix that undoes MATRIX. Signals DIVISION-BY-ZERO if none does. A matrix whose rows depend on
each other only until they are rounded to single floats has one, of very large numbers."
  ;; Gauss-Jordan elimination on the matrix with the identity beside it. SIZE has, for each number on the
  ;; left, the sum of what it was made of without signs: a number much smaller than that is only what
  ;; rounding left of nothing.
  (let ((a (make-array '(4 8) :initial-element 0d0)) (size (make-array '(4 4) :initial-element 0d0)))
    (dotimes (row 4)
      (setf (aref a row (+ 4 row)) 1d0)
      (dotimes (column 4)
        (setf (aref a row column) (float (aref matrix (+ row (* 4 column))) 1d0)
              (aref size row column) (abs (aref a row column)))))
    (dotimes (k 4)
      (let ((pivot (loop with best = k
                         for row from k below 4
                         when (> (abs (aref a row k)) (abs (aref a best k))) do (setf best row)
                         finally (return best))))
        (when (<= (abs (aref a pivot k)) (* 1d-9 (aref size pivot k)))
          (error 'division-by-zero :operation 'mat4-invert :operands (list matrix)))
        (dotimes (column 8)
          (rotatef (aref a k column) (aref a pivot column)))
        (dotimes (column 4)
          (rotatef (aref size k column) (aref size pivot column)))
        (let ((scale (/ (aref a k k))))
          (dotimes (column 8)
            (setf (aref a k column) (* scale (aref a k column))))
          (dotimes (column 4)
            (setf (aref size k column) (* (abs scale) (aref size k column)))))
        (dotimes (row 4)
          (unless (= row k)
            (let ((factor (aref a row k)))
              (dotimes (column 8)
                (decf (aref a row column) (* factor (aref a k column))))
              (dotimes (column 4)
                (incf (aref size row column) (* (abs factor) (aref size k column)))))))))
    (let ((m (make-f32-vector 16)))
      (dotimes (row 4 m)
        (dotimes (column 4)
          (setf (aref m (+ row (* 4 column))) (f32 (aref a row (+ 4 column)))))))))

;;; Overlap tests in the plane.

(defun point-in-rectangle-p (px py x y width height)
  "True if the point PX, PY is in the rectangle."
  (and (<= x px) (< px (+ x width)) (<= y py) (< py (+ y height))))

(defun point-in-circle-p (px py x y radius)
  "True if the point PX, PY is in the circle around X, Y."
  (<= (+ (expt (- px x) 2) (expt (- py y) 2)) (expt radius 2)))

(defun point-in-triangle-p (px py x1 y1 x2 y2 x3 y3)
  "True if the point PX, PY is in the triangle, whichever way round it goes."
  (flet ((side (ax ay bx by) (- (* (- bx ax) (- py ay)) (* (- by ay) (- px ax)))))
    (let ((a (side x1 y1 x2 y2)) (b (side x2 y2 x3 y3)) (c (side x3 y3 x1 y1)))
      (or (and (>= a 0) (>= b 0) (>= c 0))
          (and (<= a 0) (<= b 0) (<= c 0))))))

(defun rectangles-overlap-p (x1 y1 width1 height1 x2 y2 width2 height2)
  "True if the two rectangles share any area."
  (and (< x1 (+ x2 width2)) (< x2 (+ x1 width1))
       (< y1 (+ y2 height2)) (< y2 (+ y1 height1))))

(defun rectangle-intersection (x1 y1 width1 height1 x2 y2 width2 height2)
  "The rectangle both rectangles cover, as four values, or nil if there is none."
  (when (rectangles-overlap-p x1 y1 width1 height1 x2 y2 width2 height2)
    (let ((x (max x1 x2)) (y (max y1 y2)))
      (values x y
              (- (min (+ x1 width1) (+ x2 width2)) x)
              (- (min (+ y1 height1) (+ y2 height2)) y)))))

(defun circles-overlap-p (x1 y1 radius1 x2 y2 radius2)
  "True if the two circles touch or overlap."
  (point-in-circle-p x1 y1 x2 y2 (+ radius1 radius2)))

(defun circle-overlaps-rectangle-p (cx cy radius x y width height)
  "True if the circle around CX, CY touches or overlaps the rectangle."
  (point-in-circle-p (clamp cx x (+ x width)) (clamp cy y (+ y height)) cx cy radius))

(defun segment-intersection (ax ay bx by cx cy dx dy)
  "Where the line from A to B crosses the line from C to D: its x and y as
values, or nil if the two do not meet. Of two that lie on each other, it is the
first point of A to B that is on both."
  (with-f32 (ax ay bx by cx cy dx dy)
    (let ((cross (- (* (- bx ax) (- dy cy)) (* (- by ay) (- dx cx)))))
      (if (zerop cross)
          (shared-point ax ay bx by cx cy dx dy)
          (let ((s (/ (- (* (- cx ax) (- dy cy)) (* (- cy ay) (- dx cx))) cross))
                (u (/ (- (* (- cx ax) (- by ay)) (* (- cy ay) (- bx ax))) cross)))
            (when (and (<= 0 s 1) (<= 0 u 1))
              (values (+ ax (* s (- bx ax))) (+ ay (* s (- by ay))))))))))

(defun shared-point (ax ay bx by cx cy dx dy)
  "The first point of A to B that is on C to D too, for two lines that go the same way; or nil."
  (let ((length (+ (expt (- bx ax) 2) (expt (- by ay) 2))))
    (flet ((along (x y) (/ (+ (* (- x ax) (- bx ax)) (* (- y ay) (- by ay))) length))
           (beside-p (x y) (not (zerop (- (* (- x ax) (- by ay)) (* (- y ay) (- bx ax)))))))
      (cond ((zerop length)
             ;; A to B is a point. It is on C to D, or it is C, which is D.
             (if (and (= cx dx) (= cy dy))
                 (when (and (= ax cx) (= ay cy)) (values ax ay))
                 (when (shared-point cx cy dx dy ax ay bx by) (values ax ay))))
            ((or (beside-p cx cy) (beside-p dx dy)) nil)
            (t (let ((first (max 0.0 (min (along cx cy) (along dx dy)))) (last (min 1.0 (max (along cx cy) (along dx dy)))))
                 (when (<= first last)
                   (values (+ ax (* first (- bx ax))) (+ ay (* first (- by ay)))))))))))
