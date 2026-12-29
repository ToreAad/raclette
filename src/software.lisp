(in-package #:raclette)

;;; The renderer in Lisp: a draw list to pixels, with no graphics card, no
;;; display and no library. The tests look at the pixels it draws, tests/gl.lisp
;;; compares its pictures with those of the graphics card, and the pictures in
;;; the documentation are drawn by it. It is written to agree with the graphics
;;; card and to be read. Upright rectangles, which is what pictures and letters
;;; are, have a way of their own, quick enough for a user interface; a game with
;;; other shapes needs the graphics card.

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

(defun clip-polygon (corners inside)
  "The polygon CORNERS, a list, without the part where INSIDE, a function of a corner, is not positive."
  (if (every (lambda (c) (plusp (funcall inside c))) corners)
      corners
      (loop for (a next) on corners
            for b = (or next (first corners))
            for da of-type single-float = (funcall inside a) for db of-type single-float = (funcall inside b)
            when (plusp da) collect a
            when (minusp (* da db))
              collect (map 'corner (lambda (p q) (lerp p q (/ da (- da db)))) a b))))

(defun clip-depth (corners)
  "The polygon CORNERS without what is behind the eye, and without what is farther off than the camera sees."
  (clip-polygon (clip-polygon corners (lambda (c) (+ (aref c 2) (aref c 3) -1e-5)))
                (lambda (c) (- (aref c 3) (aref c 2)))))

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
                         ;; Around and inside letters they are often the same.
                         (when (= a b c d) (return-from sample-image a))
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
    ;; Where the source is clear the target stays, so a clear source of any colour changes nothing.
    (:multiply (let* ((a (alpha source)) (rest (- 255 a)))
                 (flet ((channel (s d) (floor (* d (+ (round (* s a) 255) rest)) 255)))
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
              (when (or (plusp (alpha color)) (eq mode :replace))
                (when depths (setf (aref depths at) z))
                (setf (aref pixels at) (mix-pixel color (aref pixels at) mode))))))))))

(defun draw-large-triangle (surface state bounds a b c)
  "Draw the triangle A B C, which reaches farther than places are counted: only the part of it around BOUNDS."
  (destructuring-bind (x0 y0 x1 y1) bounds
    (let ((polygon (list a b c)))
      (loop for (i limit sign) in (list (list 0 (- x0 1.0) 1.0) (list 0 (+ x1 1.0) -1.0)
                                        (list 1 (- y0 1.0) 1.0) (list 1 (+ y1 1.0) -1.0))
            do (setf polygon (clip-polygon polygon (lambda (corner) (* sign (- (aref corner i) limit))))))
      (loop for (p q) on (rest polygon)
            while q do (draw-software-triangle surface state bounds (first polygon) p q)))))

(defun draw-software-triangle (surface state bounds a b c)
  "Draw the triangle A B C, corners on the screen, inside BOUNDS."
  (declare (type corner a b c))
  (when (loop for corner in (list a b c) thereis (or (> (abs (aref corner 0)) 1e6) (> (abs (aref corner 1)) 1e6)))
    (return-from draw-software-triangle (draw-large-triangle surface state bounds a b c)))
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

(declaim (inline triangle-run))
(defun triangle-run (edges across count)
  "The first of the COUNT pixels of a row, and the one after the last, for which none of the three EDGES
is negative; they change by ACROSS from one pixel to the next."
  (declare (type (simple-array fixnum (3)) edges across) (type (unsigned-byte 32) count))
  (let ((first 0) (end count))
    (declare (type (unsigned-byte 32) first end))
    (dotimes (i 3 (values first end))
      (let ((edge (aref edges i)) (step (aref across i)))
        (declare (type (signed-byte 60) edge step))
        (cond ((plusp step)
               (when (minusp edge) (setf first (max first (min count (ceiling (- edge) step))))))
              ((minusp edge) (setf end 0))
              ((minusp step) (setf end (min end (1+ (floor edge (- step)))))))))))

(defun fill-triangle (surface state bounds a b c scale edges across down)
  "Draw the pixels in BOUNDS for which none of the three EDGES is negative. They
change by ACROSS from one pixel to the next and by DOWN from row to row; times
SCALE, they are the shares of the corners A, B and C."
  (declare (type corner a b c) (type (simple-array fixnum (3)) edges across down) (type single-float scale))
  (let* ((target (surface-image surface)) (pixels (image-pixels target)) (stride (image-width target))
         (image (state-image state)) (mode (state-blend state))
         (depths (and (state-projection state) (surface-depth-buffer surface)))
         (flat (and (null depths) (loop for i from 4 below 10 always (= (aref a i) (aref b i) (aref c i)))))
         (color (if flat (corner-color a image) 0)))
    (declare (type fixnum stride) (type color color))
    (destructuring-bind (x0 y0 x1 y1) bounds
      (declare (type fixnum x0 y0 x1 y1))
      (loop for y of-type fixnum from y0 below y1
            do (multiple-value-bind (first end) (triangle-run edges across (- x1 x0))
                 (declare (type fixnum first end))
                 (cond ((>= first end))
                       (flat (fill-pixels pixels stride (+ x0 first) y (+ x0 end) (1+ y) color mode))
                       (t (let ((wa (+ (aref edges 0) (the fixnum (* first (aref across 0)))))
                                (wb (+ (aref edges 1) (the fixnum (* first (aref across 1)))))
                                (start (+ x0 (the fixnum (* y stride)))))
                            (declare (type fixnum wa wb start))
                            (loop for at of-type fixnum from (+ start first) below (+ start end)
                                  do (let ((fa (* scale wa)) (fb (* scale wb)))
                                       (blend-pixel pixels depths at mode image a b c fa fb (- 1.0 fa fb)))
                                     (incf wa (aref across 0)) (incf wb (aref across 1)))))))
               (dotimes (i 3) (incf (aref edges i) (aref down i)))))))

;;; Upright rectangles. The two triangles of one would give the same pixels, many
;;; times slower.

(defun quad-at (list i end)
  "The first of the four vertices, if the six indices of LIST from I, before END, are an upright rectangle of
one colour, as %QUAD makes them; else nil."
  (declare (type draw-list list) (type index i end))
  (let ((indices (draw-list-indices list)) (floats (draw-list-floats list)) (colors (draw-list-colors list)))
    (when (<= (+ i 6) end)
      (let* ((a (aref indices i)) (at (* 5 a)))
        (declare (type index a at))
        (flet ((follows (k n) (= (aref indices (+ i k)) (+ a n)))
               (same (n m) (= (aref floats (+ at n)) (aref floats (+ at m)))))
          (declare (inline follows same))
          (and (follows 1 1) (follows 2 2) (follows 3 0) (follows 4 2) (follows 5 3)
               ;; x y z u v of the corners are at 0, 5, 10 and 15, clockwise from the top left.
               (same 0 15) (same 5 10) (same 1 6) (same 11 16) (same 3 18) (same 8 13) (same 4 9) (same 14 19)
               (< (aref floats at) (aref floats (+ at 5))) (< (aref floats (+ at 1)) (aref floats (+ at 11)))
               (= (aref colors a) (aref colors (+ a 1)) (aref colors (+ a 2)) (aref colors (+ a 3)))
               a))))))

(defun fill-pixels (pixels stride x0 y0 x1 y1 color mode)
  "Draw a rectangle of one COLOR."
  (declare (type u32-vector pixels) (type fixnum stride x0 y0 x1 y1) (type color color))
  (let ((solid (or (eq mode :replace) (and (eq mode :alpha) (= 255 (alpha color))))))
    (loop for y of-type fixnum from y0 below y1
          for line of-type fixnum = (the fixnum (* y stride))
          do (if solid
                 (fill pixels color :start (+ line x0) :end (+ line x1))
                 (loop for at of-type fixnum from (+ line x0) below (+ line x1)
                       do (setf (aref pixels at) (mix-pixel color (aref pixels at) mode)))))))

(defun texel-places (first step count limit)
  "Which texels, of LIMIT, the middles of COUNT pixels are in, when the first is at FIRST and STEP lies between them."
  (declare (type single-float first step) (type fixnum count limit))
  (let ((places (make-array count :element-type 'fixnum)))
    (dotimes (i count places)
      (setf (aref places i) (clamp (the fixnum (floor (+ first (* step i)))) 0 (1- limit))))))

(declaim (inline clear-p))
(defun clear-p (color) (zerop (logand 255 (the color color))))

(defun column-runs (columns)
  "Where in COLUMNS each run of the same texel begins, and at last their number; nil unless the runs are long."
  (declare (type (simple-array fixnum (*)) columns))
  (let ((count (length columns)))
    (when (< (* 4 (abs (- (aref columns (1- count)) (aref columns 0)))) count)
      (coerce (append (loop for i of-type fixnum from 0 below count
                            when (or (zerop i) (/= (aref columns i) (aref columns (1- i)))) collect i)
                      (list count))
              '(simple-array fixnum (*))))))

(defun copy-enlarged (pixels stride x0 y0 runs columns rows image color mode)
  "As COPY-PIXELS, for an image drawn so large that a row is a few RUNS of one colour."
  (declare (type u32-vector pixels) (type fixnum stride x0 y0) (type color color)
           (type (simple-array fixnum (*)) runs columns rows))
  (let ((texels (image-pixels image)) (width (image-width image)) (over (eq mode :alpha)) (plain (= color +white+)))
    (loop for row across rows for line of-type fixnum from (the fixnum (+ x0 (the fixnum (* y0 stride)))) by stride
          do (loop for i of-type fixnum from 0 below (1- (length runs))
                   do (let* ((start (aref runs i))
                             (texel (aref texels (+ (aref columns start) (the fixnum (* row width)))))
                             (source (if (or plain (and over (clear-p texel))) texel (modulate color texel))))
                        (declare (type color source))
                        (unless (and over (clear-p source))
                          (if (and over (= 255 (logand 255 source)))
                              ;; Not FILL, whose beginning takes longer than most of these.
                              (loop for at of-type fixnum from (+ line start) below (+ line (aref runs (1+ i)))
                                    do (setf (aref pixels at) source))
                              (loop for at of-type fixnum from (+ line start) below (+ line (aref runs (1+ i)))
                                    do (setf (aref pixels at) (mix-pixel source (aref pixels at) mode))))))))))

(defun copy-pixels (pixels stride x0 y0 columns rows image color mode)
  "Draw IMAGE from X0, Y0, multiplied by COLOR. COLUMNS and ROWS say which texel each pixel has."
  (declare (type u32-vector pixels) (type fixnum stride x0 y0) (type color color)
           (type (simple-array fixnum (*)) columns rows))
  (let ((texels (image-pixels image)) (width (image-width image)) (over (eq mode :alpha)) (plain (= color +white+)))
    (loop for row across rows for line of-type fixnum from (the fixnum (+ x0 (the fixnum (* y0 stride)))) by stride
          for from of-type fixnum = (* row width)
          do (loop for column across columns for at of-type fixnum from line
                   do (let ((texel (aref texels (+ from column))))
                        ;; Most of a letter is clear, or solid.
                        (unless (and over (clear-p texel))
                          (let ((source (if plain texel (modulate color texel))))
                            (setf (aref pixels at)
                                  (if (and over (= 255 (logand 255 source)))
                                      source
                                      (mix-pixel source (aref pixels at) mode))))))))))

(defun draw-software-quad (surface state bounds list a)
  "Draw the rectangle whose vertices in LIST begin with A, inside BOUNDS."
  (declare (type draw-list list) (type index a))
  (let* ((floats (draw-list-floats list)) (at (* 5 a)) (density (surface-density surface))
         (left (* density (aref floats at))) (right (* density (aref floats (+ at 5))))
         (top (* density (aref floats (+ at 1)))) (bottom (* density (aref floats (+ at 11))))
         (u0 (aref floats (+ at 3))) (v0 (aref floats (+ at 4)))
         (du (/ (- (aref floats (+ at 8)) u0) (- right left))) (dv (/ (- (aref floats (+ at 14)) v0) (- bottom top)))
         (color (aref (draw-list-colors list) a)) (image (state-image state)) (mode (state-blend state))
         (target (surface-image surface)) (pixels (image-pixels target)) (stride (image-width target)))
    (declare (type single-float left right top bottom u0 v0 du dv) (type index at))
    (flet ((first-pixel (edge) (ash (+ 127 (fix256 edge)) -8))) ; the first whose middle is not before EDGE
      (destructuring-bind (x0 y0 x1 y1) bounds
        (declare (type fixnum x0 y0 x1 y1))
        (setf x0 (max x0 (first-pixel left)) x1 (min x1 (first-pixel right))
              y0 (max y0 (first-pixel top)) y1 (min y1 (first-pixel bottom)))
        (when (and (< x0 x1) (< y0 y1))
          (let ((u (+ u0 (* du (- (+ 0.5 x0) left)))) (v (+ v0 (* dv (- (+ 0.5 y0) top)))))
            (declare (type single-float u v))
            (cond ((or (null image) (and (zerop du) (zerop dv)))
                   (fill-pixels pixels stride x0 y0 x1 y1
                                (if image (modulate color (sample-image image u0 v0)) color) mode))
                  ((or (eq (image-filter image) :nearest) (and (whole-steps-p u du) (whole-steps-p v dv)))
                   (let* ((columns (texel-places u du (- x1 x0) (image-width image)))
                          (rows (texel-places v dv (- y1 y0) (image-height image)))
                          (runs (column-runs columns)))
                     (if runs
                         (copy-enlarged pixels stride x0 y0 runs columns rows image color mode)
                         (copy-pixels pixels stride x0 y0 columns rows image color mode))))
                  (t (loop for y of-type fixnum from y0 below y1
                           do (loop for x of-type fixnum from x0 below x1
                                    for at of-type fixnum from (+ x0 (the fixnum (* y stride)))
                                    do (let ((texel (sample-image image (+ u (* du (- x x0))) (+ v (* dv (- y y0))))))
                                         (unless (and (clear-p texel) (eq mode :alpha))
                                           (setf (aref pixels at)
                                                 (mix-pixel (modulate color texel) (aref pixels at) mode))))))))))))))

(defun clip-line (a b bounds)
  "The part of the line between the corners A and B that is in BOUNDS: two corners as values, or nil."
  (destructuring-bind (x0 y0 x1 y1) bounds
    (let ((first 0.0) (last 1.0))
      (flet ((cut (from to low high)
               (let ((d (- to from)))
                 (if (zerop d)
                     (unless (<= low from high) (return-from clip-line nil))
                     (let ((p (/ (- low from) d)) (q (/ (- high from) d)))
                       (setf first (max first (min p q)) last (min last (max p q))))))))
        (cut (aref a 0) (aref b 0) (f32 x0) (f32 x1))
        (cut (aref a 1) (aref b 1) (f32 y0) (f32 y1)))
      (when (<= first last)
        (flet ((at (f) (map 'corner (lambda (p q) (lerp p q f)) a b)))
          (values (at first) (at last)))))))

(defun draw-software-line (surface state bounds a b)
  "Draw a line one pixel wide between the corners A and B on the screen."
  ;; A line in space may end a million pixels from the picture, so it is cut to it before it is walked along.
  (multiple-value-bind (a b) (clip-line a b bounds)
    (when a (draw-clipped-line surface state bounds a b))))

(defun draw-clipped-line (surface state bounds a b)
  (let* ((target (surface-image surface)) (depths (and (state-projection state) (surface-depth-buffer surface)))
         (dx (- (aref b 0) (aref a 0))) (dy (- (aref b 1) (aref a 1)))
         (steps (max 1 (ceiling (max (abs dx) (abs dy))))))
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

(defun whole-steps-p (first step)
  "True if pixels at FIRST and every STEP after it are in the middle of a texel each, so that no filter matters."
  (declare (type single-float first step))
  (and (< (abs (- step 1.0)) 1e-4) (< (abs (- (nth-value 1 (floor first)) 0.5)) 0.004)))

(defun draw-software-triangles (command surface bounds list)
  "Draw the triangles or lines of COMMAND, which is of LIST, on SURFACE inside BOUNDS."
  (let* ((state (command-state command)) (matrix (state-projection state)) (lines (state-lines state))
         (image (surface-image surface)) (width (image-width image)) (height (image-height image))
         (density (surface-density surface)) (indices (draw-list-indices list))
         (corners (loop repeat (if lines 2 3) collect (make-corner))) (n (length corners))
         (i (command-start command)) (end (+ i (command-count command))))
    (declare (type index i end n))
    (loop while (< i end)
          do (let ((quad (and (not lines) (not matrix) (quad-at list i end))))
               (cond (quad (draw-software-quad surface state bounds list quad) (incf i 6))
                     (t
                      (loop for corner in corners for k of-type index from 0
                            do (load-corner corner list (aref indices (+ i k)) matrix)
                               (unless matrix
                                 (setf (aref corner 0) (* density (aref corner 0))
                                       (aref corner 1) (* density (aref corner 1)))))
                      (let ((polygon (if matrix
                                         (mapcar (lambda (c) (project-corner c width height)) (clip-depth corners))
                                         corners)))
                        (if lines
                            (when (rest polygon)
                              (draw-software-line surface state bounds (first polygon) (second polygon)))
                            (loop for (b c) on (rest polygon) while c
                                  do (draw-software-triangle surface state bounds (first polygon) b c))))
                      (incf i n)))))))

(defun render-software (list target)
  "Draw everything in the draw list LIST on the image TARGET."
  (let ((surfaces (list (cons nil (make-surface target (draw-list-density list))))))
    (loop for command across (draw-list-commands list)
          do (let* ((state (command-state command)) (canvas (state-canvas state))
                    (surface (cdr (or (assoc canvas surfaces)
                                      (first (push (cons canvas (make-surface canvas 1.0)) surfaces))))))
               (when canvas (touch canvas))
               (if (state-clear state)
                   (clear-surface surface state)
                   (draw-software-triangles command surface (clip-bounds state surface) list))))
    (touch target)))
