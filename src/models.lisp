(in-package #:raclette)

;;; Drawing in space. A camera is a projection in the draw list's state; between
;;; WITH-CAMERA-3D and its end, the functions here add triangles and lines
;;; that are seen from it, and nearer things hide farther ones.

(defstruct (camera (:constructor make-camera
                       (&key (position (vec3 10 10 10)) (target (vec3 0 0 0)) (up (vec3 0 1 0))
                             (view 45.0) (near 0.05) (far 1000.0) orthographic)))
  "An eye at POSITION that looks at TARGET, with UP upwards. VIEW is how many
degrees it sees from top to bottom, or if ORTHOGRAPHIC, how many units."
  (position nil :type vec3) (target nil :type vec3) (up nil :type vec3)
  (view 45.0 :type real) (near 0.05 :type real) (far 1000.0 :type real)
  (orthographic nil :type boolean))

(document make-camera "A camera at POSITION that looks at TARGET, with UP upwards. VIEW is how many
degrees it sees from top to bottom, or if ORTHOGRAPHIC, how many units. What is
nearer than NEAR or farther than FAR is not drawn."
          camera-position "Where the camera is, a vec3. Setf-able."
          camera-target "What the camera looks at, a vec3. Setf-able."
          camera-up "The direction that is up for the camera, a vec3. Setf-able."
          camera-view "How many degrees the camera sees from top to bottom, or units if it is orthographic. Setf-able.")

(defun target-size ()
  "The size of what is being drawn on, a canvas or the window, as values."
  (let ((canvas (state-canvas (draw-list-state *draw-list*))))
    (if canvas
        (values (image-width canvas) (image-height canvas))
        (values (window-width) (window-height)))))

(defun camera-matrix (camera)
  "The matrix from space to what is being drawn on, as CAMERA sees it."
  (let ((view (camera-view camera)) (near (camera-near camera)) (far (camera-far camera))
        (aspect (multiple-value-bind (width height) (target-size) (/ (f32 width) (max 1 height)))))
    (mat4* (if (camera-orthographic camera)
               (let ((top (/ view 2)))
                 (mat4-orthographic (- (* top aspect)) (* top aspect) (- top) top near far))
               (mat4-perspective view aspect near far))
           (mat4-look-at (camera-position camera) (camera-target camera) (camera-up camera)))))

(defvar *light* nil
  "The direction light comes from in space, a vec3, or nil for no shading.")

(defun call-with-camera-3d (function camera light)
  (let ((*light* (and light (v-normalize light))))
    (with-state (:projection (camera-matrix camera))
      (funcall function))))

(defmacro with-camera-3d ((camera &key light) &body body)
  "Draw BODY in space, as CAMERA sees it. LIGHT, a vec3 that points to where
light comes from, shades the sides of what is drawn; without it all sides have
their full colour. In here y goes up; WITH-MATRIX moves what is drawn."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-camera-3d #'body ,camera ,light)))

(defun shade (color normal)
  "COLOR as *LIGHT* falls on a side that faces NORMAL."
  (if *light*
      (let* ((list *draw-list*) (m (draw-list-transform list))
             (normal (if (draw-list-transformed list)
                         ;; Good for turning and even scaling.
                         (v- (transform-point m normal) (transform-point m (vec3 0 0 0)))
                         normal))
             (amount (+ 0.35 (* 0.65 (max 0.0 (v-dot (v-normalize normal) *light*))))))
        (flet ((channel (c) (round (* c amount))))
          (rgba (channel (red color)) (channel (green color)) (channel (blue color)) (alpha color))))
      color))

(defun draw-line-3d (from to color)
  "Draw a line one pixel wide between two points in space."
  (use-atlas)
  (with-state (:lines t)
    (with-geometry (2 2)
      (vertex (vec3-x from) (vec3-y from) (vec3-z from) +white-spot+ +white-spot+ color)
      (vertex (vec3-x to) (vec3-y to) (vec3-z to) +white-spot+ +white-spot+ color)
      (corners 0 1))))

(defun draw-side (color normal &rest points)
  "Fill the flat, convex side with the corners POINTS, facing NORMAL."
  (let ((color (shade color normal)) (n (length points)))
    (use-atlas)
    (with-geometry (n (* 3 (- n 2)))
      (dolist (p points)
        (vertex (vec3-x p) (vec3-y p) (vec3-z p) +white-spot+ +white-spot+ color))
      (loop for i from 2 below n do (corners 0 (1- i) i)))))

(defun draw-triangle-3d (a b c color)
  "Fill the triangle between three points in space."
  (draw-side color (v-cross (v- b a) (v- c a)) a b c))

(defun draw-grid (slices spacing &key (color #xB4B4B4FF) (axis-color #x808080FF))
  "Draw a square grid on the floor, y = 0, around the middle of space, with
SLICES squares of SPACING along each side."
  (let ((half (* 0.5 slices spacing)))
    (use-atlas)
    (with-state (:lines t)
      (flet ((line (x0 z0 x1 z1 color)
               (with-f32 (x0 z0 x1 z1)
                 (with-geometry (2 2)
                   (vertex x0 0.0 z0 +white-spot+ +white-spot+ color)
                   (vertex x1 0.0 z1 +white-spot+ +white-spot+ color)
                   (corners 0 1)))))
        (dotimes (i (1+ slices))
          (let* ((at (- (* i spacing) half)) (color (if (zerop at) axis-color color)))
            (line at (- half) at half color)
            (line (- half) at half at color)))))))

(defun draw-plane (center width depth color)
  "Fill a rectangle on the floor around the point CENTER."
  (let ((x (/ width 2)) (z (/ depth 2)))
    (flet ((at (dx dz) (v+ center (vec3 dx 0 dz))))
      (draw-side color (vec3 0 1 0) (at (- x) (- z)) (at (- x) z) (at x z) (at x (- z))))))

(defun draw-cube (center width height depth color &key outline)
  "Draw a box around the point CENTER. If OUTLINE, draw only its edges."
  (let ((x (/ width 2)) (y (/ height 2)) (z (/ depth 2)))
    (flet ((at (i)
             (v+ center (vec3 (if (logbitp 0 i) x (- x)) (if (logbitp 1 i) y (- y)) (if (logbitp 2 i) z (- z))))))
      (if outline
          (loop for i below 8
                do (loop for bit in '(1 2 4)
                         unless (logtest bit i) do (draw-line-3d (at i) (at (logior i bit)) color)))
          (loop for (nx ny nz a b c d) in '((0 0 1 4 5 7 6) (0 0 -1 1 0 2 3) (1 0 0 5 1 3 7)
                                            (-1 0 0 0 4 6 2) (0 1 0 6 7 3 2) (0 -1 0 0 1 5 4))
                do (draw-side color (vec3 nx ny nz) (at a) (at b) (at c) (at d)))))))

(defun draw-surface (function columns rows color)
  "Draw a surface of COLUMNS by ROWS squares. FUNCTION gets two numbers from 0
to 1, across and down, and returns a point and the direction it faces."
  (use-atlas)
  (with-geometry ((* (1+ columns) (1+ rows)) (* 6 columns rows))
    (dotimes (row (1+ rows))
      (dotimes (column (1+ columns))
        (multiple-value-bind (p normal) (funcall function (/ (f32 column) columns) (/ (f32 row) rows))
          (vertex (vec3-x p) (vec3-y p) (vec3-z p) +white-spot+ +white-spot+ (shade color normal)))))
    (dotimes (row rows)
      (dotimes (column columns)
        (let ((i (+ column (* row (1+ columns)))) (w (1+ columns)))
          (corners i (+ i 1) (+ i w 1) i (+ i w 1) (+ i w)))))))

(defun draw-sphere (center radius color &key (rings 16) (slices 24))
  "Draw a ball around the point CENTER, made of RINGS by SLICES squares: at least 2 by 3."
  (draw-surface (lambda (u v)
                  (let* ((a (* 2 +pi+ u)) (b (* +pi+ v))
                         (n (vec3 (* (sin b) (cos a)) (cos b) (* (sin b) (sin a)))))
                    (values (v+ center (v* n radius)) n)))
                (max 3 (round slices)) (max 2 (round rings)) color))

(defun draw-cylinder (base top-radius bottom-radius height color &key (slices 24))
  "Draw a cylinder, or with a TOP-RADIUS of 0 a cone, that stands on the point BASE. It has SLICES sides, at least 3."
  (let ((slope (/ (- bottom-radius top-radius) (max height 1e-6))) (slices (max 3 (round slices))))
    (flet ((ring (angle radius y)
             (v+ base (vec3 (* radius (cos angle)) y (* radius (sin angle))))))
      (draw-surface (lambda (u v)
                      (let ((a (* 2 +pi+ u)))
                        (values (ring a (lerp top-radius bottom-radius v) (* height (- 1 v)))
                                (vec3 (cos a) slope (sin a)))))
                    slices 1 color)
      (loop for (radius y normal) in `((,top-radius ,height 1) (,bottom-radius 0 -1))
            when (plusp radius)
              do (apply #'draw-side color (vec3 0 normal 0)
                        (loop for i below slices collect (ring (/ (* 2 +pi+ i) slices) radius y)))))))

;;; Meshes.

(defstruct (mesh (:constructor %make-mesh))
  "A shape in space made of triangles. POINTS and NORMALS hold vec3s, COORDINATES
places in an image from 0 to 1 (u v); each three elements of TRIANGLES are
numbers of points."
  (points #() :type simple-vector)
  (normals #() :type simple-vector)
  (coordinates #() :type simple-vector)
  (triangles #() :type simple-vector))

(defun make-mesh (points triangles &key normals coordinates)
  "A mesh with the vec3s POINTS and, for each triangle, three indices in
TRIANGLES. NORMALS, one vec3 for each point, are worked out if not given."
  (let ((points (coerce points 'simple-vector)) (triangles (coerce triangles 'simple-vector)))
    (%make-mesh :points points :triangles triangles
                :coordinates (coerce coordinates 'simple-vector)
                :normals (if normals (coerce normals 'simple-vector) (smooth-normals points triangles)))))

(defun smooth-normals (points triangles)
  "For each point, the mean direction of the triangles that meet there."
  (let ((sums (make-array (length points) :initial-element (vec3 0 0 0))))
    (loop for i from 0 below (length triangles) by 3
          do (let* ((corners (loop for k below 3 collect (aref triangles (+ i k))))
                    (n (destructuring-bind (a b c) (mapcar (lambda (k) (aref points k)) corners)
                         (v-cross (v- b a) (v- c a)))))
               (dolist (k corners) (setf (aref sums k) (v+ (aref sums k) n)))))
    (map 'simple-vector #'v-normalize sums)))

(defun draw-mesh (mesh color &key image)
  "Draw MESH in COLOR, or with IMAGE on it, tinted by COLOR."
  (let ((points (mesh-points mesh)) (normals (mesh-normals mesh)) (triangles (mesh-triangles mesh))
        (coordinates (mesh-coordinates mesh)))
    (if image (use-image *draw-list* image) (use-atlas))
    (with-geometry ((length points) (length triangles))
      (dotimes (i (length points))
        (let ((p (aref points i)) (u +white-spot+) (v +white-spot+))
          ;; A mesh that does not say where in an image its points are has the first pixel of it all over.
          (when image
            (destructuring-bind (s r) (if (< i (length coordinates)) (aref coordinates i) '(0 0))
              (setf u (* (f32 s) (image-width image)) v (* (f32 r) (image-height image)))))
          (vertex (vec3-x p) (vec3-y p) (vec3-z p) u v (shade color (aref normals i)))))
      (loop for i across triangles do (corners i)))))

(defun split-words (line)
  (loop with start = 0
        for from = (position-if-not (lambda (c) (member c '(#\Space #\Tab #\Return))) line :start start)
        while from
        collect (subseq line from (setf start (or (position-if (lambda (c) (member c '(#\Space #\Tab #\Return)))
                                                               line :start from)
                                                  (length line))))))

(defun parse-number (string)
  "The real number written in STRING, without the dangers of READ."
  (let* ((exponent-at (position-if (lambda (c) (char-equal c #\e)) string))
         (exponent (if exponent-at (parse-integer string :start (1+ exponent-at)) 0))
         (mantissa (subseq string 0 exponent-at)) (point (position #\. mantissa))
         ;; No float is so large or so small, and a whole number of a million digits takes minutes to make.
         (exponent (if (<= -400 exponent 400) exponent (error "~S is not a number that can be kept." string)))
         (negative (and (plusp (length mantissa)) (char= #\- (char mantissa 0))))
         (whole (string-left-trim "+-" (subseq mantissa 0 point)))
         (part (if point (subseq mantissa (1+ point)) ""))
         (value (* (+ (if (string= whole "") 0 (parse-integer whole))
                      (if (string= part "") 0 (/ (parse-integer part) (expt 10 (length part)))))
                   (expt 10 exponent))))
    (if negative (- value) value)))

(defun load-mesh (path)
  "The mesh in the Wavefront file PATH (.obj). Materials are not read."
  (let ((points (make-array 0 :adjustable t :fill-pointer t)) (normals (make-array 0 :adjustable t :fill-pointer t))
        (coordinates (make-array 0 :adjustable t :fill-pointer t)) (triangles '())
        (corners (make-hash-table :test #'equal)) (order '()))
    (labels ((numbers (words) (mapcar #'parse-number words))
             ;; A number below zero counts back from what has been read so far, so it is looked up at once.
             (index (word vector)
               (unless (string= word "")
                 (let ((i (parse-integer word))) (if (minusp i) (+ (length vector) i) (1- i)))))
             (parts (word)
               (let* ((a (position #\/ word)) (b (and a (position #\/ word :start (1+ a)))))
                 (list (index (subseq word 0 a) points) (index (if a (subseq word (1+ a) b) "") coordinates)
                       (index (if b (subseq word (1+ b)) "") normals))))
             (corner (word)
               (let ((key (parts word)))
                 (or (gethash key corners)
                     (progn (push key order) (setf (gethash key corners) (hash-table-count corners)))))))
      (with-open-file (in (file-path path))
        (loop for line = (read-line in nil)
              while line
              do (destructuring-bind (&optional kind &rest words) (split-words line)
                   (cond ((equal kind "v") (vector-push-extend (apply #'vec3 (subseq (numbers words) 0 3)) points))
                         ((equal kind "vn") (vector-push-extend (apply #'vec3 (numbers words)) normals))
                         ((equal kind "vt")
                          (destructuring-bind (u &optional (v 0) w) (numbers words)
                            (declare (ignore w))
                            (vector-push-extend (list u (- 1 v)) coordinates)))
                         ((equal kind "f")
                          (let ((corners (mapcar #'corner words)))
                            (loop for (b c) on (rest corners)
                                  while c do (setf triangles (list* c b (first corners) triangles)))))))))
      (let ((order (nreverse order)))
        (make-mesh (loop for (p) in order collect (aref points p))
                   (nreverse triangles)
                   :coordinates (when (plusp (length coordinates))
                                  (loop for (nil c) in order collect (if c (aref coordinates c) '(0 0))))
                   :normals (when (and (plusp (length normals)) (every #'third order))
                              (loop for (nil nil n) in order collect (aref normals n))))))))

;;; Between the screen and space.

(defun space-to-screen (point camera)
  "Where CAMERA sees the vec3 POINT: x and y in the window, or nil if it is behind."
  (multiple-value-bind (width height) (target-size)
    (multiple-value-bind (x y z w) (%transform (camera-matrix camera) (vec3-x point) (vec3-y point) (vec3-z point))
      (declare (ignore z))
      (when (plusp w)
        (values (* 0.5 width (+ 1 (/ x w))) (* 0.5 height (- 1 (/ y w))))))))

(defun screen-ray (x y camera)
  "The line into space from the point X, Y of the window: where it starts and
its direction, two vec3s, as values. Give it the mouse to find what is pointed at."
  (multiple-value-bind (width height) (target-size)
    (let ((inverse (mat4-invert (camera-matrix camera)))
          (nx (- (/ (* 2.0 x) width) 1)) (ny (- 1 (/ (* 2.0 y) height))))
      (let ((near (transform-point inverse (vec3 nx ny -1))) (far (transform-point inverse (vec3 nx ny 1))))
        (values near (v-normalize (v- far near)))))))

(defun ray-hits-sphere (origin direction center radius)
  "How far along the ray it meets the ball, in lengths of DIRECTION, or nil."
  (let* ((to (v- center origin)) (square (v-dot direction direction)))
    (when (plusp square)
      (let* ((along (/ (v-dot to direction) square))
             (root (/ (- (* radius radius) (- (v-dot to to) (* along along square))) square)))
        (when (>= root 0)
          (let ((near (- along (sqrt root))) (far (+ along (sqrt root))))
            (cond ((>= near 0) near) ((>= far 0) far))))))))

(defun ray-hits-cube (origin direction center width height depth)
  "How far along the ray it meets the box, in lengths of DIRECTION, or nil."
  (let ((near 0.0) (far 1e30))
    (loop for (o d c size) in `((,(vec3-x origin) ,(vec3-x direction) ,(vec3-x center) ,width)
                                (,(vec3-y origin) ,(vec3-y direction) ,(vec3-y center) ,height)
                                (,(vec3-z origin) ,(vec3-z direction) ,(vec3-z center) ,depth))
          do (let ((low (- c (/ size 2.0))) (high (+ c (/ size 2.0))))
               (if (< (abs d) 1e-9)
                   (unless (<= low o high) (return-from ray-hits-cube nil))
                   (let ((a (/ (- low o) d)) (b (/ (- high o) d)))
                     (setf near (max near (min a b)) far (min far (max a b)))))))
    (when (<= near far) near)))

(defun orbit-camera (camera &key (turn 0) (tilt 0) (zoom 1))
  "Move CAMERA around its target: TURN degrees to the side, TILT degrees up,
and ZOOM times as far away, but never all the way to it. Returns CAMERA."
  (let* ((offset (v- (camera-position camera) (camera-target camera))) (distance (max 1e-4 (v-length offset)))
         (yaw (+ (atan (vec3-x offset) (vec3-z offset)) (radians turn)))
         (pitch (clamp (+ (asin (clamp (/ (vec3-y offset) distance) -1.0 1.0)) (radians tilt)) -1.55 1.55))
         (distance (max 1e-4 (* distance (f32 zoom)))))
    (setf (camera-position camera)
          (v+ (camera-target camera)
              (vec3 (* distance (cos pitch) (sin yaw)) (* distance (sin pitch)) (* distance (cos pitch) (cos yaw)))))
    camera))
