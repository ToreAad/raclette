;;;; Draw the examples with OpenGL and compare them with what the software
;;;; renderer draws. This opens real windows; without a screen, set
;;;; SDL_VIDEODRIVER=offscreen, as "nix flake check" does.

(require :asdf)
(asdf:load-system "raclette/examples")

(defpackage #:raclette-gl-check
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui)))
(in-package #:raclette-gl-check)

(defvar *failed* nil)
(defvar *folder* (uiop:ensure-directory-pathname (or (uiop:getenvp "RACLETTE_GL_PICTURES") (uiop:temporary-directory))))

(defun difference (a b)
  "The share of pixels that are clearly different in the images A and B."
  (/ (loop for p across (rl:image-pixels a) for q across (rl:image-pixels b)
           count (loop for shift in '(8 16 24) thereis (> (abs (- (ldb (byte 8 shift) p) (ldb (byte 8 shift) q))) 40)))
     (float (length (rl:image-pixels a)))))

(defvar *frame-number* 0 "Which frame of a scene is being drawn, from 1, in either renderer.")

(defun both-ways (name frame)
  "What OpenGL and the software draw of FRAME in its fifth frame, as two images."
  (let ((path (merge-pathnames (format nil "~(~A~).png" name) *folder*)) (density 1))
    ;; The window on the desktop has the user interface that the one before it left.
    (ui:reset-ui)
    (setf *frame-number* 0)
    (rl:run (lambda ()
              (incf *frame-number*)
              (funcall frame)
              (setf density (rl:window-density)) ; which the desktop chooses
              (when (= *frame-number* 5) (rl:save-screenshot path))
              (when (= *frame-number* 7) (rl:close-window)))
            :title (string name) :width 800 :height 600 :vsync nil)
    (setf *frame-number* 0)
    (let ((window (rl:make-offscreen-window 800 600 :density density)) (software nil))
      (dotimes (i 5) (setf software (rl:frame window (lambda () (incf *frame-number*) (funcall frame)))))
      (rl:save-image software (merge-pathnames (format nil "~(~A~)-software.png" name) *folder*))
      (values (rl:load-image path) software))))

(defun compare (name frame limit)
  "Draw FRAME both ways. LIMIT is how different the pictures may be."
  (multiple-value-bind (opengl software) (both-ways name frame)
    (let* ((same-size (and (= (rl:image-width opengl) (rl:image-width software))
                           (= (rl:image-height opengl) (rl:image-height software))))
           (difference (if same-size (difference opengl software) 1.0)))
      (format t "~(~10A~) ~,2F% differs, at most ~,2F%~%" name (* 100 difference) (* 100 limit))
      (unless (<= difference limit) (setf *failed* t)))))

(defun check (name limit)
  "Draw the example NAME both ways. LIMIT is how different the pictures may be."
  (compare name (uiop:find-symbol* '#:frame (format nil "RACLETTE-EXAMPLES.~A" name)) limit))

;;; Scenes of what the two renderers once drew differently.

(defun light (image)
  "How much white there is in IMAGE, in pixels. OpenGL smooths a line over more of them than the software does."
  (round (reduce #'+ (rl:image-pixels image) :key #'rl:red) 255))

(defun check-space ()
  "Lines that end far outside the picture are whole in both, and neither draws what is beyond the far plane."
  (multiple-value-bind (opengl software)
      (both-ways "space-far" (lambda ()
                               (rl:clear rl:+black+)
                               (rl:with-camera-3d ((rl:make-camera :far 60))
                                 (rl:draw-grid 100 1 :color rl:+white+ :axis-color rl:+white+)
                                 (rl:draw-cube (rl:vec3 -40 -40 -40) 10 10 10 rl:+white+))))
    (format t "lines in space: ~D pixels by OpenGL, ~D by software~%" (light opengl) (light software))
    (unless (and (plusp (light opengl)) (< 0.7 (/ (light software) (light opengl)) 1.4))
      (setf *failed* t))))

(defvar *checkers* (rl:generate-image 4 4 (lambda (x y) (if (evenp (+ x y)) rl:+red+ rl:+blue+))))

(defun blends ()
  (rl:clear (rl:rgba 100 100 100))
  (rl:with-blend (:multiply)
    (rl:draw-rectangle 20 20 200 200 (rl:rgba 255 255 255 128))
    (rl:draw-circle 400 120 90 (rl:rgba 255 128 0 128))
    (rl:draw-text "Through a filter" 20 240 rl:+black+ :size 60))
  ;; A clear image that is turned replaces what is there.
  (rl:draw-rectangle 500 300 250 250 rl:+red+)
  (rl:with-blend (:replace) (rl:draw-image (rl:make-image 150 150) 550 350 :rotation 10))
  ;; The filter of an image is changed after the card has it.
  (setf (rl:image-filter *checkers*) (if (< *frame-number* 3) :linear :nearest))
  (rl:draw-image *checkers* 20 330 :width 240 :height 240))

(defun check-uniforms ()
  "A uniform has the value that WITH-SHADER gives it for as long as that lasts."
  (let ((shader (rl:make-shader "uniform float strength;
vec4 effect(vec4 color, sampler2D image, vec2 uv, vec2 position) { return vec4(strength, 0.0, 1.0 - strength, 1.0); }"))
        (path (merge-pathnames "uniforms.png" *folder*)) (count 0) (density 1))
    (rl:run (lambda ()
              (rl:clear rl:+black+)
              (setf density (rl:window-density))
              (rl:with-shader (shader :strength 1) (rl:draw-rectangle 0 0 100 100 rl:+white+))
              (rl:with-shader (shader) (rl:draw-rectangle 200 0 100 100 rl:+white+))
              (when (= (incf count) 5) (rl:save-screenshot path))
              (when (= count 7) (rl:close-window)))
            :width 400 :height 200 :vsync nil)
    (let* ((image (rl:load-image path))
           (seen (list (rl:pixel image (* 50 density) (* 50 density)) (rl:pixel image (* 250 density) (* 50 density)))))
      (unless (equal seen (list #xFF0000FF #x0000FFFF))
        (format t "A uniform kept the value of another WITH-SHADER: ~{~8,'0X ~}~%" seen)
        (setf *failed* t)))))

(defun check-canvas ()
  "What is drawn on a canvas is there when the window has closed and in the next."
  (let ((canvas (rl:make-canvas 40 40)) (seen nil))
    (rl:run (lambda () (rl:with-canvas (canvas) (rl:clear rl:+red+)) (rl:close-window)) :vsync nil)
    (rl:run (lambda ()
              (setf seen (rl:pixel (rl:canvas-image canvas) 20 20))
              (rl:clear rl:+black+)
              (rl:draw-image canvas 0 0)
              (rl:close-window))
            :vsync nil)
    (unless (= rl:+red+ (rl:pixel canvas 20 20) seen)
      (format t "A canvas lost what was on it.~%")
      (setf *failed* t))))
(check-canvas)

(defun check-own-loop (software)
  "A window with no RUN shows, resizes and tells what is drawn, by OpenGL or without."
  (let ((window (rl:open-window :width 200 :height 100 :in-pixels t :vsync nil :software software)))
    (flet ((expect (what true) (unless true (format t "~A: ~A~%" what (rl:window-information window)) (setf *failed* t))))
      (expect "Wrong renderer" (eq (and software t) (and (getf (rl:window-information window) :software) t)))
      (dotimes (i 3)
        (rl:window-events window)
        (rl:begin-drawing window)
        (rl:with-drawing (window) (rl:clear rl:+black+) (rl:draw-rectangle 0 0 20 20 rl:+red+))
        (rl:with-drawing (window) (rl:draw-rectangle 150 50 20 20 rl:+green+))
        (rl:show-window window))
      (let ((image (rl:window-image window)))
        (expect "Wrong size" (= 200 (rl:image-width image) (rl:window-width window)))
        (expect "Wrong picture" (equal (list rl:+red+ rl:+green+ rl:+black+)
                                       (list (rl:pixel image 10 10) (rl:pixel image 160 60) (rl:pixel image 100 50)))))
      (rl:resize-window 300 150 window)
      (rl:window-events window 0.1)
      (rl:begin-drawing window)
      (rl:with-drawing (window) (rl:clear rl:+blue+))
      (expect "Not resized" (= 300 (rl:image-width (rl:window-image window)) (rl:window-width window)))
      (setf (rl:clipboard window) "blåbær")
      (expect "Clipboard" (equal "blåbær" (rl:clipboard window)))
      (let ((output (rl:open-sound-output :rate 22050 :channels 1)))
        (expect "No sound" output)
        (when output
          (rl:queue-samples output (make-array 22050 :element-type '(signed-byte 16) :initial-element 0))
          (expect "Sound queue" (< 15000 (rl:queued-samples output) 22051))
          (rl:clear-samples output)
          (expect "Sound not cleared" (zerop (rl:queued-samples output)))
          (rl:close-sound-output output)))
      (rl:close-window window))))
(check-own-loop nil)
(check-own-loop t)

(defun check-stopping ()
  "What the system asks a program to stop with closes its window, and RUN returns. On Unix that is a signal,
which later is SBCL's again."
  (dotimes (i 2)
    (let ((frames 0))
      (rl:run (lambda ()
                (rl:clear rl:+black+)
                (when (= (incf frames) 3)
                  (uiop:run-program (list #-win32 "kill" #-win32 "-TERM" #+win32 "taskkill" #+win32 "/PID"
                                          (princ-to-string (sb-unix:unix-getpid)))))
                (when (= frames 600) (rl:close-window)))
              :vsync nil :fps 60)
      (unless (<= 3 frames 599)
        (format t "Being told to stop did not close the window.~%")
        (setf *failed* t)))))
(check-stopping)

#-win32
(defun check-stopping-while-waiting ()
  "A program that waits long for events hears of it soon, whichever thread gets the signal."
  (let ((window (rl:open-window :width 200 :height 100 :vsync nil)) (start (get-internal-real-time)))
    (sb-thread:make-thread (lambda () (sleep 0.3) (sb-unix:unix-kill (sb-unix:unix-getpid) sb-unix:sigterm)))
    (flet ((seconds () (/ (- (get-internal-real-time) start) internal-time-units-per-second)))
      (loop until (or (find :close (rl:window-events window 10) :key #'first) (> (seconds) 10)))
      (unless (< (seconds) 2)
        (format t "A waiting program was not told to stop.~%")
        (setf *failed* t)))
    (rl:close-window window)))
#-win32
(check-stopping-while-waiting)

;; What moves with the clock may differ more; a shader is not drawn in software.
(check '#:hello 0.01)
(check '#:shapes 0.06)
(check '#:bricks 0.02)
(check '#:paint 0.02)
(check '#:space 0.05)
(check '#:shader 1.0)
(check '#:widgets 0.03)
(check '#:tasks 0.02)
(check '#:page 0.02)
(check '#:sounds 0.02)
(check '#:signals 0.05)
(compare "blends" 'blends 0.01)
(check-space)
(check-uniforms)
(uiop:quit (if *failed* 1 0))
