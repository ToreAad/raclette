(in-package #:raclette)

;;; The renderer in Lisp: a draw list to pixels, with no graphics card, no
;;; display and no library. The tests look at the pixels it draws, tests/gl.lisp
;;; compares its pictures with those of the graphics card, and the pictures in
;;; the documentation are drawn by it. It is written to agree with the graphics
;;; card and to be read; it is quick enough for a still picture, not for a game.

(deftype corner ()
  "A corner of a triangle: x y z w, u v, red green blue alpha."
  '(simple-array single-float (10)))

(defun load-corner (corner list index matrix)
  "Put the vertex at INDEX of LIST in CORNER, moved by MATRIX if there is one."
  (declare (type corner corner) (type draw-list list) (type fixnum index))
  (let* ((floats (draw-list-floats list)) (at (* 5 index)) (color (aref (draw-list-colors list) index))
         (x (aref floats at)) (y (aref floats (+ at 1))) (z (aref floats (+ at 2))) (w 1.0))
    (declare (type fixnum at))
    (when matrix (setf (values x y z w) (%transform matrix x y z)))
    (setf (aref corner 0) x (aref corner 1) y (aref corner 2) z (aref corner 3) w
          (aref corner 4) (aref floats (+ at 3)) (aref corner 5) (aref floats (+ at 4))
          (aref corner 6) (f32 (red color)) (aref corner 7) (f32 (green color))
          (aref corner 8) (f32 (blue color)) (aref corner 9) (f32 (alpha color)))
    corner))

(defun make-corner () (make-f32-vector 10))

(defun clip-near (corners)
  "The polygon CORNERS, a list, without what is behind the eye."
  (flet ((depth (c) (+ (aref c 2) (aref c 3) -1e-5)))
    (if (every (lambda (c) (plusp (depth c))) corners)
        corners
        (loop for (a next) on corners
              for b = (or next (first corners))
              for da = (depth a) for db = (depth b)
              when (plusp da) collect a
              when (and b (minusp (* da db)))
                collect (map 'corner (lambda (p q) (lerp p q (/ da (- da db)))) a b)))))

(defun project-corner (corner width height)
  "CORNER, in the coordinates of a camera, on a screen of WIDTH by HEIGHT. Its w
becomes 1/w, and what is to be blended in perspective is multiplied by that."
  (let ((c (copy-seq corner)) (inverse (/ (aref corner 3))))
    (setf (aref c 0) (* 0.5 width (+ 1.0 (* inverse (aref c 0))))
          (aref c 1) (* 0.5 height (- 1.0 (* inverse (aref c 1))))
          (aref c 2) (* inverse (aref c 2))
          (aref c 3) inverse)
    (loop for i from 4 below 10 do (setf (aref c i) (* inverse (aref c i))))
    c))

(defun sample-image (image u v)
  "The colour of IMAGE at U, V, in pixels, by its filter."
  (declare (type single-float u v))
  (let* ((width (image-width image)) (height (image-height image)) (pixels (image-pixels image)))
    (flet ((texel (x y)
             (declare (type fixnum x y))
             (aref pixels (+ (clamp x 0 (1- width)) (the fixnum (* width (clamp y 0 (1- height))))))))
      (if (eq (image-filter image) :nearest)
          (texel (floor u) (floor v))
          (multiple-value-bind (x fx) (floor (- u 0.5))
            (declare (type fixnum x))
            (multiple-value-bind (y fy) (floor (- v 0.5))
              (declare (type fixnum y))
              (cond ((and (< fx 0.004) (< fy 0.004)) (texel x y))
                    ((and (> fx 0.996) (> fy 0.996)) (texel (1+ x) (1+ y)))
                    (t (let ((a (texel x y)) (b (texel (1+ x) y)) (c (texel x (1+ y))) (d (texel (1+ x) (1+ y))))
                         (flet ((channel (at)
                                  (declare (type (integer 0 24) at))
                                  (flet ((part (color) (f32 (logand 255 (ash color (- at))))))
                                    (declare (inline part))
                                    (round (lerp (lerp (part a) (part b) fx) (lerp (part c) (part d) fx) fy)))))
                           (rgba (channel 24) (channel 16) (channel 8) (channel 0))))))))))))

(defun mix-pixel (source target mode)
  "The colour of SOURCE drawn over TARGET by the blend MODE."
  (declare (type color source target))
  (ecase mode
    (:alpha (blend source target))
    (:replace source)
    (:add (let ((a (alpha source)))
            (flet ((channel (s d) (min 255 (+ d (floor (* s a) 255)))))
              (rgba (channel (red source) (red target)) (channel (green source) (green target))
                    (channel (blue source) (blue target)) (min 255 (+ a (alpha target)))))))
    (:multiply (let ((rest (- 255 (alpha source))))
                 (flet ((channel (s d) (min 255 (floor (* d (+ s rest)) 255))))
                   (rgba (channel (red source) (red target)) (channel (green source) (green target))
                         (channel (blue source) (blue target)) (alpha target)))))))

(defun modulate (color texel)
  "COLOR multiplied by TEXEL."
  (declare (type color color texel))
  (flet ((channel (a b) (floor (+ 127 (* a b)) 255)))
    (declare (inline channel))
    (cond ((= texel #xFFFFFFFF) color)
          ((= texel #xFFFFFF00) (logandc2 color 255))
          (t (rgba (channel (red color) (red texel)) (channel (green color) (green texel))
                   (channel (blue color) (blue texel)) (channel (alpha color) (alpha texel)))))))

(defstruct (surface (:constructor make-surface (image density)))
  "Something being drawn on: its pixels, and how near what is on each one is."
  (image nil :type image)
  (density 1.0 :type f32)
  (depths nil :type (or null f32-vector)))

(defun surface-depth-buffer (surface)
  (or (surface-depths surface)
      (setf (surface-depths surface)
            (make-array (length (image-pixels (surface-image surface)))
                        :element-type 'single-float :initial-element 1e9))))

(declaim (inline fix256))
(defun fix256 (x)
  (the (signed-byte 34) (round (* 256.0 (clamp (the single-float x) -1e6 1e6)))))

(deftype place () "A coordinate in 256ths of a pixel." '(signed-byte 34))

(declaim (inline edge bias blend-pixel))
(defun edge (px py qx qy x y)
  "On which side of the line from P to Q the point X, Y is: positive is inside."
  (declare (type place px py qx qy x y))
  (the fixnum (- (the fixnum (* (- qx px) (- y py))) (the fixnum (* (- qy py) (- x px))))))

(defun bias (px py qx qy)
  "A pixel on the line between two triangles is in one of them: the one that has
the line on its left or along its top."
  (declare (type place px py qx qy))
  (if (or (< qy py) (and (= qy py) (> qx px))) 0 -1))

(defun corner-color (corner image)
  "The colour of a triangle that is the same all over, from one CORNER."
  (declare (type corner corner))
  (modulate (rgba (round (aref corner 6)) (round (aref corner 7)) (round (aref corner 8)) (round (aref corner 9)))
            (if image (sample-image image (aref corner 4) (aref corner 5)) +white+)))

(defun blend-pixel (pixels depths at mode image a b c fa fb fc)
  "Draw the pixel number AT, made of the shares FA, FB and FC of three corners."
  (declare (type u32-vector pixels) (type (or null f32-vector) depths) (type fixnum at) (type corner a b c)
           (type single-float fa fb fc))
  (macrolet ((sum (i) `(+ (* fa (aref a ,i)) (* fb (aref b ,i)) (* fc (aref c ,i)))))
    (let ((z (sum 2)))
      (when (or (null depths) (<= z (aref depths at)))
        (let ((w (if depths (/ (sum 3)) 1.0)))
          (declare (type single-float w))
          (flet ((channel (value)
                   (declare (type single-float value))
                   (the u8 (round (clamp (* w value) 0.0 255.0)))))
            (let ((color (modulate (rgba (channel (sum 6)) (channel (sum 7)) (channel (sum 8)) (channel (sum 9)))
                                   (if image (sample-image image (* w (sum 4)) (* w (sum 5))) +white+))))
              (when (plusp (alpha color))
                (when depths (setf (aref depths at) z))
                (setf (aref pixels at) (mix-pixel color (aref pixels at) mode))))))))))

(defun draw-software-triangle (surface state bounds a b c)
  "Draw the triangle A B C, corners on the screen, inside BOUNDS."
  (declare (type corner a b c))
  (let ((ax (fix256 (aref a 0))) (ay (fix256 (aref a 1)))
        (bx (fix256 (aref b 0))) (by (fix256 (aref b 1)))
        (cx (fix256 (aref c 0))) (cy (fix256 (aref c 1))))
    (declare (type place ax ay bx by cx cy))
    ;; Turn it so that its inside is on the positive side of its edges.
    (when (minusp (edge ax ay bx by cx cy))
      (rotatef b c) (rotatef bx cx) (rotatef by cy))
    (destructuring-bind (x0 y0 x1 y1) bounds
      (declare (type fixnum x0 y0 x1 y1))
      (setf x0 (max x0 (ash (min ax bx cx) -8)) x1 (min x1 (1+ (ash (max ax bx cx) -8)))
            y0 (max y0 (ash (min ay by cy) -8)) y1 (min y1 (1+ (ash (max ay by cy) -8))))
      (unless (or (>= x0 x1) (>= y0 y1) (zerop (edge ax ay bx by cx cy)))
        (let* ((x (+ 128 (ash x0 8))) (y (+ 128 (ash y0 8))) ; the middle of the first pixel
               (row-a (+ (edge bx by cx cy x y) (bias bx by cx cy)))
               (row-b (+ (edge cx cy ax ay x y) (bias cx cy ax ay)))
               (row-c (+ (edge ax ay bx by x y) (bias ax ay bx by))))
          (declare (type fixnum row-a row-b row-c))
          (fill-triangle surface state (list x0 y0 x1 y1) a b c (/ 1.0 (edge ax ay bx by cx cy))
                         (small-vector row-a row-b row-c)
                         ;; How the three change from one pixel to the next, and from row to row.
                         (small-vector (* -256 (- cy by)) (* -256 (- ay cy)) (* -256 (- by ay)))
                         (small-vector (* 256 (- cx bx)) (* 256 (- ax cx)) (* 256 (- bx ax)))))))))

(defun fill-triangle (surface state bounds a b c scale edges across down)
  "Draw the pixels in BOUNDS for which none of the three EDGES is negative. They
change by ACROSS from one pixel to the next and by DOWN from row to row; times
SCALE, they are the shares of the corners A, B and C."
  (declare (type corner a b c) (type (simple-array fixnum (*)) edges across down) (type single-float scale))
  (let* ((target (surface-image surface)) (pixels (image-pixels target)) (stride (image-width target))
         (image (state-image state)) (mode (state-blend state))
         (depths (and (state-projection state) (surface-depth-buffer surface)))
         (flat (and (null depths) (loop for i from 4 below 10 always (= (aref a i) (aref b i) (aref c i)))))
         (color (if flat (corner-color a image) 0)))
    (declare (type fixnum stride) (type color color))
    (destructuring-bind (x0 y0 x1 y1) bounds
      (declare (type fixnum x0 y0 x1 y1))
      (loop for y of-type fixnum from y0 below y1
            do (let ((wa (aref edges 0)) (wb (aref edges 1)) (wc (aref edges 2)) (line (the fixnum (* y stride))))
                 (declare (type fixnum wa wb wc line))
                 (loop for at of-type fixnum from (+ line x0) below (+ line x1)
                       do (when (>= (logior wa wb wc) 0)
                            (if flat
                                (setf (aref pixels at) (mix-pixel color (aref pixels at) mode))
                                (let ((fa (* scale wa)) (fb (* scale wb)))
                                  (blend-pixel pixels depths at mode image a b c fa fb (- 1.0 fa fb)))))
                          (incf wa (aref across 0)) (incf wb (aref across 1)) (incf wc (aref across 2))))
               (dotimes (i 3) (incf (aref edges i) (aref down i)))))))

(defun draw-software-line (surface state bounds a b)
  "Draw a line one pixel wide between the corners A and B on the screen."
  (let* ((target (surface-image surface)) (depths (and (state-projection state) (surface-depth-buffer surface)))
         (dx (- (aref b 0) (aref a 0))) (dy (- (aref b 1) (aref a 1)))
         (steps (min 20000 (max 1 (ceiling (max (abs dx) (abs dy)))))))
    (destructuring-bind (x0 y0 x1 y1) bounds
      (loop for i from 0 to steps
            do (let* ((f (/ (f32 i) steps)) (x (floor (+ (aref a 0) (* f dx)))) (y (floor (+ (aref a 1) (* f dy)))))
                 (when (and (<= x0 x) (< x x1) (<= y0 y) (< y y1))
                   (flet ((at (k) (lerp (aref a k) (aref b k) f)))
                     (let ((place (+ x (* y (image-width target)))) (z (at 2)) (w (/ (at 3))))
                       (when (or (null depths) (<= z (aref depths place)))
                         (when depths (setf (aref depths place) z))
                         (setf (aref (image-pixels target) place)
                               (mix-pixel (apply #'rgba (loop for k from 6 below 10
                                                              collect (round (clamp (* w (at k)) 0.0 255.0))))
                                          (aref (image-pixels target) place) (state-blend state))))))))))))

(defun clip-bounds (state surface)
  "The pixels of SURFACE that STATE lets through, as a list x0 y0 x1 y1."
  (let ((width (image-width (surface-image surface))) (height (image-height (surface-image surface)))
        (density (surface-density surface)) (clip (state-clip state)))
    (if clip
        (destructuring-bind (x0 y0 x1 y1) clip
          (flet ((place (x limit) (clamp (round (* density x)) 0 limit)))
            (list (place x0 width) (place y0 height) (place x1 width) (place y1 height))))
        (list 0 0 width height))))

(defun clear-surface (surface state)
  (destructuring-bind (x0 y0 x1 y1) (clip-bounds state surface)
    (let ((image (surface-image surface)))
      (loop for y from y0 below y1
            do (fill (image-pixels image) (state-clear state)
                     :start (+ x0 (* y (image-width image))) :end (+ x1 (* y (image-width image)))))
      (when (surface-depths surface) (fill (surface-depths surface) 1e9)))))

(defun render-software (list target)
  "Draw everything in the draw list LIST on the image TARGET."
  (let* ((window (make-surface target (draw-list-density list))) (surfaces (list (cons nil window)))
         (indices (draw-list-indices list)) (triangle (list (make-corner) (make-corner) (make-corner))))
    (loop for command across (draw-list-commands list)
          do (let* ((state (command-state command)) (canvas (state-canvas state)) (matrix (state-projection state))
                    (surface (cdr (or (assoc canvas surfaces)
                                      (first (push (cons canvas (make-surface canvas 1.0)) surfaces)))))
                    (image (surface-image surface)) (width (image-width image)) (height (image-height image))
                    (density (surface-density surface)) (bounds (clip-bounds state surface))
                    ;; A line has two corners.
                    (corners (if (state-lines state) (butlast triangle) triangle)) (n (length corners)))
               (when canvas (touch canvas))
               (if (state-clear state)
                   (clear-surface surface state)
                   (loop for i from (command-start command) below (+ (command-start command) (command-count command)) by n
                         do (loop for corner in corners for k from 0
                                  do (load-corner corner list (aref indices (+ i k)) matrix)
                                     (unless matrix
                                       (setf (aref corner 0) (* density (aref corner 0))
                                             (aref corner 1) (* density (aref corner 1)))))
                            (let ((polygon (if matrix
                                               (mapcar (lambda (c) (project-corner c width height)) (clip-near corners))
                                               corners)))
                              (cond ((state-lines state)
                                     (when (rest polygon)
                                       (draw-software-line surface state bounds (first polygon) (second polygon))))
                                    (t (loop for (b c) on (rest polygon)
                                             while c
                                             do (draw-software-triangle surface state bounds (first polygon) b c)))))))))
    (touch target)))
