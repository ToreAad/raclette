(defpackage #:raclette-tests
  (:use #:cl #:fiveam)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui) (#:lay #:raclette.layout)
                    #+sbcl (#:workbench #:raclette-examples.workbench)))
(in-package #:raclette-tests)

(def-suite raclette)
(def-suite drawing :in raclette)
(def-suite interface :in raclette)
(def-suite boxes :in raclette)

(defun near (a b &optional (tolerance 0.01)) (<= (abs (- a b)) tolerance))

(defun near-color (a b &optional (tolerance 2))
  (loop for shift in '(0 8 16 24) always (<= (abs (- (ldb (byte 8 shift) a) (ldb (byte 8 shift) b))) tolerance)))

(defun round-trip (octets)
  (let ((octets (coerce octets '(simple-array (unsigned-byte 8) (*)))))
    (equalp octets (rl::inflate (rl::deflate octets) (length octets)))))

;;; Drawing

(in-suite drawing)

(test deflate-round-trip
  (is (round-trip #()))
  (is (round-trip #(1)))
  (is (round-trip (make-array 100000 :initial-element 7)))
  (is (round-trip (let ((state #+sbcl (sb-ext:seed-random-state 1) #-sbcl (make-random-state t))) (loop repeat 70000 collect (random 256 state)))))
  (is (round-trip (loop for i below 50000 collect (mod (* i (floor i 7)) 256)))))

(test png-round-trip
  (uiop:with-temporary-file (:pathname path :type "png")
    (let ((image (rl:generate-image 37 21 (lambda (x y) (rl:rgba (* 6 x) (* 12 y) (mod (* x y) 256) (- 255 x))))))
      (rl:save-image image path)
      (is (equalp (rl:image-pixels image) (rl:image-pixels (rl:load-image path)))))))

(test damaged-png-is-an-error
  (uiop:with-temporary-file (:stream out :pathname path :type "png" :element-type '(unsigned-byte 8))
    (write-sequence #(137 80 78 71 13 10 26 10 0 0 0 13 73 72 68 82 0 0) out)
    (finish-output out)
    (signals error (rl:load-image path))))

(test rectangle-covers-its-pixels
  (let ((image (rl:with-image (20 20) (rl:clear rl:+white+) (rl:draw-rectangle 5 5 10 10 rl:+red+))))
    (is (= rl:+red+ (rl:pixel image 10 10)))
    (is (= rl:+red+ (rl:pixel image 6 6)))
    (is (= rl:+white+ (rl:pixel image 2 2)))
    (is (= rl:+white+ (rl:pixel image 17 10)))))

(test rectangles-are-drawn-as-their-triangles-are
  ;; Upright ones have a way of their own in the software renderer; a second vertex colour takes it away.
  (let ((sheet (rl:generate-image 16 16 (lambda (x y) (rl:rgba (* 16 x) (* 16 y) 90 (if (< x 8) 255 (* 15 y)))))))
    (flet ((draw (slow filter blend x y width height source tint)
             (setf (rl:image-filter sheet) filter)
             (let ((window (rl:make-offscreen-window 60 60)))
               (copy-seq
                (rl:image-pixels
                 (rl:frame window
                           (lambda ()
                             (rl:clear #x336699FF)
                             (rl:with-clip (3 3 50 50)
                               (rl:with-blend (blend)
                                 (rl:draw-image sheet x y :width width :height height :source source :tint tint)
                                 (rl:draw-rectangle (+ 5 x) (+ 5 y) 9.5 7.25 #x8040C080)))
                             (when slow
                               (let ((colors (rl::draw-list-colors rl::*draw-list*)))
                                 (loop for i from 1 below (rl::vertex-count) by 4
                                       do (setf (aref colors i) (logxor 256 (aref colors i)))))))))))))
      (loop for (x y width height source tint)
              in '((10 10 16 16 nil #xFFFFFFFF) (10.3 9.6 37.5 21.2 nil #xFF80FFC0) (-4 20 32 32 (4 4 8 8) #xFFFFFF80)
                   (20 20 8 40 (12 0 -8 16) #xFFFFFFFF))
            do (dolist (filter '(:nearest :linear))
                 (dolist (blend '(:alpha :add :multiply :replace))
                   (let ((quick (draw nil filter blend x y width height source tint))
                         (slow (draw t filter blend x y width height source tint)))
                     (is (<= (loop for a across quick for b across slow count (not (near-color a b 6))) 40)
                         "~A ~A at ~A" filter blend (list x y width height)))))))))

(test a-row-of-a-triangle-is-the-pixels-inside-its-edges
  (let ((random (sb-ext:seed-random-state 1)) (count 40))
    (flet ((three (limit) (rl::small-vector (- (random limit random) (floor limit 2)) (- (random limit random) (floor limit 2))
                                            (- (random limit random) (floor limit 2)))))
      (dotimes (n 2000)
        (let* ((edges (three 200)) (across (three 21))
               (inside (loop for i below count
                             when (every (lambda (edge step) (>= (+ edge (* i step)) 0)) edges across) collect i)))
          (multiple-value-bind (first end) (rl::triangle-run edges across count)
            (unless (equal inside (loop for i from first below end collect i))
              (fail "~A by ~A: ~A to ~A, not ~A" edges across first end inside)))))
      (pass))))

(defun ink-area (draw)
  "How many pixels DRAW covers with black, on white, counting those half covered as halves."
  (let ((image (rl:with-image (100 100) (rl:clear rl:+white+) (funcall draw))))
    (values (/ (loop for pixel across (rl:image-pixels image) sum (- 255 (rl:red pixel))) 255.0) image)))

(test paths-with-dents-are-filled
  (flet ((area (points)
           (abs (/ (loop for ((x0 y0) (x1 y1)) on (append points (list (first points))) while x1 sum (- (* x0 y1) (* x1 y0))) 2)))
         (fill-points (points)
           (ink-area (lambda ()
                       (rl:path-begin)
                       (loop for (x y) in points do (rl:path-to x y))
                       (rl:fill-path rl:+black+)))))
    (let ((star (loop for i below 10 for angle = (rl:radians (* 36 i)) for radius = (if (evenp i) 40 17)
                      collect (list (+ 50 (* radius (cos angle))) (+ 50 (* radius (sin angle))))))
          (comb '((10 10) (90 10) (90 80) (70 80) (70 30) (60 30) (60 80) (40 80) (40 30) (30 30) (30 80) (10 80)))
          ;; Round the outside, in to the hole, round that the other way, and back out.
          (frame '((10 10) (90 10) (90 90) (10 90) (10 10) (30 30) (30 70) (70 70) (70 30) (30 30))))
      (dolist (points (list star comb frame))
        ;; Either way round, and from any point.
        (dolist (points (list points (reverse points) (append (nthcdr 3 points) (subseq points 0 3))))
          (is (near (area points) (fill-points points) (* 0.03 (area points))))))
      (is (= rl:+white+ (rl:pixel (nth-value 1 (fill-points comb)) 65 60)))
      (is (= rl:+white+ (rl:pixel (nth-value 1 (fill-points frame)) 50 50)))
      ;; The way in to the hole and out of it again is not seen.
      (dolist (points (list frame (reverse frame)))
        (let ((image (nth-value 1 (fill-points points))))
          (is (loop for x from 11 to 28 always (= rl:+black+ (rl:pixel image x x)))))))
    ;; One that crosses itself is filled somehow, and comes to an end.
    (finishes (fill-points '((10 10) (90 90) (90 10) (10 90) (50 0))))))

(test round-corners-are-round
  (flet ((area (radius outline)
           (ink-area (lambda () (rl:draw-rectangle 10 20 80 50 rl:+black+ :radius radius :outline outline))))
         (full (width height radius) (- (* width height) (* (- 4 pi) radius radius))))
    (is (near (full 80 50 12) (area 12 nil) 12))
    (is (near (full 80 50 25) (area 99 nil) 20) "A radius that is too large is made as large as there is room for.")
    (is (near (- (full 80 50 12) (full 72 42 8)) (area 12 4) 12))
    (is (near (- (full 80 50 6) (* 60 30)) (area 6 10) 12) "Inside a line thicker than the radius, the corners are sharp.")
    ;; With the same radius given for each corner it goes another way, to the same end.
    (is (near (area '(12 12 12 12) nil) (area 12 nil) 6))
    (is (near (area '(12 12 12 12) 4) (area 12 4) 6)))
  (is (near (* pi 900) (ink-area (lambda () (rl:draw-circle 50 50 30 rl:+black+))) 40)))

(test sharp-corners-are-as-thick-as-the-line
  (flet ((area (points thickness &rest options)
           (ink-area (lambda () (apply #'rl:draw-lines points rl:+black+ :thickness thickness options)))))
    ;; There and back again is a line, with half of a square on its end.
    (is (near (+ 480 9) (area '(10 50 90 50 10 50) 6) 6))
    (is (near (area '(10 50 90 50) 6) (area '(10 50 90 50 10 50) 6) 15))
    ;; A narrow peak, up, down and to the side, drawn in one go and as two lines.
    (dolist (points '((40 90 45 20 50 90) (50 90 45 20 40 90) (40 10 45 80 50 10) (10 40 80 45 10 50) (80 40 10 45 80 50)
                      (20 20 80 80 26 14)))
      (dolist (thickness '(1 2 6))
        (let ((two (ink-area (lambda ()
                               (rl:draw-lines (subseq points 0 4) rl:+black+ :thickness thickness)
                               (rl:draw-lines (subseq points 2) rl:+black+ :thickness thickness)))))
          (is (near two (area points thickness) (+ 2 (* 0.5 thickness thickness))) "~S, ~D thick" points thickness))))
    ;; Closed, where the first corner is a sharp one.
    (is (near (area '(45 20 50 90 40 90) 3 :closed t) (area '(50 90 40 90 45 20) 3 :closed t) 1))
    ;; A corner of 60 degrees is still pointed.
    (let ((image (rl:with-image (100 100)
                   (rl:clear rl:+white+)
                   (rl:draw-lines '(50 30 80 81.96 20 81.96) rl:+black+ :thickness 8 :closed t))))
      (is (near-color rl:+black+ (rl:pixel image 50 25)))
      (is (= rl:+white+ (rl:pixel image 50 18))))))

(test a-sharp-corner-has-one-layer
  ;; Two lines that end straight across lie on each other on the inside of a corner, which a colour
  ;; that is seen through shows.
  (dolist (points '((30 90 50 10 70 90) (70 90 50 10 30 90) (10 40 80 45 10 50) (80 40 10 45 80 50) (20 20 80 80 26 14)))
    (dolist (thickness '(1 2 6))
      (dolist (closed '(nil t))
        (flet ((draw (color) (ink-area (lambda () (rl:draw-lines points color :thickness thickness :closed closed)))))
          (multiple-value-bind (ink image) (draw #x00000080)
            (is (<= 120 (loop for pixel across (rl:image-pixels image) minimize (rl:red pixel)))
                "~S, ~D thick~:[~;, closed~], is darker somewhere than one layer." points thickness closed)
            (is (near (draw rl:+black+) (* 2 ink) (+ 2 (* 0.02 ink)))
                "~S, ~D thick~:[~;, closed~]" points thickness closed)))))))

(test alpha-blends
  (let ((image (rl:with-image (8 8) (rl:clear rl:+black+) (rl:draw-rectangle 0 0 8 8 #xFFFFFF80))))
    (is (near-color #x808080FF (rl:pixel image 4 4)))))

(test clip-and-transform
  (let ((image (rl:with-image (40 40)
                 (rl:clear rl:+white+)
                 (rl:with-clip (0 0 20 40) (rl:draw-rectangle 0 0 40 40 rl:+blue+))
                 (rl:with-transform (:x 30 :y 30 :scale 2) (rl:draw-rectangle -3 -3 6 6 rl:+red+)))))
    (is (= rl:+blue+ (rl:pixel image 10 10)))
    (is (= rl:+white+ (rl:pixel image 30 10)))
    (is (= rl:+red+ (rl:pixel image 34 34)))))

(test text-has-size-and-ink
  (is (plusp (rl:text-width "Hello")))
  (is (< (rl:text-width "Hello" :size 10) (rl:text-width "Hello" :size 20)))
  (is (near (rl:text-width "iii" :font rl:*mono-font*) (rl:text-width "WWW" :font rl:*mono-font*)))
  (let ((image (rl:with-image (60 30) (rl:clear rl:+white+) (rl:draw-text "Hi" 4 4 rl:+black+))))
    (is (plusp (count-if (lambda (pixel) (< (rl:red pixel) 80)) (rl:image-pixels image))))))

(test outlines-cover-their-area
  (flet ((area (&rest points)
           (let ((lines (loop for ((x0 y0) (x1 y1)) on (append points (list (first points))) while x1 collect (list x0 y0 x1 y1))))
             (/ (reduce #'+ (rl::fill-outline lines 24 24)) 255.0)))
         (shoelace (&rest points)
           (abs (/ (loop for ((x0 y0) (x1 y1)) on (append points (list (first points))) while x1 sum (- (* x0 y1) (* x1 y0))) 2))))
    (is (near 25 (area '(2 2) '(7 2) '(7 7) '(2 7))))
    (is (near 6.25 (area '(2.25 2.25) '(4.75 2.25) '(4.75 4.75) '(2.25 4.75)) 0.05))
    ;; Flat, steep, thin, and either way round.
    (dolist (points '(((1 1) (20.5 3.25) (4.75 18)) ((4.75 18) (20.5 3.25) (1 1)) ((0 0) (22 0.7) (22 1.1))
                      ((3 0.2) (3.4 21) (2.9 22)) ((11 0) (22 11) (11 22) (0 11)) ((0 5) (22 5.5) (0 6))))
      (is (near (apply #'shoelace points) (apply #'area points) 0.2)))))

(test wrapped-lines-fit
  (let* ((text "The quick brown fox jumps over the lazy dog and runs away") (lines (rl:wrap-text text 120 :size 16)))
    (is (> (length lines) 2))
    (is (every (lambda (line) (<= (rl:text-width line :size 16) 121)) lines))
    (is (string= text (format nil "~{~A~^ ~}" lines)))))

(test depth-hides-what-is-behind
  (let* ((camera (rl:make-camera :position (rl:vec3 0 0 10) :target (rl:vec3 0 0 0)))
         (image (rl:with-image (100 100)
                  (rl:clear rl:+white+)
                  (rl:with-camera-3d (camera)
                    (rl:draw-cube (rl:vec3 0 0 2) 1 1 1 rl:+red+)
                    (rl:draw-cube (rl:vec3 0 0 -2) 3 3 1 rl:+blue+)))))
    (is (> (rl:red (rl:pixel image 50 50)) (rl:blue (rl:pixel image 50 50))))
    (is (= rl:+white+ (rl:pixel image 2 2)))))

(test lines-in-space-need-no-camera
  (let ((image (rl:with-image (40 40) (rl:clear rl:+white+) (rl:draw-line-3d (rl:vec3 5 20 0) (rl:vec3 35 20 0) rl:+red+))))
    (is (= rl:+red+ (rl:pixel image 20 20)))
    (is (= rl:+white+ (rl:pixel image 20 10)))))

(test a-curve-goes-on-from-a-point
  (signals error (rl:with-image (10 10) (rl:path-begin) (rl:path-curve 1 1 2 2 3 3) (rl:stroke-path rl:+red+)))
  (finishes (rl:with-image (10 10) (rl:path-begin) (rl:path-to 0 0) (rl:path-curve 1 1 2 2 3 3) (rl:stroke-path rl:+red+))))

(test geometry
  (is (every #'= '(5 5) (multiple-value-list (rl:segment-intersection 0 0 10 10 0 10 10 0))))
  (is (null (rl:segment-intersection 0 0 10 0 0 5 10 5)))
  (is (rl:rectangles-overlap-p 0 0 10 10 5 5 10 10))
  (is (not (rl:rectangles-overlap-p 0 0 10 10 11 0 5 5)))
  (is (rl:circle-overlaps-rectangle-p 12 5 3 0 0 10 10))
  (is (not (rl:circle-overlaps-rectangle-p 14 5 3 0 0 10 10)))
  (is (near 5 (rl:lerp 0 10 0.5)))
  (is (near 0 (rl:vec3-x (rl:transform-point (rl:mat4* (rl:mat4-invert (rl:mat4-translate 3 4 5)) (rl:mat4-translate 3 4 5))
                                             (rl:vec3 0 0 0))))))

(defvar *window*)
(defvar *body*)
(defun body () (funcall *body*))

(defun frames (&rest events)
  "Send each of EVENTS, lists of events, in a frame of its own."
  (dolist (each (or events '(()))) (apply #'rl:frame *window* 'body each)))

(defmacro with-frames ((&optional (width 400) (height 300)) body &body steps)
  "Run STEPS with an offscreen window whose frames are drawn by the form BODY."
  `(let ((*window* (rl:make-offscreen-window ,width ,height)) (*body* (lambda () (rl:clear rl:+black+) ,body)))
     (frames () () ())
     ,@steps))

(defmacro in-frame (&body forms)
  "Draw a frame and return what FORMS do at its end. What a user interface and a
layout remember belongs to the window, so that is where to ask for it."
  `(let ((values '()))
     (rl:frame *window* (lambda () (body) (setf values (multiple-value-list (progn ,@forms)))))
     (values-list values)))

(test input-lasts-one-frame
  (let ((pressed 0) (down 0))
    (with-frames () (progn (when (rl:key-pressed-p :a) (incf pressed)) (when (rl:key-down-p :a) (incf down)))
      (frames '((:key-down :a)) () () '((:key-up :a)) ())
      (is (= 1 pressed))
      (is (= 3 down)))))

(test events-of-the-desktop-are-known
  (with-frames () nil
    (finishes (frames '((:resize 500 300 1.0) (:focus) (:exposed) (:mouse-move 5 5 1 1) (:mouse-down :left 2) (:mouse-up :left)
                        (:wheel 0 1) (:key-down :a) (:key-down :a t) (:key-up :a) (:text "a") (:drop-file "/a")
                        (:gamepad-added 4) (:gamepad-down 4 :south) (:gamepad-up 4 :south) (:gamepad-axis 4 :left-x 0.5)
                        (:gamepad-removed 4) (:focus-lost) (:close))))))

(test a-program-may-have-its-own-loop
  (let ((window (rl:make-offscreen-window 40 40)))
    (flet ((color (x y) (rl:pixel (rl:window-image window) x y)))
      (rl:begin-drawing window)
      (rl:with-drawing (window) (rl:clear rl:+white+))
      (rl:with-drawing (window)
        (rl:draw-rectangle 0 0 20 20 rl:+red+)
        (rl:with-clip (0 0 10 40) (rl:draw-rectangle 0 0 40 40 rl:+blue+)))
      (is (equal (list rl:+blue+ rl:+red+ rl:+white+) (list (color 5 5) (color 15 5) (color 30 30))))
      ;; What was drawn stays, and more goes on top.
      (rl:show-window window)
      (rl:with-drawing (window) (rl:draw-rectangle 30 30 5 5 rl:+green+))
      (is (equal (list rl:+blue+ rl:+green+) (list (color 5 5) (color 31 31))))
      (rl:begin-drawing window)
      (rl:with-drawing (window) (rl:clear rl:+black+))
      (is (= rl:+black+ (color 5 5))))
    (rl:post-event window '(:key-down :a))
    (rl:post-event window '(:sound-device-added))
    (rl:post-event window '(:text "a"))
    (is (equal '((:key-down :a) (:sound-device-added) (:text "a")) (rl:window-events window)))
    (is (null (rl:window-events window)))))

(test a-frame-may-keep-the-picture
  (let ((window (rl:make-offscreen-window 10 10)))
    (rl:frame window (lambda () (rl:clear rl:+red+)))
    (is (= rl:+red+ (rl:pixel (rl:frame window (lambda () (rl:clear rl:+blue+) (rl:keep-picture))) 5 5)))
    (is (= rl:+blue+ (rl:pixel (rl:frame window (lambda () (rl:clear rl:+blue+))) 5 5)))))

(test text-can-go-in-cells
  (flet ((left (character)
           (let ((image (rl:with-image (100 30)
                          (rl:clear rl:+white+)
                          (rl:draw-text character 0 0 rl:+black+ :font rl:*mono-font* :advance 11))))
             (loop for x below 100 when (loop for y below 30 thereis (/= rl:+white+ (rl:pixel image x y))) return x))))
    (is (= 33 (- (left "   |") (left "|")))))
  (rl:with-image (10 10) (is (near 33 (rl:draw-text "abc" 0 0 rl:+black+ :advance 11))))
  (is (rl:font-covers-p rl:*mono-font* #\ø))
  (is (not (rl:font-covers-p rl:*mono-font* (code-char #x4E00)))))

(test events-come-in-the-order-they-happened
  (let ((seen '()))
    (with-frames () (setf seen (rl:events))
      (let ((events '((:text "a") (:key-down :left) (:key-down :left t) (:text "ø") (:key-up :left))))
        (frames events)
        (is (equal events seen))
        (frames ())
        (is (null seen))))))

(test the-pointer-may-be-a-finger
  (let ((kind nil))
    (with-frames () (setf kind (rl:pointer-kind))
      (is (eq :mouse kind))
      (frames '((:mouse-move 5 5 0 0 :touch) (:mouse-down :left 1 :touch) (:mouse-up :left)))
      (is (eq :touch kind))
      (frames ())
      (is (eq :touch kind))
      (frames '((:mouse-move 6 6 1 1 :mouse)))
      (is (eq :mouse kind)))))

(test a-finger-that-is-lifted-is-nowhere
  (let ((at nil) (pressed 0))
    (with-frames () (progn (setf at (list (rl:mouse-x) (rl:mouse-y))) (when (rl:mouse-pressed-p) (incf pressed)))
      ;; The first event of a finger may come in a frame before the second.
      (frames '((:mouse-move 50 60 0 0 :touch)))
      (is (equal '(50.0 60.0) at))
      (frames '((:mouse-down :left 1 :touch 50 60) (:finger-down 1 50 60)))
      (is (equal '(50.0 60.0) at))
      (frames '((:mouse-up :left) (:finger-up 1)) ())
      (is (equal '(-1.0 -1.0) at))
      ;; Nor does one move that comes down where the last one was.
      (frames '((:mouse-down :left 1 :touch 50 60) (:mouse-up :left)))
      (is (equal '(50.0 60.0) at))
      (is (= 2 pressed)))))

(test all-fingers-are-known
  (with-frames () nil
    (frames '((:finger-down 7 10 20) (:finger-down 9 30 40)) '((:finger-move 9 31 41)))
    (is (equal '((7 10.0 20.0) (9 31.0 41.0)) (in-frame (rl:fingers))))
    (frames '((:finger-up 7)))
    (is (equal '((9 31.0 41.0)) (in-frame (rl:fingers))))
    (frames '((:background)))
    (is (null (in-frame (rl:fingers))))))

(test back-goes-back-or-closes
  (let ((popup t) (escapes 0) (window (rl:make-offscreen-window 40 40)))
    (flet ((draw () (when popup (rl:expect-back)) (when (rl:key-pressed-p :escape) (incf escapes))))
      (rl:frame window #'draw)
      (rl:frame window #'draw '(:back))
      (is (= 1 escapes))
      (is (not (rl::win-closing window)))
      (setf popup nil)
      (rl:frame window #'draw)
      (rl:frame window #'draw '(:back))
      (is (= 1 escapes))
      (is (rl::win-closing window)))))

(test one-frame-takes-no-more-than-it-can-tell
  (flet ((parts (events) (loop while events collect (multiple-value-bind (now later) (rl::split-events events)
                                                      (setf events later) now))))
    ;; A word that the keyboard on a screen corrects
    (is (equal '(((:key-down :backspace) (:key-up :backspace)) ((:key-down :backspace) (:key-up :backspace) (:text "the")))
               (parts '((:key-down :backspace) (:key-up :backspace) (:key-down :backspace) (:key-up :backspace) (:text "the")))))
    ;; Two quick taps
    (is (= 2 (length (parts '((:mouse-down :left 1) (:mouse-up :left) (:mouse-down :left 2) (:mouse-up :left))))))
    (is (null (parts '())))
    ;; A key that repeats itself
    (is (= 1 (length (parts '((:key-down :a t) (:key-down :a t))))))))

(test keys-go-by-what-is-printed-on-them
  (is (eq :a (rl::key-name 20 97)) "The key A of a French keyboard, where Q is on others.")
  (is (eq :ø (rl::key-name 51 #xF8)))
  (is (eq :semicolon (rl::key-name 51 59)))
  (is (eq :a (rl::key-name 4 #x444)) "A Russian keyboard still has Ctrl+A.")
  (is (eq :2 (rl::key-name 31 #xE9)) "A digit key with a letter on it.")
  (is (eq :left (rl::key-name 80 #x40000050))))

(test keys-tell-what-is-on-them-and-what-is-held
  (cffi:with-foreign-object (event :uint8 128)
    (flet ((key-down (scancode keycode modifiers)
             (setf (cffi:mem-ref event :uint32 0) #x300 (cffi:mem-ref event :uint32 24) scancode
                   (cffi:mem-ref event :uint32 28) keycode (cffi:mem-ref event :uint16 32) modifiers
                   (cffi:mem-ref event :uint8 37) 0)
             (rl::read-event event 1.0)))
      (is (equal '(:key-down :7 nil #\7 (:altgr)) (key-down 36 55 #x4000)))
      (is (equal '(:key-down :a nil #\a (:shift :ctrl)) (key-down 4 97 #x42)))
      (is (equal '(:key-down :left nil nil (:alt)) (key-down 80 #x40000050 #x200)))
      (is (equal '(:key-down :return nil nil ()) (key-down 40 13 #x1000)) "Num Lock is not held."))))

(test a-frame-can-wait-for-other-frames
  (let ((inner 0) (window (rl:make-offscreen-window 20 20)) (answer nil) (pressed :not-asked) (outer 0))
    (flet ((ask ()
             (rl:clear rl:+red+)
             (rl::apply-event rl::*input* '(:key-down :return))
             (when (= 3 (incf inner)) :yes)))
      (let ((image (rl:frame window (lambda ()
                                      (incf outer)
                                      (rl:clear rl:+black+)
                                      (rl:with-transform (:x 10 :y 0)
                                        (rl:draw-rectangle 0 0 5 5 rl:+white+)
                                        (setf answer (rl:frames-until #'ask))
                                        (rl:draw-rectangle 0 10 5 5 rl:+green+))
                                      (setf pressed (rl:key-pressed-p :return))))))
        (is (eq :yes answer))
        (is (= 3 inner))
        (is (= 1 outer))
        (is (not pressed) "The frame saw the key that ended the waiting.")
        (is (= rl:+black+ (rl:pixel image 2 2)) "What the frames inside drew is still there.")
        (is (= rl:+white+ (rl:pixel image 12 2)) "What was drawn before the waiting is lost.")
        (is (= rl:+green+ (rl:pixel image 12 12)))))
    (signals error (rl:frames-until (constantly t)))))

(test waiting-in-a-frame-ends-with-the-window
  (let ((answer :none))
    (rl:frame (rl:make-offscreen-window 20 20)
              (lambda () (setf answer (rl:frames-until (lambda () (rl:close-window) nil)))))
    (is (null answer))))

(defun mixed (sound frames &rest options)
  "The left samples of FRAMES pairs of what is heard of SOUND, mixed 100 at a time."
  (let ((rl::*voices* '()) (rl:*volume* 1.0))
    (apply #'rl:play-sound sound options)
    (loop repeat (ceiling frames 100)
          append (loop with mixed = (rl::mix-sound 100) for i below 100 collect (aref mixed (* 2 i))))))

(test a-stream-sounds-as-the-same-sound-made-at-once
  (flet ((wave (i) (* 0.5 (sin (* i 0.05)))))
    (dolist (size '(1 7 512))
      (let* ((made 0)
             (stream (rl:make-sound-stream
                      (lambda () (coerce (loop repeat size collect (wave made) do (incf made)) 'vector)))))
        (is (loop for sample in (mixed stream 2000) for i from 0 always (< (abs (- sample (wave i))) 1e-4))
            "In blocks of ~D." size)))))

(test a-stream-has-a-rate-and-an-end
  (let* ((block (make-array 100 :element-type '(signed-byte 16) :initial-element 16384)) (blocks 4)
         (heard (mixed (rl:make-sound-stream (lambda () (when (<= 0 (decf blocks)) block)) :rate 24000) 1200)))
    (is (every (lambda (sample) (= 0.5 sample)) (subseq heard 0 799)))
    (is (every #'zerop (subseq heard 800)))
    (is (null (rl:sound-seconds (rl:make-sound-stream (constantly nil))))))
  (let ((left-and-right (make-array 4 :element-type 'single-float :initial-contents '(1.0 0.0 1.0 0.0))))
    (is (every (lambda (sample) (= 1.0 sample))
               (mixed (rl:make-sound-stream (constantly left-and-right) :channels 2) 200)))))

(test voices-start-and-stop-while-sound-is-mixed
  ;; As the function of a stream may do when it ends.
  (let* ((rl::*voices* '()) (jingle (rl:tone 440 0.5)) (music (rl:tone 220 0.5)))
    (rl:play-sound (rl:make-sound-stream (lambda () (rl:play-sound jingle) (rl:stop-sound music) nil)))
    (rl:play-sound music :loop t)
    (rl::mix-sound 100)
    (is (rl:playing-p jingle))
    (is (not (rl:playing-p music)))
    (is (= 1 (length rl::*voices*)))))

(test a-stream-of-two-channels-wants-pairs
  (let ((rl::*voices* '()))
    (rl:play-sound (rl:make-sound-stream (constantly (vector 0.5)) :channels 2))
    (signals error (rl::mix-sound 100))
    (handler-bind ((error (lambda (condition) (declare (ignore condition)) (invoke-restart 'rl::end-sound))))
      (rl::mix-sound 100))
    (is (null rl::*voices*))))

(test a-file-may-have-brackets-in-its-name
  (flet ((path (name) (concatenate 'string (namestring (uiop:temporary-directory)) name)))
    (let ((picture (path "raclette test[1].png")) (font (path "raclette-test[wght].ttf"))
          (image (rl:generate-image 3 3 (constantly rl:+red+))))
      (unwind-protect
           (progn
             (rl:save-image image picture)
             (is (equalp (rl:image-pixels image) (rl:image-pixels (rl:load-image picture))))
             (with-open-file (out (rl::file-path font) :direction :output :if-exists :supersede :element-type '(unsigned-byte 8))
               (write-sequence (rl::read-file-bytes (rl::asset "JetBrainsMono-Regular.ttf")) out))
             (is (plusp (rl:text-width "a" :font (rl:load-font font)))))
        (dolist (file (list picture font)) (ignore-errors (delete-file (rl::file-path file))))))))

(test a-number-too-large-to-keep-is-not-read
  (is (= 1500 (rl::parse-number "1.5e3")))
  (signals error (rl::parse-number "1e3000000"))
  (signals error (rl::parse-number "1e-3000000")))

(defun try-font (octets)
  "Use the font in OCTETS as text does. Nil if it is no font; any other error is the caller's."
  (handler-case
      (let* ((font (rl:load-font octets)) (face (rl::font-typeface font)))
        (rl:text-width "Aé@g Å" :font font)
        (loop for char across "Aé@g;i" do (rl::rasterize-glyph face (rl::font-glyph font (char-code char)) 0.02 0.25))
        (dotimes (glyph 12 t) (rl::rasterize-glyph face glyph 0.02 0.25)))
    (rl:bad-font () nil)))

(test a-damaged-font-is-a-bad-font
  (let* ((good (rl::read-file-bytes (rl::asset "JetBrainsMono-Regular.ttf"))) (length (length good))
         (random (sb-ext:seed-random-state 11)) (start (get-internal-real-time)))
    (is-true (try-font good))
    (finishes
      (loop for end in (append (loop for i from 0 below 700 by 7 collect i) (loop for i from 700 below length by (floor length 60) collect i))
            do (try-font (subseq good 0 end))))
    (is-false (try-font (subseq good 0 400)))
    ;; One octet is another: in the list of tables, in the tables of numbers, and in the outlines. The first
    ;; four are ones that took seconds, or all the memory there is.
    (finishes
      (loop for (at to) in (append '((28599 51) (36500 51) (35648 52) (151 95))
                                   (loop repeat 500 collect (list (random 40000 random) (random 256 random))))
            do (let ((copy (copy-seq good)))
                 (setf (aref copy at) to)
                 (try-font copy))))
    (is (< (- (get-internal-real-time) start) (* 60 internal-time-units-per-second)))))

(defun png-file (width height depth kind data &optional transparency)
  "The contents of a PNG file that says it is WIDTH by HEIGHT, of DEPTH bits and colour type KIND, around DATA."
  (labels ((u32 (n) (loop for shift from 24 downto 0 by 8 collect (ldb (byte 8 shift) n)))
           (chunk (name contents)
             (let ((body (concatenate 'rl::u8-vector (map 'list #'char-code name) contents)))
               (append (u32 (length contents)) (coerce body 'list) (u32 (rl::crc32 body))))))
    (coerce (append (coerce rl::*png-signature* 'list)
                    (chunk "IHDR" (append (u32 width) (u32 height) (list depth kind 0 0 0)))
                    (when transparency (chunk "tRNS" transparency))
                    (chunk "IDAT" (rl::deflate (coerce data 'rl::u8-vector)))
                    (chunk "IEND" '()))
            'rl::u8-vector)))

(test a-damaged-picture-is-a-bad-image
  (let* ((good (rl::encode-png (rl:generate-image 9 9 (lambda (x y) (rl:rgba (* 20 x) (* 20 y) 100 (* 15 (+ x y)))))))
         (random (sb-ext:seed-random-state 5)))
    (flet ((try (octets) (handler-case (rl::decode-png octets) (rl:bad-image () nil))))
      (is (= 9 (rl:image-width (try good))))
      (finishes (dotimes (end (length good)) (try (subseq good 0 end))))
      (finishes (dotimes (i 2000)
                  (let ((copy (copy-seq good)))
                    (setf (aref copy (random (length copy) random)) (random 256 random))
                    (try copy))))))
  ;; A file of a few octets does not get the room it says it needs.
  (signals rl:bad-image (rl::decode-png (png-file 30000 30000 8 2 '(0 0 0 0))))
  (signals rl:bad-image (rl::decode-png (png-file 1000 40000 8 2 '(0 0 0 0))))
  (signals rl:bad-image (rl::decode-png (png-file 1 1 3 0 '(0 0))))
  (signals rl:bad-image (rl::decode-png (png-file 1 1 16 3 '(0 0 0))))
  ;; A colour that stands for nothing, and is cut short, is left out.
  (is (= (rl:rgba 10 20 30) (rl:pixel (rl::decode-png (png-file 1 1 8 2 '(0 10 20 30) '(0 10))) 0 0))))

(test the-colour-that-stands-for-nothing-has-sixteen-bits
  (let ((image (rl::decode-png (png-file 2 1 16 0 '(0 #x5A #x36 #x5A #x37) '(#x5A #x37)))))
    (is (= 255 (rl:alpha (rl:pixel image 0 0))))
    (is (= 0 (rl:alpha (rl:pixel image 1 0))))))

(defun wav-file (rate samples &key (before '()) (format 1) (more '()))
  "The contents of a WAV file of one channel and 16 bits. BEFORE goes in front of its fmt chunk, MORE at the end of it."
  (labels ((le (n size) (loop for i below size collect (ldb (byte 8 (* 8 i)) n)))
           (tag (name) (map 'list #'char-code name)))
    (let ((body (append (tag "WAVE") before
                        (tag "fmt ") (le (+ 16 (length more)) 4)
                        (le format 2) (le 1 2) (le rate 4) (le (* 2 rate) 4) (le 2 2) (le 16 2) more
                        (tag "data") (le (* 2 (length samples)) 4) (loop for sample in samples append (le sample 2)))))
      (coerce (append (tag "RIFF") (le (length body) 4) body) 'rl::u8-vector))))

(test a-damaged-sound-is-a-bad-sound
  (flet ((try (octets) (handler-case (rl::decode-wav octets) (rl:bad-sound () nil)))
         (cuts (octets) (loop for end below (length octets) collect (subseq octets 0 end))))
    (is (= (* 2 48000) (length (rl::sound-samples (try (wav-file 8000 (loop repeat 8000 collect 1000)))))))
    ;; A chunk before the format, and the long form of the format, with the real one at its end.
    (let ((later (wav-file 8000 '(1 2 3 4) :before (append (map 'list #'char-code "LIST") '(4 0 0 0 1 2 3 4))))
          (long (wav-file 8000 '(1 2 3 4) :format #xFFFE :more (append '(22 0 16 0 1 0 0 0 1 0) (loop repeat 14 collect 0)))))
      (is-true (try later))
      (is-true (try long))
      (finishes (mapc #'try (cuts later)))
      (finishes (mapc #'try (cuts long))))
    (signals rl:bad-sound (rl::decode-wav (wav-file 0 '(1 2 3 4))))
    ;; A file with no samples is 44 octets, and is a sound.
    (let ((nothing (try (wav-file 8000 '()))))
      (is (zerop (length (rl::sound-samples nothing))))
      (finishes (let ((window (rl:make-offscreen-window 20 20)))
                  (dotimes (i 3) (rl:frame window (lambda () (rl:play-sound nothing)))))))))

(test a-tab-and-the-end-of-a-line-from-windows-are-no-boxes
  (flet ((drawn (string) (rl:image-pixels (rl:with-image (200 60) (rl:clear rl:+white+) (rl:draw-text string 5 5 rl:+black+)))))
    (is (equalp (drawn "a    b") (drawn (format nil "a~Cb" #\Tab))))
    (is (equalp (drawn (format nil "a~%b")) (drawn (format nil "a~C~%b" #\Return))))
    (is (zerop (rl:text-width (string #\Return))))))

(test a-glyph-too-large-for-the-atlas-is-made-smaller-and-drawn-larger
  ;; With a hundred units to the em, where Inter has 2048, every glyph is twenty times as large.
  (let* ((face (rl::copy-typeface (rl::font-typeface rl:*font*))) (font (rl::%make-font "large" face))
         (window (rl:make-offscreen-window 1600 1600)))
    (setf (rl::typeface-units face) 100)
    (let ((image (rl:frame window (lambda () (rl:clear rl:+white+) (rl:draw-text "W" 0 0 rl:+black+ :size 60 :font font)))))
      (is (< 1023 (loop for x below 1600 count (loop for y below 1600 by 5 thereis (< (rl:red (rl:pixel image x y)) 128)))))
      (is-false (rl::atlas-full (rl::win-atlas window)))))
  (multiple-value-bind (cover width height left top shrunk)
      (rl::rasterize-glyph (rl::font-typeface rl:*font*) (rl::font-glyph rl:*font* (char-code #\W)) 0.05 0 30)
    (declare (ignore left top))
    (is (= (length cover) (* width height)))
    (is (<= (max width height) 30))
    (is (= 4 shrunk)))
  (let ((rl::*atlas* (rl::make-atlas)))
    ;; What can never be there does not have the atlas emptied, and while it is full, what has a place keeps it.
    (is (null (rl::atlas-place rl::*atlas* 2000 10)))
    (is-false (rl::atlas-full rl::*atlas*))
    (setf (rl::atlas-full rl::*atlas*) t)
    (let ((sprites (rl::font-sprites rl:*font*)))
      (is (eq (rl::glyph-sprite sprites rl:*font* 65 20 0) (rl::glyph-sprite sprites rl:*font* 65 20 0))))))

(test the-places-in-an-image-are-any-numbers
  (let ((image (rl:make-image 4.2 2.6 :color rl:+red+)) (target (rl:make-image 8 8)))
    (is (equal '(4 3) (list (rl:image-width image) (rl:image-height image))))
    (setf (rl:pixel image 1.7 0.2) rl:+blue+)
    (is (= rl:+blue+ (rl:pixel image 1 0)))
    (is (= rl:+blue+ (rl:pixel image 1.2 0.9)))
    (is (= rl:+blank+ (rl:pixel image -0.5 0)))
    (is (= rl:+blue+ (rl:pixel (rl:crop-image image 0.6 0.4 2.0 2.0) 0 0)))
    (rl:blit image target 2.4 1.6)
    (is (= rl:+blue+ (rl:pixel target 3 2)))
    (is (= 8 (rl:image-width (rl:resize-image image 8.0 6.0))))
    (is (zerop (length (rl:image-pixels (rl:resize-image image 0 0)))))))

(test a-matrix-of-rows-that-depend-on-each-other-has-no-inverse
  ;; Of nothing, rounding leaves a little, which is not a number to divide by.
  (signals division-by-zero (rl:mat4-invert (rl:mat4 1 2 3 4  5 6 7 8  9 10 11 12  13 14 15 16)))
  (signals division-by-zero (rl:mat4-invert (rl:mat4* (rl:mat4-rotate 30 (rl:vec3 1 2 3)) (rl:mat4-scale 1 1 0))))
  ;; A camera far from what it looks at, with something near it in view, loses most of its digits and has one.
  (flet ((camera (near far &rest eye)
           (rl:mat4* (rl:mat4-perspective 60 1.5 near far) (rl:mat4-look-at (apply #'rl:vec3 eye) (rl:vec3 0 0 0) (rl:vec3 0 1 0)))))
    (finishes (rl:mat4-invert (camera 0.001 100000 9000 4000 7000)))
    (let* ((matrix (camera 0.1 1000 9 4 7)) (back (rl:mat4* (rl:mat4-invert matrix) matrix)))
      (is (every (lambda (i) (near (if (zerop (mod i 5)) 1 0) (aref back i) 0.01)) '(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15)))))
  (is (= -1e7 (aref (rl:mat4-invert (rl:mat4-translate 1e7 1e7 1e7)) 12)))
  (is (near 1e30 (aref (rl:mat4-invert (rl:mat4-scale 1e-30 1 1)) 0) 1e24)))

(test two-lines-that-lie-on-each-other-meet
  (flet ((meet (&rest numbers) (multiple-value-list (apply #'rl:segment-intersection numbers))))
    (is (equal '(5.0 0.0) (meet 0 0 10 0  5 0 20 0)))
    (is (equal '(5.0 0.0) (meet 0 0 10 0  20 0 5 0)))
    (is (equal '(10.0 0.0) (meet 0 0 10 0  10 0 20 0)))
    (is (equal '(nil) (meet 0 0 10 0  11 0 20 0)))
    (is (equal '(nil) (meet 0 0 10 0  0 1 10 1)))
    ;; A line may be a point.
    (is (equal '(5.0 0.0) (meet 5 0 5 0  0 0 10 0)))
    (is (equal '(5.0 0.0) (meet 0 0 10 0  5 0 5 0)))
    (is (equal '(nil) (meet 5 1 5 1  0 0 10 0)))
    (is (equal '(5.0 5.0) (meet 5 5 5 5  5 5 5 5)))
    (is (equal '(5.0 5.0) (meet 0 0 10 10  0 10 10 0))))
  ;; Whole numbers go in, and no fractions come out.
  (is (typep (rl:lerp 0 10 1/3) 'single-float))
  (is (typep (rl:remap 5 0 10 0 1) 'single-float)))

(defun lit (image)
  "How many pixels of IMAGE are not black."
  (count-if (lambda (pixel) (/= pixel rl:+black+)) (rl:image-pixels image)))

(test what-is-far-off-in-space-is-drawn-right
  ;; A line that ends a thousand units outside the picture is whole in it.
  (let ((image (rl:with-image (200 150)
                 (rl:clear rl:+black+)
                 (rl:with-camera-3d ((rl:make-camera)) (rl:draw-line-3d (rl:vec3 -1000 0 0) (rl:vec3 1000 0 0) rl:+white+)))))
    (is (< 150 (loop for x below 200 count (loop for y below 150 thereis (/= rl:+black+ (rl:pixel image x y)))))))
  ;; What is farther off than the camera sees is not drawn.
  (flet ((cube (far)
           (lit (rl:with-image (200 150)
                  (rl:clear rl:+black+)
                  (rl:with-camera-3d ((rl:make-camera :far far)) (rl:draw-cube (rl:vec3 -30 -30 -30) 5 5 5 rl:+red+))))))
    (is (zerop (cube 20)))
    (is (plusp (cube 1000))))
  ;; A triangle that reaches four million pixels away keeps its shape.
  (let ((image (rl:with-image (100 100)
                 (rl:clear rl:+black+)
                 (rl:with-transform (:scale 1000000) (rl:draw-triangle 0 0 4 0 4 2 rl:+red+)))))
    (is (= rl:+red+ (rl:pixel image 80 30)))
    (is (= rl:+black+ (rl:pixel image 80 50))))
  ;; A camera straight above what it looks at sees it.
  (is (= rl:+red+ (rl:pixel (rl:with-image (200 150)
                              (rl:clear rl:+black+)
                              (rl:with-camera-3d ((rl:make-camera :position (rl:vec3 0 10 0)))
                                (rl:draw-cube (rl:vec3 0 0 0) 2 2 2 rl:+red+)))
                            100 75))))

(test a-filter-and-a-clip-and-a-replacement
  ;; Through a filter that is half clear, half of what is there is as it was; through a clear one, all of it.
  (let ((image (rl:with-image (30 20)
                 (rl:clear (rl:rgba 100 100 100))
                 (rl:with-blend (:multiply)
                   (rl:draw-rectangle 0 0 10 20 (rl:rgba 255 255 255 128))
                   (rl:draw-rectangle 10 0 10 20 (rl:rgba 128 128 128))
                   (rl:draw-rectangle 20 0 10 20 (rl:rgba 255 0 0 0))))))
    (is (near 100 (rl:red (rl:pixel image 5 5)) 1))
    (is (near 50 (rl:red (rl:pixel image 15 5)) 1))
    (is (= (rl:rgba 100 100 100) (rl:pixel image 25 5))))
  ;; Text is in an atlas of clear white, and has no bright box around each letter.
  (let ((image (rl:with-image (60 30)
                 (rl:clear (rl:rgba 100 100 100))
                 (rl:with-blend (:multiply) (rl:draw-text "o" 20 2 rl:+black+ :size 24)))))
    (is (= (rl:rgba 100 100 100) (rl:pixel image 27 16)) "The middle of the letter.")
    (is (every (lambda (pixel) (<= (rl:red pixel) 100)) (rl:image-pixels image))))
  ;; A clip in something that is turned is the upright rectangle around it.
  (let ((image (rl:with-image (100 100)
                 (rl:clear rl:+black+)
                 (rl:with-transform (:x 50 :y 50 :rotation 45)
                   (rl:with-clip (-10 -10 20 20) (rl:draw-rectangle -30 -30 60 60 rl:+red+))))))
    (is (equal (list rl:+red+ rl:+red+ rl:+black+) (list (rl:pixel image 50 50) (rl:pixel image 50 38) (rl:pixel image 50 30)))))
  ;; A clear image that is turned replaces what is there, as an upright one does.
  (is (= rl:+blank+ (rl:pixel (rl:with-image (40 40)
                                (rl:clear rl:+red+)
                                (rl:with-blend (:replace) (rl:draw-image (rl:make-image 20 20) 10 10 :rotation 10)))
                              20 22)))
  (finishes (rl:with-image (20 20) (rl:draw-image (rl:make-image 0 0) 1 1 :width 5 :height 5))))

(test shapes-in-space-take-what-they-are-given
  (finishes (rl:with-image (100 100)
              (rl:with-camera-3d ((rl:make-camera))
                (rl:draw-sphere (rl:vec3 0 0 0) 2 rl:+red+ :slices 0 :rings 0)
                (rl:draw-cylinder (rl:vec3 4 0 0) 1 1 2 rl:+red+ :slices 0)
                (rl:draw-cylinder (rl:vec3 4 0 0) 1 1 2 rl:+red+ :slices 1)
                ;; A mesh that does not say where in an image its points are.
                (rl:draw-mesh (rl:make-mesh (list (rl:vec3 0 0 0) (rl:vec3 1 0 0) (rl:vec3 0 1 0)) '(0 1 2)) rl:+white+
                              :image (rl:make-image 4 4 :color rl:+red+)))))
  ;; The direction of a ray may be of any length, and the distance is counted in it.
  (is (near 4.5 (rl:ray-hits-sphere (rl:vec3 0 0 10) (rl:vec3 0 0 -2) (rl:vec3 0 0 0) 1)))
  (is (null (rl:ray-hits-sphere (rl:vec3 0 0 10) (rl:vec3 0 0 -2) (rl:vec3 1.5 0 0) 1)))
  (is (near 4.5 (rl:ray-hits-cube (rl:vec3 0 0 10) (rl:vec3 0 0 -2) (rl:vec3 0 0 0) 2 2 2)))
  (let ((camera (rl:make-camera)))
    (rl:orbit-camera camera :zoom 0)
    (finishes (rl:orbit-camera camera :turn 10))
    (is (< 0 (rl:v-length (rl:v- (rl:camera-position camera) (rl:camera-target camera))) 0.01)))
  ;; In a file of two parts, each with its three points and a triangle counted from the end.
  (uiop:with-temporary-file (:stream out :pathname path :type "obj")
    (format out "v 0 0 0~%v 1 0 0~%v 0 1 0~%f -3 -2 -1~%v 5 0 0~%v 6 0 0~%v 5 1 0~%f -3 -2 -1~%")
    (close out)
    (let ((mesh (rl:load-mesh path)))
      (is (= 6 (length (rl::mesh-points mesh))))
      (is (equal '(0 1 2 3 4 5) (sort (coerce (rl::mesh-triangles mesh) 'list) #'<)))
      (is (near 5 (reduce #'min (subseq (rl::mesh-points mesh) 3) :key #'rl:vec3-x))))))

(test an-outline-as-thick-as-its-shape-is-the-shape
  (flet ((ink (draw) (ink-area draw)))
    (let ((whole (ink (lambda () (rl:draw-circle 50 50 10 rl:+black+)))))
      (is (near (* pi 100) whole 10))
      (is (= whole (ink (lambda () (rl:draw-circle 50 50 10 rl:+black+ :outline 19)))))
      (is (= whole (ink (lambda () (rl:draw-circle 50 50 10 rl:+black+ :outline 20)))))
      (is (< 200 (ink (lambda () (rl:draw-circle 50 50 10 rl:+black+ :outline 5))) 250)))
    (is (near 2000 (ink (lambda () (rl:draw-rectangle 0 40 100 20 rl:+black+ :outline 40))) 4))
    (is (near 2000 (ink (lambda () (rl:draw-rectangle 0 40 100 20 rl:+black+ :outline 15 :radius 4))) 30))
    (is (near (* pi 30 10) (ink (lambda () (rl:draw-ellipse 50 50 30 10 rl:+black+ :outline 25))) 8))
    ;; One that is thinner is a line still.
    (is (near (- 2000 (* 96 16)) (ink (lambda () (rl:draw-rectangle 0 40 100 20 rl:+black+ :outline 2))) 4))))

(test a-shape-thinner-than-a-pixel-is-fainter
  ;; How dark a pixel is depends on where in it the shape is, so it is tried in four places.
  (flet ((ink (draw) (ink-area draw))
         (mean (draw) (/ (loop for y in '(50 50.25 50.5 50.75) sum (ink-area (lambda () (funcall draw y)))) 4)))
    (is (near 16 (mean (lambda (y) (rl:draw-triangle 10 y 90 y 90 (+ y 0.4) rl:+black+))) 5))
    (is (near 20 (mean (lambda (y) (rl:draw-rectangle 10 y 80 0.25 rl:+black+ :radius 0.1))) 5))
    (is (> 2 (ink (lambda () (rl:draw-circle 50 50 40 rl:+black+ :start 0 :end 0.01)))))
    ;; A small one that is as high as it is wide is not.
    (is (near 2.25 (ink (lambda () (rl:draw-polygon 50 50 4 1.06 rl:+black+))) 0.6))))

(test a-clear-shape-replaces-what-is-there
  (flet ((left (draw) (rl:pixel (rl:with-image (40 40) (rl:clear rl:+red+) (rl:with-blend (:replace) (funcall draw))) 20 20)))
    (is (= rl:+blank+ (left (lambda () (rl:draw-circle 20 20 10 rl:+blank+)))))
    (is (= rl:+blank+ (left (lambda () (rl:draw-rectangle 10 10 20 20 rl:+blank+ :radius 4)))))
    (is (= rl:+blank+ (left (lambda () (rl:draw-triangle 5 5 35 5 20 35 rl:+blank+)))))
    (is (= rl:+blank+ (left (lambda () (rl:draw-line 5 20 35 20 rl:+blank+ :thickness 6)))))
    ;; Where it is drawn over what is there, it is nothing.
    (is (= rl:+red+ (rl:pixel (rl:with-image (40 40) (rl:clear rl:+red+) (rl:draw-circle 20 20 10 rl:+blank+)) 20 20)))))

(test a-rectangle-may-go-left-and-up-and-a-line-there-and-back
  (flet ((drawn (draw) (rl:image-pixels (rl:with-image (80 60) (rl:clear rl:+white+) (funcall draw)))))
    (is (equalp (drawn (lambda () (rl:draw-rectangle 20 20 30 20 rl:+black+ :radius 5)))
                (drawn (lambda () (rl:draw-rectangle 50 40 -30 -20 rl:+black+ :radius 5)))))
    (is (equalp (drawn (lambda () (rl:draw-rectangle 20 20 30 20 rl:+black+ :radius '(8 0 4 0))))
                (drawn (lambda () (rl:draw-rectangle 50 40 -30 -20 rl:+black+ :radius '(8 0 4 0))))))
    (is (equalp (drawn (lambda () (rl:draw-lines '(10 30 70 30) (rl:rgba 0 0 0 128) :thickness 4)))
                (drawn (lambda () (rl:draw-lines '(10 30 70 30) (rl:rgba 0 0 0 128) :thickness 4 :closed t)))))))

(test mistyped-events-are-errors
  (signals error (with-frames () nil (frames '((:mouse-wheel 0 1))))))

(test jobs-wait-for-the-window-on-the-desktop
  (let ((ran nil))
    (rl:call-in-window (lambda () (setf ran t)))
    (unwind-protect (progn (rl:with-image (10 10) (rl:clear rl:+black+))
                           (is (not ran) "A frame in memory ran what was meant for the window on the desktop."))
      (setf rl::*jobs* '()))))

(test errors-leave-the-window-usable
  (let ((fail t))
    (with-frames () (when fail (rl:with-clip (0 0 10 10) (rl:with-transform (:x 5) (setf fail :now)))) (is (eq fail :now)))
    (setf fail nil)
    (with-frames () (when fail (error "no"))
      (setf fail t)
      (handler-bind ((error (lambda (condition) (declare (ignore condition)) (invoke-restart 'rl:skip-frame)))) (frames ()))
      (setf fail nil)
      (finishes (frames ())))))

;;; Interface

(in-suite interface)

(defun click-at (x y)
  (frames `((:mouse-move ,x ,y)) '((:mouse-down :left)) '((:mouse-up :left)) ()))

(defmacro where (place)
  "Remember where the last widget is, in PLACE: (x y), its middle."
  `(multiple-value-bind (x y width height) (ui:item-rectangle)
     (setf ,place (list (round (+ x (/ width 2))) (round (+ y (/ height 2)))))))

(test button-answers-once
  (let ((clicks 0) at)
    (with-frames () (ui:with-ui () (ui:window ("w" :x 10 :y 10) (when (ui:button "Press") (incf clicks)) (where at)))
      (apply #'click-at at)
      (is (= 1 clicks))
      (click-at 390 290)
      (is (= 1 clicks))
      ;; Released elsewhere, it does not count.
      (frames (list (list* :mouse-move at)) '((:mouse-down :left)) '((:mouse-move 390 290)) '((:mouse-up :left)))
      (is (= 1 clicks)))))

(defun touch (x y &key (to-x x) (to-y y) (frames 6) (hold 0))
  "Put a finger down at X, Y, let it rest for HOLD frames, move it in FRAMES frames to TO-X, TO-Y, and lift it."
  (frames `((:mouse-down :left 1 :touch ,x ,y)))
  (dotimes (i hold) (frames ()))
  (unless (and (= x to-x) (= y to-y))
    (loop for i from 1 to frames
          do (frames `((:mouse-move ,(rl:lerp x to-x (/ i frames)) ,(rl:lerp y to-y (/ i frames))
                                    ,(/ (- to-x x) frames) ,(/ (- to-y y) frames) :touch)))))
  (frames '((:mouse-up :left)) ()))

(test a-finger-scrolls-and-taps
  (let ((clicks '()) (value 50) at slider)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 400 :height 300 :fixed t :title-bar nil)
            (dotimes (i 30)
              (when (ui:button (format nil "Button ~D" i)) (push i clicks))
              (when (= i 3) (where at)))
            (ui:slider "Value" value 0 100)
            (where slider)))
      (apply #'touch at)
      (is (equal '(3) clicks))
      (let ((before (second at)))
        ;; What the finger moves over does not click.
        (touch (first at) (second at) :to-y (- (second at) 60))
        (is (equal '(3) clicks))
        (is (<= 45 (- before (second at))) "It scrolled, and goes on for a while.")
        (dotimes (i 200) (frames ()))
        (let ((still (second at)))
          (frames () ())
          (is (= still (second at)) "In the end it is still.")))
      ;; A slider is pulled sideways, and scrolled over up and down.
      (loop until (< (second slider) 280) do (touch 200 250 :to-y 100) (dotimes (i 200) (frames ())))
      (touch (first slider) (second slider) :to-x (- (first slider) 60))
      (is (< value 50))
      (let ((now value))
        (touch (first slider) (second slider) :to-y (+ (second slider) 40))
        (is (= now value))))))

(test a-long-press-is-the-right-button
  (let ((clicks 0) (menus 0) at)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 200)
            (ui:selectable "Thing" nil)
            (when (ui:item-clicked-p) (incf clicks))
            (when (ui:item-clicked-p :right) (incf menus))
            (where at)))
      (touch (first at) (second at) :hold 60)
      (is (= 1 menus))
      (touch (first at) (second at) :hold 5)
      (is (= 1 menus)))))

(test text-is-asked-for-where-it-is-edited
  (let ((name "") (number 1) at other)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 200)
            (ui:text-field "Name" name) (where at)
            (ui:number-field "Number" number) (where other)))
      (flet ((asked () (getf (rl::offscreen-settings (rl::win-backend *window*)) :text)))
        (is (null (asked)))
        (apply #'touch at)
        (is (eq :text (fifth (asked))))
        (apply #'touch other)
        (is (eq :number (fifth (asked))))
        ;; Whoever puts the keyboard away is done.
        (frames '((:keyboard-hidden)) ())
        (is (null (asked)))))))

(test windows-stay-on-a-small-screen
  (let ((ui:*style* (append ui:*touch-sizes* ui:*style*)) place)
    (with-frames (200 300)
        (ui:with-ui ()
          (ui:window ("large" :x 100 :y 250 :width 500 :height 100) (ui:text "a")
            (setf place (list (raclette.ui::pane-x raclette.ui::*pane*) (raclette.ui::pane-y raclette.ui::*pane*)
                              (raclette.ui::pane-width raclette.ui::*pane*)))))
      (is (equal '(0.0 200.0 200.0) place)))))

(test disabled-does-nothing
  (let ((clicks 0) at)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10) (ui:with-disabled () (when (ui:button "Press") (incf clicks))) (where at)))
      (apply #'click-at at)
      (is (= 0 clicks)))))

(test checkbox-changes-its-place
  (let ((thing (list nil)) at)
    (with-frames () (ui:with-ui () (ui:window ("w" :x 10 :y 10) (ui:checkbox "On" (first thing)) (where at)))
      (apply #'click-at at)
      (is (first thing))
      (apply #'click-at at)
      (is (not (first thing))))))

(test places-are-evaluated-once
  (let ((boxes (vector nil nil)) (i 0) (open (vector t t)) (j 0) at)
    (with-frames ()
        (ui:with-ui ()
          (setf i 0 j 0)
          (ui:window ("w" :x 10 :y 10 :open (aref open (1- (incf j))))
            (ui:checkbox "On" (aref boxes (1- (incf i))))
            (where at)))
      (apply #'click-at at)
      (is (equalp #(t nil) boxes))
      (is (= 1 i))
      (is (= 1 j)))))

(test each-window-has-its-own-interface
  (flet ((draw () (ui:with-ui () (ui:window ("w" :x 10 :y 10 :width 100 :height 80) (ui:text "Here")))))
    (let ((one (rl:make-offscreen-window 300 200)) (two (rl:make-offscreen-window 300 200)) (clicks 0))
      (dotimes (i 3) (rl:frame one #'draw))
      ;; Had the second window known of the first one's, this would be the same window twice in a frame.
      (finishes (rl:frame two #'draw))
      ;; Moving the window in one leaves it where it was in the other.
      (rl:frame one #'draw '(:mouse-move 60 20))
      (rl:frame one #'draw '(:mouse-down :left))
      (rl:frame one #'draw '(:mouse-move 160 120))
      (rl:frame one #'draw '(:mouse-up :left))
      (flet ((button () (ui:with-ui () (ui:window ("w") (when (ui:button "Press" :width :fill) (incf clicks))))))
        (dolist (window (list one two))
          (dolist (events '(((:mouse-move 60 55)) ((:mouse-down :left)) ((:mouse-up :left)) ()))
            (apply #'rl:frame window #'button events))))
      (is (= 1 clicks) "The button was clicked in ~D of two windows, of which one was moved away." clicks))))

(test slider-follows-the-mouse
  (let ((value 0) at)
    (with-frames () (ui:with-ui () (ui:window ("w" :x 10 :y 10 :width 300 :height 100) (ui:slider "Value" value 0 100) (where at)))
      (frames (list (list* :mouse-move at)) '((:mouse-down :left)) ())
      (is (< 10 value 95))
      (is (integerp value))
      (frames '((:mouse-move 390 30)) '((:mouse-up :left)))
      (is (= 100 value)))))

(defun key (key &rest modifiers)
  (frames (append (loop for m in modifiers collect (list :key-down m)) (list (list :key-down key))))
  (frames (append (list (list :key-up key)) (loop for m in modifiers collect (list :key-up m)))))

(test text-can-be-edited
  (let ((text "abc") at (entered 0))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 100)
            (ui:text-field nil text)
            (when (ui:item-entered-p) (incf entered))
            (where at)))
      (apply #'click-at at)
      (key :end)
      (frames '((:text "dé")))
      (is (string= "abcdé" text))
      (key :backspace)
      (is (string= "abcd" text))
      (key :z :left-ctrl)
      (is (string/= "abcd" text))
      (key :a :left-ctrl)
      (frames '((:text "new")))
      (is (string= "new" text))
      (key :return)
      (is (= 1 entered)))))

(test combo-chooses
  (let ((value :b) at choices)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 100)
            (ui:combo nil value '(:a :b :c) :key (lambda (x) (push x choices) (string x)))
            (where at)))
      (apply #'click-at at)
      (frames () ())
      ;; The first choice is a little below the field.
      (click-at (first at) (+ (second at) 34))
      (is (eq :a value))
      (is (subsetp '(:a :b :c) choices)))))

(test a-combo-takes-a-vector-and-a-value-that-is-not-in-it
  (let ((value nil) at)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 100)
            (ui:combo nil value #("a" "b") :placeholder "Pick one")
            (where at)))
      (apply #'click-at at)
      (frames () ())
      (click-at (first at) (+ (second at) 34))
      (is (equal "a" value)))))

(test a-widget-that-is-disabled-while-held-lets-go
  (let ((busy nil) (went 0) (other 0) (value 0.5) go there slider)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300)
            (ui:with-disabled (busy)
              (when (ui:button "Go") (incf went))
              (where go)
              (ui:slider "s" value 0 1)
              (where slider))
            (when (ui:button "Other") (incf other))
            (where there)))
      (frames (list (list* :mouse-move go)) '((:mouse-down :left)))
      (setf busy t)
      (frames () '((:mouse-up :left)) ())
      (is (= 0 went))
      (apply #'click-at there)
      (is (= 1 other) "The mouse is free for other widgets.")
      ;; A slider that is disabled while it is dragged stays where it is.
      (setf busy nil)
      (frames (list (list* :mouse-move slider)) '((:mouse-down :left)))
      (setf busy t)
      (let ((before value))
        (frames (list (list :mouse-move (+ 40 (first slider)) (second slider))) '((:mouse-up :left)) ())
        (is (= before value))))))

(test a-list-that-goes-in-a-circle-can-be-an-id
  (let ((circle (list 1 2 3)))
    (setf (cdr (last circle)) circle)
    (is (integerp (ui:make-id circle)))
    (is (= (ui:make-id (list :row 1)) (ui:make-id (list :row 1))))
    (is (/= (ui:make-id (list :row 1)) (ui:make-id (list :row 2))))
    (with-frames ()
        (ui:with-ui () (ui:window ("w" :x 10 :y 10 :width 300 :height 250) (ui:inspect-object circle :label "circle" :open t)))
      (finishes (frames () ())))))

(test the-id-of-an-object-is-told-from-one-that-is-written
  (let ((object (make-hash-table)) (other (make-hash-table)))
    (is (minusp (ui:make-id object)))
    (is (typep (ui:make-id object) 'fixnum))
    (is (= (ui:make-id object) (ui:make-id object)))
    (is (/= (ui:make-id object) (ui:make-id other)))
    (is (minusp (ui:make-id "inside" (ui:make-id object))))
    (is (/= (ui:make-id "inside" (ui:make-id object)) (ui:make-id "inside" (ui:make-id other))))
    (is (minusp (ui:make-id (list :row object))))
    (is (minusp (ui:with-id (object) (ui:with-id ("row") (ui:make-id 7)))))
    (dolist (written (list "a" 7 -7 :a 'a #\a 1.5 (list :row 1 "b") (expt 2 40)))
      (is (not (minusp (ui:make-id written))) "~S" written))))

(test what-is-remembered-of-an-object-goes-and-of-a-name-stays
  (let ((object (make-hash-table)) (shown t) (open '()) (places '()))
    (flet ((later (frames)                ; the user interface, FRAMES later and then at its next round of forgetting
             (let ((ui raclette.ui::*ui*))
               (setf (raclette.ui::ui-frame ui) (1- (* 600 (ceiling (+ (raclette.ui::ui-frame ui) frames) 600)))))))
      (with-frames (300 200)
          (ui:with-ui ()
            (ui:window ("w" :x 0 :y 0 :width 300 :height 200)
              (setf open '())
              (when shown
                (ui:tree-node ("name") (push :name open))
                (where (getf places :name))
                (ui:with-id (object) (ui:tree-node ("object") (push :object open)))
                (where (getf places :object)))))
        (frames () ())
        ;; The second node moves down when the first opens.
        (click-at 14 (second (getf places :name)))
        (frames () ())
        (click-at 14 (second (getf places :object)))
        (frames () ())
        (is (equal '(:object :name) open))
        (is (= 2 (in-frame (hash-table-count (raclette.ui::ui-memory raclette.ui::*ui*)))))
        ;; Out of sight for a while, as in a tree that is collapsed, they are as they were.
        (setf shown nil)
        (frames () ())
        (in-frame (later 3000))
        (frames () ())
        (setf shown t)
        (frames () ())
        (is (equal '(:object :name) open))
        ;; For much longer, what the object had is gone, and it begins anew.
        (setf shown nil)
        (frames () ())
        (in-frame (later 40000))
        (frames () ())
        (is (= 1 (in-frame (hash-table-count (raclette.ui::ui-memory raclette.ui::*ui*)))))
        (setf shown t)
        (frames () ())
        (is (equal '(:name) open))))))

(test the-parts-of-a-window-are-not-the-widgets-in-it
  (let ((pressed '()) (places '()))
    (with-frames (600 500)
        (ui:with-ui ()
          (ui:window ("w" :x 50 :y 50 :width 300 :height 400)
            (dolist (direction '(:left :right))
              (when (ui:arrow-button direction) (push direction pressed))
              (where (getf places direction)))
            (dolist (id '(:close :title :collapse :corner :bottom :scrollbar))
              (when (ui:button (string-downcase id) :id id) (push id pressed))
              (where (getf places id)))))
      (let ((all '(:left :right :close :title :collapse :corner :bottom :scrollbar)))
        (dolist (id all)
          (destructuring-bind (x y) (getf places id)
            ;; The mouse moves a little while the button is down, which would resize the window by an edge.
            (frames `((:mouse-move ,x ,y)) '((:mouse-down :left)) `((:mouse-move ,(+ x 3) ,y)) '((:mouse-up :left)) ())))
        (is (equal all (reverse pressed)))
        (is (equal '(50.0 300.0) (in-frame (let ((pane (raclette.ui::find-window-pane "w")))
                                             (list (raclette.ui::pane-x pane) (raclette.ui::pane-width pane))))))))))

(test a-dialog-keeps-the-keyboard-from-what-is-behind-it
  (let ((name "") (deleted 0) field)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 20 :y 20 :width 300 :height 200)
            (ui:text-field "name" name)
            (where field)
            (when (ui:button "Delete all") (incf deleted))
            (when (ui:shortcut-p "F5") (ui:open-popup "Wait"))
            (ui:modal ("Wait") (ui:text "Please wait..."))))
      (apply #'click-at field)
      (frames '((:text "a")) ())
      (key :f5)
      (frames () ())
      (is (= 1 (in-frame (length (raclette.ui::ui-popups raclette.ui::*ui*)))))
      (frames '((:text "b")) () '((:text "cd")) ())
      (is (equal "a" name))
      ;; Nor are buttons behind it pressed, or reached with Tab and the arrows.
      (key :tab)
      (key :down)
      (key :space)
      (key :return)
      (is (= 0 deleted))
      (is (null (keyboard-at))))))

(test a-window-is-docked-where-no-docked-window-is-open
  (let ((open t))
    (with-frames (800 600)
        (ui:with-ui ()
          (ui:dock-space :layout '("a"))
          (when open (ui:window ("a") (ui:text "a")))
          (ui:window ("b" :x 100 :y 100 :width 200 :height 150) (ui:text "b")))
      (setf open nil)
      (frames () ())
      ;; By its title onto the target in the middle.
      (frames '((:mouse-move 200 110)) '((:mouse-down :left)) '((:mouse-move 300 200)) '((:mouse-move 400 300)) '((:mouse-up :left)) ())
      (is (equal '("a" "b") (in-frame (ui:dock-layout)))))))

(test a-number-larger-than-a-float-can-be-typed
  (is (null (raclette.ui::read-real "1e3000000")))
  (let ((value 1.0) at)
    (with-frames ()
        (ui:with-ui () (ui:window ("w" :x 10 :y 10 :width 300) (ui:drag "d" value) (where at)))
      (frames (list (list* :mouse-move at)) '((:mouse-down :left 2)) '((:mouse-up :left)) ())
      (finishes (frames '((:text "1e40")) ()))
      (is (= most-positive-single-float value)))))

(test menus-and-popups
  (let ((chosen nil) menu item)
    (with-frames ()
        (ui:with-ui ()
          (ui:main-menu-bar ()
            (ui:menu ("File")
              (when (ui:menu-item "Open") (setf chosen :open)) (where item))
            (where menu)))
      (is (null item))
      (apply #'click-at menu)
      (is (not (null item)))
      (apply #'click-at item)
      (is (eq :open chosen))
      (setf item nil)
      (frames () ())
      (is (null item) "The menu closes after a choice."))))

(test dock-keeps-its-tree
  (with-frames (800 600)
      (ui:with-ui ()
        (ui:dock-space :layout '(:row 0.3 ("a") (:column 0.5 ("b" "c") ("d"))))
        (dolist (name '("a" "b" "c" "d")) (ui:window (name) (ui:text name))))
    (is (equal '(:row 0.3 ("a") (:column 0.5 ("b" "c") ("d"))) (in-frame (ui:dock-layout))))
    ;; Drag what is between a and the rest.
    (frames '((:mouse-move 240 300)) '((:mouse-down :left)) '((:mouse-move 400 300)) '((:mouse-up :left)))
    (is (near 0.5 (second (in-frame (ui:dock-layout))) 0.02))
    (uiop:with-temporary-file (:pathname path)
      (let ((before (in-frame (ui:save-layout path) (ui:dock-layout))))
        (in-frame (ui:reset-ui) (ui:load-layout path))
        (frames ())
        (is (equal before (in-frame (ui:dock-layout))))))))

(test same-window-twice-is-an-error
  (signals error
    (with-frames () (ui:with-ui () (ui:window ("w")) (ui:window ("w"))) t)))

(test long-lists-draw-only-what-is-seen
  (let ((seen 0))
    (with-frames ()
        (ui:with-ui ()
          (setf seen 0)
          (ui:window ("w" :x 0 :y 0 :width 200 :height 200) (ui:do-visible (i 1000000) (incf seen) (ui:text "~D" i))))
      (is (< 3 seen 40)))))

(test rows-are-sorted
  (is (equal '((1 "b") (2 "a")) (ui:sort-rows '((2 "a") (1 "b")) '(0 . :up) #'first #'second)))
  (is (equal '((2 "a") (1 "b")) (ui:sort-rows '((2 "a") (1 "b")) nil #'first #'second))))

;;; The keyboard alone

(defun inside (&rest labels)
  "The id of the widget in the window LABELS begins with, inside what the rest name."
  (let ((id (raclette.ui::window-id (first labels)))) (dolist (label (rest labels) id) (setf id (ui:make-id label id)))))

(defun keyboard-at () (in-frame (raclette.ui::ui-keyboard raclette.ui::*ui*)))

(defun tab-to (&rest labels)
  "Press Tab until the keyboard is at the widget that LABELS lead to; return true if it gets there."
  (loop with id = (apply #'inside labels)
        repeat 150 thereis (eql id (keyboard-at))
        do (key :tab)))

(test the-demo-needs-no-mouse
  (let ((demo (raclette.ui::make-demo)) (style ui:*style*) (top "raclette.ui demo"))
    (flet ((now (slot) (slot-value demo (find-symbol (string slot) '#:raclette.ui)))
           (keys (&rest keys) (dolist (key keys) (key key) (frames () ())))
           (open-section (name) (is (tab-to top name)) (key :return) (frames ())))
      (unwind-protect
           (with-frames (300 240) (ui:with-ui () (ui:demo demo))
             ;; The menu bar, and back
             (keys :left-alt :down :down :return)
             (is (eq ui:*light-style* ui:*style*))
             (is (null (in-frame (ui:wants-keyboard-p))))
             ;; Buttons and choices
             (is (tab-to top "Buttons and choices" "Button"))
             (keys :space :right :return)
             (is (= 2 (now :clicks)))
             (is (tab-to top "Buttons and choices" "Checkbox"))
             (keys :space :right :space)
             (is (and (not (now :on)) (now :off)))
             (keys :down :return)
             (is (member (now :size) '(:small :medium :large)))
             (is (tab-to top "Buttons and choices" "Small"))
             (keys :space)
             (is (eq :small (now :size)))
             (is (tab-to top "Buttons and choices" "Combo"))
             (keys :return :down :down :return)
             (is (equal "Clojure" (now :language)))
             (is (eql (inside top "Buttons and choices" "Combo") (keyboard-at)) "The keyboard goes back to the combo.")
             (keys :return :escape)
             (is (eql (inside top "Buttons and choices" "Combo") (keyboard-at)))
             (is (tab-to top "Buttons and choices" "List" "Common Lisp" "Common Lisp"))
             (keys :down :return)
             (is (equal "Scheme" (now :language)))
             ;; Numbers
             (open-section "Numbers")
             (is (tab-to top "Numbers" "Whole numbers"))
             (keys :right :right :left)
             (is (= 13 (now :count)))
             (keys :return)
             (key :a :left-ctrl)
             (type-text "77")
             (keys :return)
             (is (= 77 (now :count)))
             (keys :right)
             (is (= 78 (now :count)) "The keyboard goes back to the slider.")
             (is (tab-to top "Numbers" '(:more "Buttons")))
             (keys :space)
             (is (= 4 (now :steps)))
             ;; Fields and colours
             (open-section "Text fields and colours")
             (is (tab-to top "Text fields and colours" "Name"))
             (type-text "Grace")
             (is (equal "Grace" (now :name)))
             (is (tab-to top "Text fields and colours" "Colour"))
             (keys :return)
             (key :a :left-ctrl)
             (type-text "102030")
             (is (= #x102030FF (now :color)))
             (keys :escape :escape)
             ;; Trees and tables
             (open-section "Trees and lists")
             (is (tab-to top "Trees and lists" "common-lisp" "defun"))
             (keys :down :space)
             (is (equal "defmacro" (now :chosen)))
             (is (tab-to top "Trees and lists" "common-lisp" "conditions"))
             (keys :right :down)
             (is (eql (inside top "Trees and lists" "common-lisp" "conditions" "handler-case") (keyboard-at)))
             (is (tab-to top "Trees and lists" "lines") "What scrolls can be scrolled.")
             (open-section "Tables and tabs")
             (is (tab-to top "Tables and tabs" "languages" "Clojure" :row))
             (keys :up :return)
             (is (equal "Scheme" (now :language)))
             (is (tab-to top "Tables and tabs" "tabs" "Closable"))
             (keys :delete)
             (is (not (now :closable)))
             ;; Popups
             (open-section "Popups")
             (is (tab-to top "Popups" "Menu"))
             (keys :return :down :return)
             (is (equal "copy" (now :dialog-answer)))
             (keys :return :up :right :space)
             (is (now :on) "Up from the first goes to the last, and right opens the menu in it.")
             (is (tab-to top "Popups" "Dialog"))
             (keys :return :right :return)
             (is (equal "cancel" (now :dialog-answer)))
             (is (eql (inside top "Popups" "Dialog") (keyboard-at)))
             (is (tab-to top "Popups" "Click me with the right button"))
             (key :f10 :left-shift)
             (keys :return)
             (is (= 0 (now :clicks)))
             (keys :escape)
             (is (null (keyboard-at))))
        (setf ui:*style* style)))))

(test arrows-in-the-menu-bar
  (let ((chosen nil))
    (with-frames ()
        (ui:with-ui ()
          (ui:main-menu-bar ()
            (ui:menu ("File") (when (ui:menu-item "Open") (setf chosen :open)))
            (ui:menu ("Edit")
              (ui:menu ("More") (when (ui:menu-item "Deep") (setf chosen :deep)))
              (when (ui:menu-item "Cut") (setf chosen :cut))))
          (ui:window ("w" :x 10 :y 60) (ui:button "Press")))
      (key :tab)
      (let ((before (keyboard-at)))
        (flet ((keys (&rest keys) (dolist (key keys) (key key) (frames () ()))))
          (keys :left-alt :down :right :down :return)
          (is (eq :cut chosen))
          (is (eql before (keyboard-at)) "After a choice the keyboard is where it was.")
          (keys :left-alt :right :down :right :return)
          (is (eq :deep chosen))
          (keys :left-alt :right :down :right :left :left :return)
          (is (eq :open chosen))
          (keys :left-alt :left-alt)
          (is (eql before (keyboard-at)))
          ;; Alt with another key is not for the menu.
          (key :x :left-alt)
          (frames () ())
          (is (eql before (keyboard-at))))))))

(test ctrl-tab-goes-between-windows
  (let ((pressed '()))
    (with-frames (600 400)
        (ui:with-ui ()
          (ui:dock-space :layout '(:row 0.5 ("a" "b") ("c")))
          (dolist (name '("a" "b" "c")) (ui:window (name) (when (ui:button "Press") (push name pressed)))))
      (dotimes (i 3)
        (key :tab :left-ctrl)
        (frames () () ())
        (key :space))
      (is (equal '("a" "b" "c") (sort (copy-list pressed) #'string<)) "Pressed ~S." pressed)
      (key :tab :left-ctrl :left-shift)
      (frames () () ())
      (key :space)
      (is (equal (third pressed) (first pressed))))))

(test arrows-scroll-long-lists
  (let ((chosen nil) (removed '()))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 200 :height 200)
            (ui:button "Above")
            (ui:child ("list" :height 100)
              (ui:do-visible (i 1000 :height 20) (when (ui:selectable (format nil "~D" i) nil :height 20) (setf chosen i))))
            (loop for name in '("x" "y" "z")
                  unless (member name removed :test #'string=)
                    do (when (ui:button name) (push name removed)) (ui:same-line))))
      (key :tab)
      (dotimes (i 60) (key :down))
      (key :return)
      (is (= 59 chosen))
      ;; After two pages that line is gone, and the keyboard is at one that is in view.
      (dotimes (i 2) (key :page-down) (dotimes (i 30) (frames ())))
      (key :return)
      (is (< 59 chosen 70))
      ;; When what has the keyboard goes away, what is beside it takes over.
      (is (tab-to "w" "y"))
      (key :return)
      (frames () ())
      (is (keyboard-at)))))

;;; Drag and drop

(defun drag-to (from to)
  "Drag with the mouse from the place FROM to the place TO, but do not let go."
  (frames (list (list* :mouse-move from)) '((:mouse-down :left))
          (list (list :mouse-move (+ 6 (first from)) (second from))) (list (list* :mouse-move to)) ()))

(test rows-can-be-put-in-another-order
  (let* ((demo (raclette.ui::make-demo)) (list "Drag and drop") (places '()) chosen)
    (flet ((planets () (raclette.ui::demo-planets demo))
           (drop () (frames '((:mouse-up :left)) ()))
           (place (i &optional (dy 0)) (destructuring-bind (x y) (nth i places) (list x (+ y dy))))
           (middle (stop) (list (round (+ 30 (raclette.ui::stop-x stop)))
                                (round (+ (raclette.ui::stop-y stop) (/ (raclette.ui::stop-height stop) 2))))))
      (with-frames (300 400)
          (ui:with-ui ()
            (ui:window ("w" :x 0 :y 0 :width 300 :height 400)
              (raclette.ui::demo-dragging demo)))
        (is (tab-to "w" list))
        (key :return)
        (setf places (in-frame (mapcar (lambda (name) (middle (raclette.ui::find-stop (inside "w" list name)))) (planets)))
              chosen (in-frame (middle (raclette.ui::find-stop (inside "w" list "Chosen: defun")))))
        ;; Mercury to below Earth
        (drag-to (place 0) (place 2 5))
        (is (equal "Mercury" (first (planets))) "Nothing moves before the button is let go.")
        (drop)
        (is (equal '("Venus" "Earth" "Mercury" "Mars" "Jupiter" "Saturn") (planets)))
        ;; Saturn to above Venus
        (drag-to (place 5) (place 0 -5))
        (drop)
        (is (equal '("Saturn" "Venus" "Earth" "Mercury" "Mars" "Jupiter") (planets)))
        ;; Called off
        (drag-to (place 5) (place 0 -5))
        (key :escape)
        (drop)
        (is (equal "Saturn" (first (planets))))
        ;; Onto the button
        (drag-to (place 1) chosen)
        (drop)
        (is (equal "Venus" (raclette.ui::demo-chosen demo)))
        (is (= 6 (length (planets))))))))

(test files-are-shared-and-chosen-only-on-android
  (rl:with-image (10 10)
    (is (null (rl:share-file "/a")))
    (is (null (rl:choose-file)))))

(test only-what-passes-the-test-is-dropped
  (let ((dropped '()) (clicks 0) text button target)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 200)
            (ui:text "A number") (where text)
            (ui:drag-source (42) (ui:text "Forty-two"))
            (when (ui:button "A symbol") (incf clicks)) (where button)
            (ui:drag-source (:symbol))
            (ui:button "Target") (where target)
            (ui:drop-target (object :test #'integerp) (push object dropped))))
      (flet ((drop () (frames '((:mouse-up :left)) ())))
        (drag-to button target) (drop)
        (is (null dropped))
        (drag-to text target) (drop)
        (is (equal '(42) dropped))
        ;; Back where it came from, it is no click; without moving, it is.
        (drag-to button button) (drop)
        (is (= 0 clicks))
        (apply #'click-at button)
        (is (= 1 clicks))
        (drag-to text '(390 290)) (drop)
        (is (equal '(42) dropped))))))

;;; Selecting many

(defmacro with-selection ((chosen places items &key (count 8)) &body steps)
  "Run STEPS with a window of COUNT lines to select from, whose middles are in PLACES."
  `(with-frames (300 400)
       (ui:with-ui ()
         (ui:window ("w" :x 0 :y 0 :width 300 :height 400)
           (ui:multi-select ("list" ,chosen ,items)
             (dotimes (i ,count)
               (ui:selectable (format nil "~A" (elt ,items i)) (member (elt ,items i) ,chosen) :width 150)
               (ui:select-item (elt ,items i))
               (where (aref ,places i))))))
     ,@steps))

(defun click-with (place &rest modifiers)
  (frames (cons (list* :mouse-move place) (loop for m in modifiers collect (list :key-down m)))
          '((:mouse-down :left)) '((:mouse-up :left)) (loop for m in modifiers collect (list :key-up m)) ()))

(test clicks-select-one-more-and-ranges
  (let ((chosen '()) (places (make-array 8)) (items '(a b c d e f g h)))
    (flet ((chosen-p (&rest wanted) (null (set-exclusive-or wanted chosen)))
           (at (i) (aref places i)))
      (with-selection (chosen places items)
        (click-with (at 1))
        (is (chosen-p 'b))
        (click-with (at 4) :left-shift)
        (is (chosen-p 'b 'c 'd 'e))
        ;; The range still begins at the one clicked without Shift.
        (click-with (at 0) :left-shift)
        (is (chosen-p 'a 'b))
        (click-with (at 6) #-darwin :left-ctrl #+darwin :left-super)
        (is (chosen-p 'a 'b 'g))
        (click-with (at 0) #-darwin :left-ctrl #+darwin :left-super)
        (is (chosen-p 'b 'g))
        (click-with (at 2) :left-shift #-darwin :left-ctrl #+darwin :left-super)
        (is (chosen-p 'a 'b 'c 'g))
        (click-with (at 5))
        (is (chosen-p 'f))
        ;; The keyboard does the same.
        (is (tab-to "w" "list" "C"))
        (key :space)
        (is (chosen-p 'c))
        (key :down) (key :down)
        (key :space :left-shift)
        (is (chosen-p 'c 'd 'e))))))

(test a-box-selects-what-it-touches
  (let ((chosen '()) (places (make-array 8)) (items '(a b c d e f g h)))
    (flet ((chosen-p (&rest wanted) (null (set-exclusive-or wanted chosen)))
           (beside (i) (list 250 (second (aref places i))))
           (drop () (frames '((:mouse-up :left)) ())))
      (with-selection (chosen places items)
        ;; From the empty room beside the lines
        (drag-to (beside 1) (aref places 3))
        (is (chosen-p 'b 'c 'd) "It selects while it is drawn.")
        (frames (list (list* :mouse-move (aref places 2))) ())
        (is (chosen-p 'b 'c))
        (drop)
        (is (chosen-p 'b 'c))
        ;; From a line, and with Ctrl it adds
        (frames #-darwin '((:key-down :left-ctrl)) #+darwin '((:key-down :left-super)))
        (drag-to (aref places 7) (aref places 6))
        (drop)
        (frames #-darwin '((:key-up :left-ctrl)) #+darwin '((:key-up :left-super)))
        (is (chosen-p 'b 'c 'g 'h))
        ;; Around nothing, it selects nothing
        (drag-to (beside 1) (beside 3))
        (drop)
        (is (chosen-p))))))

(test ranges-go-through-lines-that-are-not-drawn
  (let ((chosen '()) top)
    (with-frames (300 300)
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 300)
            (ui:child ("list" :height 200)
              (ui:with-style (:gap-y 5)
                (ui:multi-select ("lines" chosen 10000)
                  (ui:do-visible (i 10000 :height 20)
                    (ui:selectable (format nil "~D" i) (member i chosen) :height 20 :width 150)
                    (ui:select-item i)
                    (when (= i 0) (where top))))))))
      (let ((x (first top)) (y (second top)))
        (click-with (list x y))
        (is (equal '(0) chosen))
        (frames (list (list :mouse-move x y) '(:wheel 0 -50)))
        (dotimes (i 90) (frames ()))
        (click-with (list x y) :left-shift)
        (is (< 100 (length chosen) 130))
        (is (equal chosen (loop for i below (length chosen) collect i)))
        ;; A box held beyond the edge scrolls, and what has gone out of view stays in it.
        (let ((first (car (last chosen))))
          (drag-to (list x y) (list x 290))
          (dotimes (i 120) (frames ()))
          (frames '((:mouse-up :left)) ())
          (is (< 20 (length chosen)))
          (is (member first chosen))
          (is (equal chosen (loop for i from (first chosen) repeat (length chosen) collect i))))))))

(test rows-are-selected-too
  (let ((chosen '()) (places (make-hash-table)))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 250)
            (ui:table ("t" '("Name"))
              (ui:multi-select ("rows" chosen '(1 2 3 4))
                (dolist (n '(1 2 3 4))
                  (ui:row (:id n :clickable t :selected (member n chosen)) (ui:cell () (ui:text "~R" n)))
                  (ui:select-item n)
                  (where (gethash n places)))))))
      (click-with (gethash 4 places))
      (click-with (gethash 2 places) :left-shift)
      (is (equal '(2 3 4) chosen)))))

;;; Plots

(test ticks-are-round-numbers
  (flet ((texts (low high count)
           (multiple-value-bind (step decimals) (raclette.ui::tick-step (- high low) count)
             (loop for value in (raclette.ui::ticks (cons low high) step)
                   collect (raclette.ui::axis-text value decimals nil)))))
    (is (equal '("0" "20" "40" "60" "80" "100") (texts 0d0 100d0 5)))
    (is (equal '("0.0" "0.5" "1.0") (texts 0d0 1.2d0 3)))
    (is (equal '("-0.02" "0.00" "0.02") (texts -0.03d0 0.03d0 4)))
    ;; The seconds of a day in this century are too many for a single float.
    (is (equal '("3976000001" "3976000002" "3976000003") (texts 3976000000.5d0 3976000003.5d0 4)))))

(test plots-zoom-move-and-tell
  (let ((told '()) (at nil) (place nil))
    (with-frames (400 300)
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 400 :height 300)
            (setf told '())
            (ui:plot "p" (list (list "a" '(1 2 3 nil 77.125 6 7) :xs '(0 10 20 30 40 50 60)) (list "b" '(5 6 7) :kind :points))
                     :height 200 :format (lambda (value) (push value told) (format nil "~,2F" value)))
            (setf place (multiple-value-list (ui:item-rectangle)))
            (where at)
            (dotimes (i 30) (ui:text "Something to scroll to"))))
      (flet ((view () (in-frame (ui:remembered (inside "w" "p"))))
             (point (share) (frames (list (list :mouse-move (round (+ (first place) (* share (third place)))) (second at))) ())))
        (is (every #'null (view)))
        ;; Four of six parts along, with a little for the numbers
        (point 0.7)
        (is (member 77.125 told) "It tells the value that is pointed at.")
        (frames '((:wheel 0 3)) ())
        (destructuring-bind (xs ys) (view)
          (is (< 0 (car xs) (cdr xs) 60))
          (is (< 20 (- (cdr xs) (car xs)) 40))
          (is (< (- (cdr ys) (car ys)) 60))
          (frames '((:mouse-down :left)) (list (list :mouse-move 200 (second at))) '((:mouse-up :left)))
          (let ((moved (first (view))))
            (is (> (car moved) (car xs)))
            (is (near (- (cdr xs) (car xs)) (- (cdr moved) (car moved)) 1d-6))))
        (is (equal place (in-frame place)) "The window has not scrolled.")
        (frames '((:mouse-down :left 2)) '((:mouse-up :left)) ())
        (is (every #'null (view)))
        ;; On the numbers below, only that axis is zoomed.
        (frames (list (list :mouse-move (first at) (round (+ (second place) (fourth place) -6)))) '((:wheel 0 2)) ())
        (is (first (view)))
        (is (null (second (view))))))))

(test plots-take-anything
  (with-frames ()
      (ui:with-ui ()
        (ui:window ("w" :x 0 :y 0 :width 400 :height 300)
          (dolist (series (list '() '(("none" ())) '(("gaps" (nil nil))) '(("one" (5))) '(("same" (3 3 3)))
                                (list (list "many" (loop for i below 5000 collect (if (zerop (mod i 900)) nil (sin i)))))
                                (list (list "far" '(1d20 -1d20 0)))))
            (ui:plot (list :plot series) series :height 60))))
    (finishes (frames '((:mouse-move 200 60)) '((:wheel 0 5)) () '((:mouse-move 200 120)) '((:wheel 0 -90)) ()))))

(test no-peak-is-lost-in-a-plot
  ;; One value of twenty thousand is high, and is seen.
  (let* ((values (make-array 20000 :initial-element 0)) (red #xFF0000FF))
    (setf (aref values 12345) 1)
    (let* ((window (rl:make-offscreen-window 400 300))
           (draw (lambda () (ui:with-ui () (ui:window ("w" :x 0 :y 0 :width 400 :height 300)
                                             (ui:plot "p" (list (list nil values :color red)) :height 200)))))
           (image (progn (dotimes (i 3) (rl:frame window draw)) (rl:frame window draw))))
      ;; It is as thick as other lines, though the line turns back at its top.
      (is (< 100 (loop for y below 200 count (loop for x below 400 thereis (> (rl:red (rl:pixel image x y)) 200))))))))

(test the-demo-draws
  (with-frames (900 700) (ui:with-ui () (ui:demo))
    (finishes (frames () () ()))))

;;; Every widget is in the demo, and is used here with the mouse or the keyboard

(defparameter *not-widgets*
  '(ui:with-ui ui:reset-ui ui:wants-mouse-p ui:wants-keyboard-p ui:with-style ui:style ui:focus-window ui:popup-open-p
    ui:dock-space ui:dock-layout ui:save-layout ui:load-layout
    ui:indent ui:group ui:with-width ui:gap ui:available-width ui:available-height ui:text-height ui:field-height
    ui:scroll-to ui:scroll-to-here ui:shortcut-p ui:object-parts ui:with-id ui:remembered ui:make-id
    ui:item-clicked-p ui:item-active-p ui:item-entered-p ui:demo)
  "What raclette.ui exports that is not a widget: what says where widgets go, what asks about them, and the dock, which
wants the whole window. The demo need not have these.")

(test every-widget-is-in-the-demo
  (let ((used (make-hash-table)) (*package* (find-package '#:raclette.ui)))
    (labels ((note (form)
               (cond ((consp form) (note (car form)) (note (cdr form)))
                     ((symbolp form) (setf (gethash form used) t)))))
      (with-open-file (in (asdf:system-relative-pathname "raclette" "src/ui/demo.lisp"))
        (loop for form = (read in nil in) until (eq form in) do (note form))))
    (do-external-symbols (symbol '#:raclette.ui)
      (when (and (fboundp symbol) (not (member symbol *not-widgets*)))
        (is (gethash symbol used) "~S is exported and is not in the demo." symbol)))))

(test the-guide-names-all-that-is-exported
  (let ((guide (uiop:read-file-string (asdf:system-relative-pathname "raclette" "docs/ui.md"))))
    (do-external-symbols (symbol '#:raclette.ui)
      (let ((name (string-downcase symbol)))
        (is (loop for start = (search name guide) then (search name guide :start2 (1+ start))
                  while start
                  ;; DRAG is not named by DRAG-SOURCE.
                  thereis (not (or (find (char guide (1- start)) "abcdefghijklmnopqrstuvwxyz-")
                                   (find (char guide (+ start (length name))) "abcdefghijklmnopqrstuvwxyz-"))))
            "docs/ui.md does not name ~A." name)))))

(defun type-text (text)
  "Type TEXT, a key in each frame, as a hand does."
  (loop for char across text do (frames (list (list :text (string char))))))

(test small-things-answer-a-click
  (let ((clicked '()) (places '()) (room '()) (picture (rl:make-image 16 16 :color rl:+red+)))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 250)
            (when (ui:link "link") (push :link clicked))
            (where (getf places :link))
            (when (ui:small-button "small") (push :small clicked))
            (where (getf places :small))
            (when (ui:arrow-button :up) (push :arrow clicked))
            (where (getf places :arrow))
            (when (ui:image-button "picture" picture) (push :picture clicked))
            (where (getf places :picture))
            (setf room (multiple-value-list (ui:invisible-button "room" 40 20)))
            (when (first room) (push :room clicked))
            (where (getf places :room))))
      (dolist (name '(:link :small :arrow :picture :room))
        (apply #'click-at (getf places name))
        (is (equal (list name) clicked) "~S was clicked, and ~S answered." name clicked)
        (setf clicked '()))
      ;; Room that shows nothing says what the mouse does there, for who draws it.
      (is (equal '(nil t nil) room))
      (frames '((:mouse-down :left)))
      (is (equal '(nil t t) room))
      (frames '((:mouse-up :left)) '((:mouse-move 390 290)))
      (is (equal '(nil nil nil) room))
      ;; The keyboard reaches them too.
      (dolist (name '(("link" :link) ("small" :small) (:up :arrow) ("picture" :picture) ("room" :room)))
        (setf clicked '())
        (is (tab-to "w" (first name)))
        (key :return)
        (is (equal (rest name) clicked))))))

(test several-lines-are-written
  (let ((text "one") (changes 0) at)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 200)
            (when (ui:text-area nil text :height 100) (incf changes))
            (where at)))
      (apply #'click-at at)
      (key :a :left-ctrl)
      (type-text "two")
      (key :return)
      (type-text "three")
      (is (string= (format nil "two~%three") text))
      (is (= 9 changes))
      (key :up)
      (key :home)
      (type-text "1")
      (is (string= (format nil "1two~%three") text))
      (key :down)
      (key :end)
      (key :backspace)
      (is (string= (format nil "1two~%thre") text)))))

(test only-the-rows-in-view-are-made
  (let ((made 0) (clicked nil) at)
    (with-frames (400 300)
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 250)
            (ui:table ("squares" '("number" "square") :height 120)
              (ui:do-visible-rows (i 100000)
                (incf made)
                (when (ui:row (:id i :clickable t)
                        (ui:cell () (ui:text "~D" i) (when (= i 2) (where at)))
                        (ui:cell () (ui:text "~D" (* i i))))
                  (setf clicked i))))))
      (setf made 0)
      (frames ())
      (is (< 2 made 12) "~D rows were made for a table that shows a few." made)
      (apply #'click-at at)
      (is (eql 2 clicked))
      ;; Far down the same place is another row, and still only a few are made.
      (frames '((:wheel 0 -400)))
      (dotimes (i 30) (frames ()))          ; the table glides there, and a row that moves away is not clicked
      (apply #'click-at at)
      (is (< 500 clicked))
      (setf made 0)
      (frames ())
      (is (< 2 made 12)))))

(defun lit-beside (place)
  "How many pixels are lit below and to the right of PLACE, (x y), where help for what is there is shown."
  (let ((image (rl:frame *window* 'body)))
    (loop for y from (+ (second place) 4) below (min (rl:image-height image) (+ (second place) 70))
          sum (loop for x from (+ (first place) 4) below (min (rl:image-width image) (+ (first place) 200))
                    count (/= rl:+black+ (rl:pixel image x y))))))

(defun picture ()
  "The pixels of the next frame."
  (copy-seq (rl:image-pixels (rl:frame *window* 'body))))

(defun changed (before)
  "How many pixels of the next frame are not as in BEFORE, from PICTURE."
  (loop for was across before for is across (picture) count (/= was is)))

(test help-comes-beside-the-mouse
  (let (over button)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 200 :height 80)
            (ui:text "over")
            (where over)
            (when (ui:item-hovered-p) (ui:tooltip () (ui:text "A tooltip") (ui:button "with a button in it")))
            (ui:button "b")
            (where button)
            (ui:hint "Help for the button, which comes after a moment")))
      (frames '((:mouse-move 390 290)))
      (let ((without (lit-beside over)))
        (frames `((:mouse-move ,@over)))
        (is (< (+ without 500) (lit-beside over)) "A tooltip is shown while the mouse is over the text."))
      ;; A hint waits a moment.
      (frames '((:mouse-move 390 290)) `((:mouse-move ,@button)))
      (let ((at-once (lit-beside button)))
        (dotimes (i 40) (frames ()))
        (is (< (+ at-once 500) (lit-beside button)) "A hint is shown when the mouse has rested on the button.")
        (frames '((:mouse-move 390 290)) ())
        (is (>= at-once (lit-beside button)) "And it goes when the mouse does.")))))

(test a-plot-shows-what-is-pointed-at
  (let (bars lines)
    (with-frames (400 300)
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 280 :fixed t :title-bar nil)
            (ui:plot-bars nil '(1 5 9 3) :width 200 :height 80)
            (setf bars (multiple-value-list (ui:item-rectangle)))
            (ui:plot-lines nil '(0 4 2 8) :width 200 :height 80)
            (setf lines (multiple-value-list (ui:item-rectangle)))))
      (destructuring-bind (x y width height) bars
        (let ((step (/ (- width 12) 4)) (low (+ y height -9)))
          (flet ((bar (i) (rl:pixel (rl:frame *window* 'body) (+ x 6 (* i step) 3) low)))
            (let ((plain (bar 2)))
              (is (= plain (bar 1)))
              ;; The mouse is high in the third bar, so that what is said about it is not over the place looked at.
              (frames `((:mouse-move ,(+ x 6 (* 2.5 step)) ,(+ y 8))))
              (is (/= plain (bar 2)) "The bar that is pointed at is lit.")
              (is (= plain (bar 1)))
              (frames '((:mouse-move 390 290)))))))
      ;; Its value is written beside the mouse, which is more than a bar or a dot of another colour.
      (dolist (plot (list bars lines))
        (destructuring-bind (x y width height) plot
          (declare (ignore width))
          (let ((without (picture)))
            (frames `((:mouse-move ,(+ x 40) ,(+ y (/ height 2)))))
            (is (< 400 (changed without)))
            (frames '((:mouse-move 390 290)))))))))

(test a-colour-is-picked-with-the-mouse
  (let ((color #xFF0000FF))
    (with-frames (400 400)
        (ui:with-ui () (ui:window ("w" :x 0 :y 0 :width 300 :height 380 :fixed t :title-bar nil) (ui:color-picker "c" color)))
      ;; The square is the first thing in the window: to the left is white, and down is black.
      (click-at 30 30)
      (is (< 200 (rl:green color)) "Up and to the left is nearly white.")
      (is (= (rl:green color) (rl:blue color)) "It is still a red.")
      (click-at 170 170)
      (is (< (rl:red color) 100) "Down and to the right is dark.")
      (is (> (rl:red color) (rl:green color)))
      ;; The bar beside it is the hue.
      (frames '((:mouse-move 205 90)) '((:mouse-down :left)) '((:mouse-move 205 60)) '((:mouse-up :left)))
      (is (/= (rl:green color) (rl:blue color)) "The bar changes which colour it is."))))

(test an-object-is-opened-and-changed-by-hand
  (let ((thing (list 10 "ten")) at)
    (with-frames (400 300)
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 380 :height 280 :fixed t :title-bar nil)
            (ui:inspect-object thing :label "thing")
            (where at)))
      ;; A click on its name opens it.
      (let ((y (second at)))
        (frames `((:mouse-move 30 ,y)) ())
        (let ((closed (picture)))
          (click-at 30 y)
          (is (< 200 (changed closed)) "Its parts are shown.")
          (click-at 30 y)
          (is (= 0 (changed closed)) "And another click puts them away.")))
      ;; So does the keyboard, and the first part is a number, which it changes where it is.
      (key :tab)
      (key :right)
      (key :tab)
      (key :tab)
      (key :right)
      (is (= 11 (first thing)))
      (is (equal "ten" (second thing))))))

(test the-demo-has-a-bar-for-the-whole-window
  (let ((demo (raclette.ui::make-demo)))
    (with-frames (900 700) (ui:with-ui () (ui:demo demo))
      (flet ((keys (&rest keys) (dolist (key keys) (key key) (frames () ()))))
        (is (not (raclette.ui::demo-bar demo)))
        (keys :left-alt :down :down :down :return)
        (is (raclette.ui::demo-bar demo))
        (frames () ())
        ;; It is along the top of everything, and its one item takes it away again.
        (click-at 20 10)
        (click-at 60 48)
        (is (not (raclette.ui::demo-bar demo)))))))

;;; Boxes

;;; What a review found in the widgets

(test a-number-outside-its-limits-is-left-until-it-is-moved
  (let ((value 15) (third 1/3) (changes 0))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 200)
            (when (ui:slider "s" value 0 10) (incf changes))
            (when (ui:slider "t" third 0 1) (incf changes))))
      (frames () ())
      (is (= 15 value))
      (is (eql 1/3 third))
      (is (= 0 changes)))))

(test a-slider-may-go-from-high-to-low
  (let ((value 5) at)
    (with-frames ()
        (ui:with-ui () (ui:window ("w" :x 10 :y 10 :width 300 :height 100) (ui:slider "Value" value 10 0) (where at)))
      (frames (list (list* :mouse-move at)) '((:mouse-down :left)) '((:mouse-move 390 30)) ())
      (is (= 0 value))
      (frames '((:mouse-move 0 30)) '((:mouse-up :left)))
      (is (= 10 value))
      (key :tab)
      (key :right)
      (is (= 9 value)))))

(test one-limit-is-held-to-by-keys-and-by-typing
  (let ((value 0.05) at)
    (with-frames ()
        (ui:with-ui () (ui:window ("w" :x 10 :y 10 :width 300) (ui:drag "d" value :low 0) (where at)))
      (key :tab)
      (key :left)
      (is (= 0 value))
      (frames (list (list* :mouse-move at)) '((:mouse-down :left 2)) '((:mouse-up :left)) ())
      (frames '((:text "-5")) ())
      (is (= 0 value)))))

(test typing-nothing-changes-nothing
  (let ((value 0.123456) (changes 0) at)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300) (when (ui:drag "d" value :format "~,1F m") (incf changes)) (where at)))
      (frames (list (list* :mouse-move at)) '((:mouse-down :left 2)) '((:mouse-up :left)) ())
      (key :return)
      (is (= 0.123456 value))
      (is (= 0 changes)))))

(test the-arrows-know-a-logarithmic-slider
  (let ((value 100.0) (whole 1))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300)
            (ui:slider "s" value 1 10000 :logarithmic t)
            (ui:slider "whole" whole 1 10000 :logarithmic t)))
      (key :tab)
      (key :left)
      (is (< 85 value 99))
      (key :tab)
      (key :right)
      (is (= 2 whole)))))

(test a-colour-is-typed-digit-by-digit
  (let ((color #xFF0000FF))
    (with-frames ()
        (ui:with-ui () (ui:window ("w" :x 10 :y 10) (ui:color-picker "c" color)))
      (key :tab)
      (key :a :left-ctrl)
      (dolist (digit '("1" "2" "3" "4" "5" "6")) (frames (list (list :text digit)) ()))
      (is (= #x123456FF color))
      (key :backspace)
      (frames '((:text "f")) ())
      (is (= #x12345FFF color)))))

(test a-node-does-not-narrow-what-is-above-it
  (let (button-right section-right)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10)
            (ui:button "A button that is a good deal wider than what follows")
            (multiple-value-bind (x y width) (ui:item-rectangle) (declare (ignore y)) (setf button-right (+ x width)))
            (ui:tree-node ("n"))
            (ui:section ("s"))
            (multiple-value-bind (x y width) (ui:item-rectangle) (declare (ignore y)) (setf section-right (+ x width)))))
      (frames () () ())
      (is (>= section-right button-right)))))

(test the-columns-of-a-table-may-change-under-its-name
  (let ((columns '("a" "b")) (places (make-hash-table)))
    (flet ((drag-edges ()                ; one of these is where an edge is
             (loop for x from 60 to 240 by 6
                   do (frames `((:mouse-move ,x 16)) '((:mouse-down :left)) `((:mouse-move ,(+ x 31) 16)) '((:mouse-up :left)))
                      (frames '((:mouse-move 5 290))))))
      (with-frames ()
          (ui:with-ui ()
            (ui:window ("w" :x 0 :y 0 :width 300 :height 300 :fixed t :title-bar nil)
              (ui:table ("t" columns)
                (ui:row () (dolist (name columns) (ui:cell () (ui:text name) (where (gethash name places))))))))
        (let ((before (first (gethash "b" places))))
          (drag-edges)
          (is (/= before (first (gethash "b" places)))))
        (setf columns '("a" "b" "c"))
        (finishes (drag-edges))
        (setf columns '("a"))
        (finishes (drag-edges))
        (setf columns '("a" "b"))
        (frames () ())
        (let ((before (first (gethash "b" places))))
          (drag-edges)
          (is (/= before (first (gethash "b" places)))))))))

(test a-child-that-fits-takes-any-height
  (let ((height -30) (seen nil))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 200 :height 200 :fixed t :title-bar nil)
            (ui:child ("c" :fit t :height height) (dotimes (i 40) (ui:text "~D" i)))
            (setf seen (nth-value 3 (ui:item-rectangle)))))
      (frames () ())
      (is (< 100 seen 175))
      (setf height :fill)
      (finishes (frames () ()))
      (is (< 150 seen 200))
      (setf height 50)
      (frames () ())
      (is (= 50 seen)))))

(test the-last-of-a-million-lines-are-evenly-apart
  (let ((places '()) (height nil))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 200 :height 200 :fixed t :title-bar nil)
            (ui:scroll-to 1e9)
            (setf places '())
            (ui:do-visible (i 1000000 :height height)
              (ui:text "~D" i)
              (push (nth-value 1 (ui:item-rectangle)) places))))
      (dotimes (i 90) (frames ()))
      (is (< 5 (length places)))
      (is (= 1 (length (remove-duplicates (loop for (a b) on places while b collect (- a b))))))
      ;; Lines of no height are still lines.
      (setf height 0)
      (finishes (ui:with-style (:gap-y 0) (frames () ()))))))

(test a-password-is-not-copied-and-nothing-pasted-takes-nothing
  (let ((secret "sesame") (text "kept") (copied nil))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300)
            (ui:text-field "p" secret :password t)
            (ui:text-field "t" text)))
      (in-frame (setf (rl:clipboard) "before"))
      (key :tab)
      (key :a :left-ctrl)
      (key :c :left-ctrl)
      (key :x :left-ctrl)
      (setf copied (in-frame (rl:clipboard)))
      (is (string= "before" copied))
      (is (string= "sesame" secret))
      (in-frame (setf (rl:clipboard) ""))
      (key :tab)
      (key :a :left-ctrl)
      (key :v :left-ctrl)
      (is (string= "kept" text)))))

(test the-inspector-shows-what-a-vector-has
  (let ((vector (make-array 16 :fill-pointer 2 :initial-element 0)))
    (is (= 2 (length (ui:object-parts vector))))
    (is (= 6 (length (ui:object-parts (make-array '(2 3) :initial-element 0)))))))

(test the-inspector-is-quick-with-a-long-string
  (let ((holder (list (make-string 1000000 :initial-element #\a))))
    (with-frames ()
        (ui:with-ui () (ui:window ("w" :x 0 :y 0 :width 380 :height 280) (ui:inspect-object holder :open t)))
      (frames () ())
      (let ((start (get-internal-real-time)))
        (dotimes (i 5) (frames ()))
        (is (< (/ (- (get-internal-real-time) start) internal-time-units-per-second) 1.0)
            "Five frames took more than a second.")))))

(test a-box-is-drawn-while-the-items-become-fewer
  (let ((items (list 0 1 2 3 4 5 6 7)) (chosen '()) (count 8) (numbers '()))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 200 :height 290 :fixed t :title-bar nil)
            (ui:multi-select ("items" chosen items)
              (dolist (item items) (ui:selectable (format nil "~D" item) (member item chosen)) (ui:select-item item))))
          (ui:window ("n" :x 200 :y 0 :width 200 :height 290 :fixed t :title-bar nil)
            (ui:multi-select ("numbers" numbers count)
              (dotimes (i count) (ui:selectable (format nil "n~D" i) (member i numbers)) (ui:select-item i)))))
      (frames '((:mouse-move 150 15)) '((:mouse-down :left)) '((:mouse-move 140 100)) '((:mouse-move 140 250)) ())
      (is (< 4 (length chosen)))
      ;; The box is made smaller, so that what it selects is worked out anew.
      (setf items (list 0 1))
      (finishes (frames () '((:mouse-move 140 20)) () '((:mouse-up :left)) ()))
      (is (subsetp chosen items))
      (frames '((:mouse-move 350 15)) '((:mouse-down :left)) '((:mouse-move 340 100)) '((:mouse-move 340 250)) ())
      (is (< 4 (length numbers)))
      (setf count 2)
      (finishes (frames () '((:mouse-move 340 20)) () '((:mouse-up :left)) ()))
      (is (subsetp numbers '(0 1))))))

(test a-menu-in-a-menu-opens-where-there-is-room
  (let (edit more deep)
    (with-frames (700 300)
        (ui:with-ui ()
          (ui:main-menu-bar ()
            (dolist (name '("The first of them" "The second of them" "The third of them" "The fourth")) (ui:menu (name)))
            ;; Where a menu is is asked before it is open: after that, the last widget is one in it.
            (ui:menu ("Edit")
              (ui:menu ("More") (ui:menu-item "Deep") (where deep))
              (unless more (where more)))
            (unless edit (where edit))))
      (apply #'click-at edit)
      (frames (list (list* :mouse-move more)) () () ())
      (is (not (null deep)))
      ;; It is not on top of the menu it was opened from, where the pointer is.
      (is (< (first deep) (- (first more) 60))))))

(test the-mouse-lingers-over-what-it-cannot-press
  (let ((over '()) text button)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 10 :y 10 :width 300 :height 200)
            (ui:text "Some text")
            (when (ui:item-hovered-p :after 0.2) (pushnew :text over))
            (where text)
            (ui:with-disabled () (ui:button "Not now"))
            (when (ui:item-hovered-p :after 0.2) (pushnew :button over))
            (where button)))
      (frames (list (list* :mouse-move text)) ())
      (is (null over))
      (dotimes (i 14) (frames ()))       ; a sixtieth of a second each
      (is (equal '(:text) over))
      (frames (list (list* :mouse-move button)) ())
      (setf over '())
      (frames ())
      (is (null over) "The time begins anew over another widget.")
      (dotimes (i 14) (frames ()))
      (is (equal '(:button) over)))))

(test panes-that-are-gone-are-forgotten
  (let ((objects (loop repeat 20 collect (make-hash-table))) (shown 20) (tab "list"))
    (with-frames ()
        (ui:with-ui ()
          (loop for object in objects repeat shown
                do (ui:window ("An object" :id object :x 10 :y 10 :width 100 :height 100)
                     (ui:child ("inside") (ui:text "text"))))
          (ui:window ("kept" :x 200 :y 10 :width 150 :height 150)
            (when (equal tab "list")
              (ui:child ("list") (ui:scroll-to 80) (dotimes (i 40) (ui:text "~D" i))))))
      (frames () ())
      (let ((panes (raclette.ui::ui-panes (in-frame raclette.ui::*ui*))))
        (is (< 40 (hash-table-count panes)))
        (setf shown 0 tab "other")
        (dotimes (i 1300) (frames ()))
        ;; The windows of the objects are gone with what was in them. The others are there, without their drawings.
        (is (= 2 (hash-table-count panes)))
        (setf tab "list")
        (frames () ())
        (is (< 50 (raclette.ui::pane-scroll-y (gethash (ui:make-id "list" (raclette.ui::window-id "kept")) panes))))))))

(test a-layout-is-saved-with-all-that-can-be-written
  (let ((object (make-hash-table)) (collapsed nil) (layout '(:row 0.5 ("docked") ("other"))))
    (flet ((draw ()
             (ui:with-ui ()
               (ui:dock-space :layout layout)
               (ui:window ("docked") (ui:text "docked"))
               (ui:window ("An object" :id object :x 10 :y 10 :width 100 :height 100) (ui:text "object"))
               (ui:window ("sized" :x 30 :y 40 :width 200 :height 150) (ui:text "sized"))
               (ui:window ("fits" :x 50 :y 60) (ui:text "as large as this text")))))
      (uiop:with-temporary-file (:pathname path)
        (let ((*window* (rl:make-offscreen-window 800 600)) (*body* #'draw))
          (frames () () ())
          ;; Move the window that fits, collapse the other, and take the docked one out of the dock.
          (frames '((:mouse-move 100 70)) '((:mouse-down :left)) '((:mouse-move 300 270)) '((:mouse-up :left)) ())
          (frames '((:mouse-move 44 54)) '((:mouse-down :left)) '((:mouse-up :left)) ())
          (in-frame (setf (ui:dock-layout) nil))
          (finishes (in-frame (ui:save-layout path))))
        (let ((*window* (rl:make-offscreen-window 800 600)) (*body* #'draw))
          (rl:frame *window* (lambda () (ui:load-layout path)))
          (frames () () ())
          (flet ((pane (name) (in-frame (raclette.ui::find-window-pane name))))
            (is (null (in-frame (ui:dock-layout))) "A dock that was emptied stays empty.")
            (is (near 250 (raclette.ui::pane-x (pane "fits")) 1))
            (is (near 260 (raclette.ui::pane-y (pane "fits")) 1))
            (is (raclette.ui::pane-collapsed (pane "sized")))
            (setf collapsed (raclette.ui::pane-height (pane "sized")))
            (is (< collapsed 60))
            ;; Open it again: it is as high as it was.
            (frames '((:mouse-move 44 54)) '((:mouse-down :left)) '((:mouse-up :left)) ())
            (is (= 150 (raclette.ui::pane-height (pane "sized"))))))))))

(test a-tab-dragged-past-a-wider-one-stays-there
  (let ((orders '()))
    (with-frames (800 400)
        (ui:with-ui ()
          (ui:dock-space :layout '("a" "A window with a long name"))
          (ui:window ("a") (ui:text "a"))
          (ui:window ("A window with a long name") (ui:text "b"))
          (push (ui:dock-layout) orders))
      ;; Hold the narrow tab and go to the right, to past the middle of the wide one, and be still.
      (frames '((:mouse-move 15 15)) '((:mouse-down :left)) '((:mouse-move 60 15)) '((:mouse-move 150 15)))
      (setf orders '())
      (dotimes (i 6) (frames ()))
      (is (equal '(("A window with a long name" "a")) (remove-duplicates orders :test #'equal)))
      (frames '((:mouse-up :left))))))

(test a-tab-torn-off-leaves-the-next-in-front
  (let ((shown '()))
    (with-frames (800 400)
        (ui:with-ui ()
          (ui:dock-space :layout '("a" "b"))
          (ui:window ("a") (ui:text "a"))
          (ui:window ("b") (ui:text "b") (push :b shown)))
      (frames '((:mouse-move 15 15)) '((:mouse-down :left)) '((:mouse-move 20 25)))
      (setf shown '())
      ;; In the frame in which it goes, and in those after it, the other window is drawn.
      (frames '((:mouse-move 30 80)))
      (frames ())
      (is (equal '(:b :b) shown))
      (frames () '((:mouse-up :left)))
      (is (equal '("b") (in-frame (ui:dock-layout)))))))

(test a-fixed-window-stays-where-it-was-first-put
  (let ((more nil) (places '()))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("fixed" :fixed t :width 100 :height 100)
            (ui:text "fixed")
            (push (multiple-value-list (ui:item-rectangle)) places))
          (when more (dotimes (i 3) (ui:window ((format nil "more ~D" i)) (ui:text "more")))))
      (frames () ())
      (setf more t)
      (frames () () ())
      (is (= 1 (length (remove-duplicates places :test #'equal)))))))

(test the-wheel-goes-to-what-is-seen-under-the-mouse
  (flet ((scrolled (name) (raclette.ui::pane-scroll-y (in-frame (gethash (ui:make-id name (raclette.ui::window-id "w")) (raclette.ui::ui-panes raclette.ui::*ui*))))))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 200 :fixed t)
            (ui:scroll-to 60)
            (ui:child ("inner" :height 150) (dotimes (i 40) (ui:text "inner ~D" i)))
            (dotimes (i 40) (ui:text "outer ~D" i))))
      ;; The area inside is scrolled up under the title of its window, and the mouse is on the title.
      (dotimes (i 60) (frames ()))
      (frames '((:mouse-move 150 12)) '((:wheel 0 -2)))
      (dotimes (i 60) (frames ()))
      (is (= 0 (scrolled "inner"))))))

(test a-frame-of-another-window-is-in-no-pane
  (let ((drawn nil))
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 200)
            (ui:with-disabled ()
              (let ((clicked nil))
                (rl:with-image (40 40)
                  (ui:with-ui () (ui:window ("inner" :x 0 :y 0) (setf clicked (ui:button "b")))))
                (setf drawn t)))))
      (finishes (frames () ()))
      (is (eq t drawn)))))

(test escape-calls-off-a-drag-and-nothing-more
  (let ((dropped nil) source)
    (with-frames ()
        (ui:with-ui ()
          (ui:window ("w" :x 0 :y 0 :width 300 :height 200)
            (ui:button "Carried")
            (where source)
            (ui:drag-source (:this) (ui:text "carried"))
            (ui:button "Target")
            (ui:drop-target (object) (setf dropped object))))
      (key :tab)
      (let ((before (keyboard-at)))
        (is (not (null before)))
        (frames (list (list* :mouse-move source)) '((:mouse-down :left)) '((:mouse-move 150 150)) ())
        (key :escape)
        (is (equal before (keyboard-at)) "The ring of the keyboard is where it was.")
        (frames '((:mouse-up :left)) ())
        (is (not dropped))))))

(test ids-are-the-same-only-for-what-is-equal
  (is (/= (ui:make-id :a) (ui:make-id 'a)))
  (is (/= (ui:make-id 'a) (ui:make-id 'raclette.ui::a)))
  (is (= (ui:make-id 'a) (ui:make-id (intern "A" *package*))))
  (is (/= (ui:make-id 1) (ui:make-id (+ 1 (expt 2 32)))))
  (is (/= (ui:make-id -1) (ui:make-id (1- (expt 2 32)))))
  (is (= (ui:make-id (list :a 1 "b")) (ui:make-id (list :a 1 "b")))))

(test a-measure-of-the-style-is-any-real-number
  (let ((clicks 0) at)
    (with-frames ()
        (ui:with-style (:gap-y 6d0 :gap-x 13/2 :padding 8d0 :radius 5/2 :field-y 4d0)
          (ui:with-ui ()
            (ui:window ("w" :x 10 :y 10 :width 300 :height 200)
              (ui:text "Above")
              (when (ui:button "Press") (incf clicks))
              (where at)
              (ui:child ("c" :height 50) (ui:text "inside")))))
      (finishes (apply #'click-at at))
      (is (= 1 clicks)))))

(in-suite boxes)

(defun rectangle (id) (in-frame (multiple-value-list (lay:box-rectangle id))))

(test growing-shares-what-is-left
  (with-frames (300 200)
      (lay:with-layout ()
        (lay:box (:id "row" :width :grow :height 50 :padding 10 :gap 10)
          (lay:box (:id "fixed" :width 60 :height :grow))
          (lay:box (:id "one" :width :grow :height 20))
          (lay:box (:id "two" :width :grow :height 20))))
    (is (equalp '(0.0 0.0 300.0 50.0) (rectangle "row")))
    (is (equalp '(10.0 10.0 60.0 30.0) (rectangle "fixed")))
    (is (equalp '(80.0 10.0 100.0 20.0) (rectangle "one")))
    (is (equalp '(190.0 10.0 100.0 20.0) (rectangle "two")))))

(test percent-limits-and-alignment
  (with-frames (400 200)
      (lay:with-layout ()
        (lay:box (:id "all" :width :grow :height :grow :align-x :center :align-y :bottom)
          (lay:box (:id "quarter" :width '(:percent 25) :height 30))
          (lay:box (:id "small" :width '(:grow 0 50) :height 30))))
    (is (equalp '(125.0 170.0 100.0 30.0) (rectangle "quarter")))
    (is (equalp '(225.0 170.0 50.0 30.0) (rectangle "small")))))

(test text-wraps-and-pushes-down
  (with-frames (150 400)
      (lay:with-layout ()
        (lay:box (:id "text" :width :grow) (lay:text "Many words that will not fit on one line of this layout"))
        (lay:box (:id "below" :width 10 :height 10)))
    (let ((height (fourth (rectangle "text"))))
      (is (> height (* 2.5 (rl:line-height :size 16))))
      (is (near height (second (rectangle "below")) 1)))))

(test floating-boxes-hide-those-below
  (let ((under nil) (over nil))
    (with-frames (200 200)
        (lay:with-layout ()
          (lay:box (:id "under" :width :grow :height :grow)
            (when (lay:clicked-p) (setf under t))
            (lay:box (:id "over" :width 50 :height 50 :float '(:x 20 :y 20))
              (when (lay:clicked-p) (setf over t)))))
      (is (equalp '(20.0 20.0 50.0 50.0) (rectangle "over")))
      (frames '((:mouse-move 40 40)) () '((:mouse-down :left)) '((:mouse-up :left)))
      (is (and over (not under)))
      (frames '((:mouse-move 150 150)) () '((:mouse-down :left)) '((:mouse-up :left)))
      (is (and under t)))))

(test the-wheel-scrolls
  (with-frames (200 100)
      (lay:with-layout ()
        (lay:box (:id "list" :direction :column :width :grow :height :grow :scroll :y)
          (dotimes (i 20) (lay:box (:width :grow :height 30)))))
    (is (near 100 (fourth (rectangle "list"))))
    (frames '((:mouse-move 50 50)) '((:wheel 0 -2)))
    (dotimes (i 60) (frames ()))
    (is (near 120 (in-frame (lay:scroll-position "list")) 1))
    (in-frame (setf (lay:scroll-position "list") 99999))
    (frames () ())
    (is (near 500 (in-frame (lay:scroll-position "list")) 1))))

(test a-finger-scrolls-boxes
  (let ((clicks 0))
    (with-frames (200 100)
        (lay:with-layout ()
          (lay:box (:id "list" :width :grow :height :grow :scroll :y :direction :column)
            (dotimes (i 20)
              (lay:box (:id (list :line i) :width :grow :height 30) (when (lay:clicked-p) (incf clicks))))))
      (touch 50 50)
      (is (= 1 clicks))
      (touch 50 90 :to-y 30)
      (is (= 1 clicks))
      (is (<= 45 (in-frame (lay:scroll-position "list")))))))

(test boxes-without-names-are-told-apart
  ;; Row 32 of one column was once row 1 of the next.
  (let ((hovered '()))
    (with-frames (200 400)
        (lay:with-layout ()
          (lay:box (:width :grow :height :grow)
            (dotimes (column 2)
              (lay:box (:direction :column :width 100 :height :grow)
                (dotimes (row 40)
                  (lay:box (:width :grow :height 10) (when (lay:hovered-p) (push (list column row) hovered))))))))
      (frames '((:mouse-move 150 5)) ())
      (setf hovered '())
      (frames ())
      (is (equal '((1 0)) hovered)))))

(test a-name-counts-to-its-end
  (with-frames (300 100)
      (lay:with-layout ()
        (lay:box (:width :grow :height :grow)
          (dotimes (column 3) (lay:box (:id (list :table "users" :row 1 :cell column) :width 100 :height 20)))))
    (is (equal '(0.0 100.0 200.0)
               (loop for column below 3 collect (first (rectangle (list :table "users" :row 1 :cell column))))))
    (is (/= (lay::named-id (vector :cell 1)) (lay::named-id (vector :cell 2))))
    (is (= (lay::named-id (list "cell" 1 (vector 2))) (lay::named-id (list "cell" 1 (vector 2)))))))

(defun count-warnings (function)
  "How many warnings FUNCTION gives, which are not shown."
  (let ((warnings 0))
    (handler-bind ((warning (lambda (warning) (incf warnings) (muffle-warning warning))))
      (funcall function))
    warnings))

(test a-name-used-twice-is-warned-of-once
  (flet ((warnings (second)
           (count-warnings (lambda ()
                             (with-frames (100 100)
                                 (lay:with-layout ()
                                   (lay:box (:id "first" :width 10 :height 10))
                                   (lay:box (:id second :width 10 :height 10)))
                               (frames () () ()))))))
    (is (= 0 (warnings "second")))
    (is (= 1 (warnings "first")))))

(test the-name-of-a-box-is-asked-for-once
  (let ((asked 0))
    (with-frames (100 100)
        (lay:with-layout () (lay:box (:id (progn (incf asked) "box") :width 10 :height 10)))
      (setf asked 0)
      (frames ())
      (is (= 1 asked)))))

(test a-floating-box-is-as-large-as-asked
  (with-frames (200 100)
      (lay:with-layout ()
        (lay:box (:width :grow :height :grow)
          (lay:box (:id "half" :width '(:percent 50) :height '(:percent 50) :float '(:x 10)))
          (lay:box (:id "all" :width :grow :height :grow :float '(:x 0)))))
    (is (equalp '(10.0 0.0 100.0 50.0) (rectangle "half")))
    (is (equalp '(0.0 0.0 200.0 100.0) (rectangle "all")))))

(test of-two-floating-boxes-the-later-is-on-top
  (let ((hovered '()) image)
    (with-frames (100 100)
        (lay:with-layout ()
          (lay:box (:width :grow :height :grow)
            (lay:box (:width 60 :height 60 :float '(:x 0) :background rl:+red+) (when (lay:hovered-p) (push :first hovered)))
            (lay:box (:width 60 :height 60 :float '(:x 20 :y 20) :background rl:+blue+)
              (when (lay:hovered-p) (push :second hovered)))))
      (frames '((:mouse-move 40 40)) ())
      (setf hovered '() image (rl:frame *window* 'body))
      (is (equal '(:second) hovered))
      (is (= rl:+blue+ (rl:pixel image 40 40)))
      (frames '((:mouse-move 10 10)) ())
      (setf hovered '())
      (frames ())
      (is (equal '(:first) hovered)))))

(test a-box-floats-from-a-floating-box
  ;; Also when that one is made later, and a name that no box has is warned of.
  (is (= 1 (count-warnings
            (lambda ()
              (with-frames (300 200)
                  (lay:with-layout ()
                    (lay:box (:width :grow :height :grow)
                      (lay:box (:id "tip" :width 10 :height 10 :float '(:to "menu" :at (:right :top) :x 5)))
                      (lay:box (:id "menu" :width 80 :height 40 :float '(:x 50 :y 40)))
                      (lay:box (:id "lost" :width 10 :height 10 :float '(:to "nothing" :x 7 :y 7)))))
                (is (equalp '(135.0 40.0 10.0 10.0) (rectangle "tip")))
                (is (equalp '(7.0 7.0 10.0 10.0) (rectangle "lost")))
                (frames () ())))))))

(test a-floating-box-is-cut-with-the-box-it-floats-from
  (let ((hovered nil) image)
    (with-frames (100 200)
        (lay:with-layout ()
          (lay:box (:width :grow :height 50))
          (lay:box (:id "list" :direction :column :width :grow :height 100 :scroll :y)
            (lay:box (:width :grow :height 40)
              (lay:box (:width 20 :height 20 :float '(:clip t) :background rl:+red+) (when (lay:hovered-p) (setf hovered t)))
              (lay:box (:width 20 :height 20 :float '(:x 50) :background rl:+blue+)))
            (lay:box (:width :grow :height 300))))
      (setf image (rl:frame *window* 'body))
      (is (= rl:+red+ (rl:pixel image 10 60)))
      (in-frame (setf (lay:scroll-position "list") 30))
      (frames '((:mouse-move 10 30)) ())
      (setf hovered nil image (rl:frame *window* 'body))
      (is (= rl:+black+ (rl:pixel image 10 30)))
      (is (= rl:+blue+ (rl:pixel image 60 30)))
      (is (not hovered)))))

(test text-that-is-not-wrapped-has-its-lines
  (with-frames (300 300)
      (lay:with-layout ()
        (lay:box (:id "text") (lay:text (format nil "one~%two~%three") :wrap nil))
        (lay:box (:id "below" :width 10 :height 10)))
    (is (near (* 3 (rl:line-height :size 16)) (fourth (rectangle "text")) 0.5))
    (is (near (* 3 (rl:line-height :size 16)) (second (rectangle "below")) 1))))

(test sizes-that-make-no-sense-are-made-sense-of
  (flet ((width (room)
           (with-frames (400 100)
               (lay:with-layout (:width room)
                 (lay:box (:id "box" :width '(:grow 300 100) :height 10))
                 (lay:box (:id "shape" :width 50 :height 20 :aspect 0)))
             (is (equalp '(50.0 20.0) (cddr (rectangle "shape"))))
             (third (rectangle "box")))))
    ;; The lower limit counts when it is the higher, whatever the room.
    (is (= 300 (width 400)))
    (is (= 300 (width 50)))))

(test a-box-out-of-view-remembers-how-far-it-scrolled
  (with-frames (50 50)
      (lay:with-layout ()
        (lay:box (:id "outer" :direction :column :width :grow :height :grow :scroll :y)
          (lay:box (:width :grow :height 200))
          (lay:box (:width :grow)       ; which is out of view, so nothing in it is drawn
            (lay:box (:id "inner" :direction :column :width :grow :height 40 :scroll :y)
              (lay:box (:width :grow :height 400))))))
    (in-frame (setf (lay:scroll-position "inner") 40))
    (dotimes (i 1300) (frames ()))
    (is (near 40 (in-frame (lay:scroll-position "inner"))))))

(test layouts-in-one-frame-share-a-finger-and-the-floats
  (flet ((pulled (order)
           (let ((under nil))
             (flet ((other () (lay:with-layout (:id :other :x 100 :width 100) (lay:box (:width :grow :height :grow)))))
               (with-frames (200 100)
                   (progn
                     (when (eq order :before) (other))
                     (lay:with-layout (:width 100)
                       (lay:box (:id "list" :width :grow :height :grow :scroll :y :direction :column)
                         (when (lay:hovered-p) (setf under t))
                         (lay:box (:width 30 :height 30 :float '(:x 60)))
                         (lay:box (:width :grow :height 600))))
                     (when (eq order :after) (other)))
                 (touch 30 90 :to-y 30)
                 (dotimes (i 90) (frames ()))
                 (frames '((:mouse-move 75 15)) ())
                 (setf under nil)
                 (frames ())
                 (list (in-frame (lay:scroll-position "list")) under))))))
    (destructuring-bind (alone under) (pulled :alone)
      (is (< 55 alone))
      (is (not under))
      (dolist (order '(:before :after))
        (destructuring-bind (scrolled under) (pulled order)
          (is (near alone scrolled 2))
          (is (not under)))))))

(test a-strip-that-scrolls-sideways-leaves-the-page-to-scroll-down
  (with-frames (200 200)
      (lay:with-layout ()
        (lay:box (:id "page" :direction :column :width :grow :height :grow :scroll :y)
          (lay:box (:id "strip" :width :grow :height 60 :scroll :x)
            (lay:box (:id "cell" :width 600 :height 60)))
          (lay:box (:width :grow :height 600))))
    (frames '((:mouse-move 100 30)) '((:wheel 0 -2)))
    (dotimes (i 60) (frames ()))
    (is (near 120 (in-frame (lay:scroll-position "page")) 1))
    (is (near 0 (first (rectangle "cell"))))
    (in-frame (setf (lay:scroll-position "page") 0))
    (frames () ())
    (touch 150 30 :to-x 50)
    (is (< (first (rectangle "cell")) -50))
    (is (near 0 (in-frame (lay:scroll-position "page"))))
    (touch 100 50 :to-y 10)
    (is (< 20 (in-frame (lay:scroll-position "page")))))
  ;; With nothing that can go down, the wheel moves the strip.
  (with-frames (200 200)
      (lay:with-layout ()
        (lay:box (:id "strip" :width :grow :height 60 :scroll :x)
          (lay:box (:id "cell" :width 600 :height 60))))
    (frames '((:mouse-move 100 30)) '((:wheel 0 -2)) ())
    (is (< (first (rectangle "cell")) -50))))

;;; Documentation

(in-suite raclette)

(test a-backend-can-draw-the-frames-itself
  ;; As a web page does, which calls Lisp for each frame instead of being called.
  (let* ((window (rl:make-offscreen-window 20 20)) (drawn 0)
         (step (rl::frame-stepper window (lambda () (when (= 3 (incf drawn)) (rl:close-window))) nil nil)))
    (is (funcall step))
    (is (= 1 drawn))
    (is (funcall step))
    (is (not (funcall step)))
    (is (= 3 drawn))))

(test a-frame-that-is-asked-for-is-drawn
  ;; Nothing happens here, so under :IDLE a frame is drawn only because the one before asked for it.
  (let* ((window (rl:make-offscreen-window 20 20)) (drawn 0) (ask t)
         (step (rl::frame-stepper window (lambda () (incf drawn) (when ask (rl:request-frame))) nil t)))
    (dotimes (i 10) (funcall step))
    (is (= 10 drawn))
    (setf ask nil)
    (dotimes (i 5) (funcall step))
    (is (= 11 drawn))))

(test a-loop-of-ones-own-has-time-a-finger-pictures-and-jobs
  (let ((window (rl:make-offscreen-window 40 40)) (done nil))
    (uiop:with-temporary-file (:pathname path :type "png")
      (rl:post-event window '(:mouse-down :left 1 :touch 10 10))
      (rl:window-events window)
      (rl:begin-drawing window)
      (rl:with-drawing (window) (is (< (rl:frame-time) 0.5) "The first frame is not a long one."))
      (rl:show-window window)
      (sleep 0.02)
      (rl:window-events window)
      (rl:begin-drawing window)
      (rl:with-drawing (window)
        (rl:clear rl:+red+)
        (is (< 0.01 (rl:elapsed-time) 1))
        (is (< 0.01 (rl:frame-time) 1))
        (is (< 0.01 (rl::finger-held) 1))
        (rl:save-screenshot path))
      (rl:show-window window)
      (rl:with-drawing (window) (is (< 1 (rl:fps) 101)))
      (is (= rl:+red+ (rl:pixel (rl:load-image path) 5 5)))
      ;; Work for the window on the desktop is done when it asks for events.
      (let ((rl::*open* window))
        (rl:call-in-window (lambda () (setf done (rl:window-width))))
        (rl:window-events window))
      (is (eql 40 done)))))

(defun blank () (rl:clear rl:+black+))

(test work-for-the-window-is-done-in-a-frame
  (let ((window (rl:make-offscreen-window 20 20)) (done '()))
    (let ((rl::*open* window) (rl::*jobs* '()))
      (rl:call-in-window (lambda () (error "A mistake in the work.")))
      (rl:call-in-window (lambda () (push :second done)))
      ;; A mistake in it can be put right as one in a frame can, and the work after it is not lost.
      (handler-bind ((error (lambda (condition)
                              (declare (ignore condition))
                              (push (and (find-restart 'rl:retry-frame) (find-restart 'rl:close-window) :restarts) done)
                              (invoke-restart 'rl:skip-frame))))
        (rl:frame window 'blank))
      (rl:frame window 'blank)
      (is (equal '(:second :restarts) done))
      ;; What comes too late for a window is not left for the next one.
      (rl:call-in-window #'rl:close-window)
      (rl::forget-open-window)
      (is (null rl::*jobs*)))))

(test another-thread-asks-for-a-frame
  (let ((window (rl:make-offscreen-window 20 20)) (before rl::*open*))
    (unwind-protect
         (progn (setf rl::*open* window)
                (bt:join-thread (bt:make-thread (lambda () (rl:request-frame 2))))
                (is (= 2 (rl::win-wanted window))))
      (setf rl::*open* before))))

(test a-picture-that-cannot-be-saved-loses-no-other
  (let ((window (rl:make-offscreen-window 20 20)))
    (uiop:with-temporary-file (:pathname path :type "png")
      (handler-bind ((error (lambda (condition) (declare (ignore condition)) (invoke-restart 'continue))))
        (rl:frame window (lambda ()
                           (rl:clear rl:+red+)
                           (rl:save-screenshot path)
                           ;; A file is not a directory.
                           (rl:save-screenshot (format nil "~A/no.png" (namestring path))))))
      (is (= rl:+red+ (rl:pixel (rl:load-image path) 5 5))))))

(test the-clock-goes-on-while-the-window-waits
  (let* ((window (rl:make-offscreen-window 20 20)) (times '())
         (step (rl::frame-stepper window (lambda () (push (list (rl:elapsed-time) (rl:frame-time)) times)) nil t)))
    (dotimes (i 4) (funcall step))
    (is (= 3 (length times)) "After three frames nothing happens, and it waits.")
    (sleep 0.2)
    (rl:post-event window '(:key-down :a))
    (funcall step)
    (destructuring-bind ((time dt) (before first-dt) &rest more) times
      (declare (ignore first-dt more))
      ;; The clock that is read goes in steps of some thousandths of a second.
      (is (<= 0.15 (- time before)))
      (is (near dt 1/60 0.001) "The frame after a wait is no longer than others."))))

(test the-first-frames-are-counted-right
  (let ((window (rl:make-offscreen-window 20 20)) (seen '()))
    (dotimes (i 5) (rl:frame window (lambda () (push (rl:fps) seen))))
    (is (equal '(60 60 60 60 60) seen))))

(test time-in-the-debugger-is-not-made-up-for
  (let* ((window (rl:make-offscreen-window 20 20)) (times '()) (fail t)
         (step (rl::frame-stepper window (lambda ()
                                           (push (rl:frame-time) times)
                                           (when (shiftf fail nil) (sleep 0.3) (error "Something to look at.")))
                                  nil nil)))
    (handler-bind ((error (lambda (condition) (declare (ignore condition)) (invoke-restart 'rl:skip-frame))))
      (funcall step))
    (funcall step)
    (is (< (first times) 0.2))))

(test a-voice-that-waits-keeps-no-window-awake
  (let* ((window (rl:make-offscreen-window 20 20)) (drawn 0)
         (step (rl::frame-stepper window
                                  (lambda () (when (= 1 (incf drawn)) (setf (rl:voice-paused (rl:play-sound (rl:tone 440 1))) t)))
                                  nil t)))
    (dotimes (i 6) (funcall step))
    (is (= 3 drawn))))

(test a-frame-goes-on-after-the-frames-inside-it
  (let ((window (rl:make-offscreen-window 20 20)) (inside 0) outer inner)
    (uiop:with-temporary-file (:pathname path :type "png")
      (let ((image (rl:frame window (lambda ()
                                      (rl:clear rl:+red+)
                                      (rl:set-cursor :text)
                                      (rl:expect-back)
                                      (rl:save-screenshot path)
                                      (setf outer rl::*atlas*)
                                      (rl:frames-until (lambda ()
                                                         (rl:clear rl:+blue+)
                                                         (rl:keep-picture)
                                                         (setf inner rl::*atlas*)
                                                         (< 2 (incf inside))))
                                      (rl:draw-rectangle 0 0 5 5 rl:+green+)))))
        (is (= 3 inside))
        (is (= rl:+green+ (rl:pixel image 2 2)) "It is drawn, though the last frame inside kept its picture.")
        (is (= rl:+red+ (rl:pixel (rl:load-image path) 10 10)) "The picture it asked for is of itself.")
        (is (eq :text (rl::win-cursor window)))
        (is-true (rl::win-back window))
        ;; The frames inside may fill their atlas and empty it; the one around has drawn with places in its own.
        (is (not (eq outer inner)))
        (is (eq outer (rl::win-atlas window)))))))

(test a-window-in-memory-has-voices-of-its-own
  (let ((rl::*voices* '()) (window (rl:make-offscreen-window 20 20)) (sound (rl:tone 440 0.1)) playing)
    (rl:frame window (lambda () (rl:play-sound sound) (setf playing (rl:playing-p sound))))
    (is-true playing)
    (is (null rl::*voices*))
    ;; Nobody hears it, but it still ends.
    (dotimes (i 20) (rl:frame window (lambda () (setf playing (rl:playing-p sound)))))
    (is-false playing)))

(test a-finger-left-of-the-window-still-moves
  (let ((moved nil))
    (with-frames () (setf moved (rl:mouse-dy))
      (frames '((:mouse-down :left 1 :touch -3 100)) '((:mouse-move -3 140 0 40 :touch)))
      (is (= 40 moved)))))

(test a-long-frame-takes-a-fling-no-farther
  (flet ((glide (first)
           (let ((input (rl::make-input)) (total 0.0))
             (setf (rl::input-pointer input) :touch (rl::input-speed-y input) 1200.0)
             (loop for dt = first then 1/60
                   do (rl::follow-finger input (float dt 1.0))
                      (incf total (rl::input-pan-y input))
                   until (zerop (rl::input-speed-y input)))
             total)))
    (is (near (glide 1/60) (glide 0.5) 10))
    (is (near (glide 1/60) (glide 3) 10))))

(test everything-exported-is-documented
  (dolist (package '(#:raclette #:raclette.ui #:raclette.layout))
    (do-external-symbols (symbol package)
      (is (or (documentation symbol 'function) (documentation symbol 'variable) (documentation symbol 'type)
              (documentation (list 'setf symbol) 'function)
              ;; Restarts and the names of conditions and colours
              (member symbol '(rl:retry-frame rl:skip-frame)))
          "~S has no documentation." symbol))))

(defun soon (function)
  "Wait until FUNCTION returns true, but not for ever."
  (loop repeat 500 thereis (funcall function) do (sleep 0.01)))

#+sbcl ; the workbench is a debugger for SBCL
(test the-workbench-debugs
  (flet ((stop () workbench::*stop*)
         (choose (name)
           (workbench::choose-restart
            (find name (workbench::stop-restarts workbench::*stop*) :key #'restart-name)))
         (level-names () (mapcar #'workbench::level-name (workbench::stop-levels workbench::*stop*))))
    (workbench::submit "(average '())")
    (is (soon #'stop))
    (is (typep (workbench::stop-condition (stop)) 'division-by-zero))
    (is (member 'workbench::average (level-names)))
    (is (member "count" (workbench::level-variables (first (workbench::stop-levels (stop)))) :key #'first :test #'string=))
    (choose 'workbench::give-up)
    (is (soon (lambda () (not workbench::*busy*))))
    (workbench::toggle-breakpoint 'workbench::sum)
    (workbench::submit "(average '(2 4))")
    (is (soon #'stop))
    (choose 'continue)
    (is (soon (lambda () (eql 3 workbench::*result*))))
    (workbench::toggle-breakpoint 'workbench::sum)
    (is (null workbench::*breakpoints*))))

(test every-example-draws
  (dolist (name '(#:hello #:shapes #:bricks #:paint #:space #:shader #:widgets #:tasks #:page #:sounds #:signals #+sbcl #:workbench))
    (let ((window (rl:make-offscreen-window 900 600)) (frame (uiop:find-symbol* '#:frame (format nil "RACLETTE-EXAMPLES.~A" name))))
      (finishes (dotimes (i 5) (rl:frame window frame '(:mouse-move 200 200)))))))
