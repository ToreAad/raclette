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

(defun check (name limit)
  "Draw the example NAME both ways. LIMIT is how different the pictures may be."
  (let ((frame (uiop:find-symbol* '#:frame (format nil "RACLETTE-EXAMPLES.~A" name)))
        (path (merge-pathnames (format nil "~(~A~).png" name) *folder*))
        (count 0))
    ;; The window on the desktop has the user interface that the one before it left.
    (ui:reset-ui)
    (rl:run (lambda ()
              (funcall frame)
              (when (= (incf count) 5) (rl:save-screenshot path))
              (when (= count 7) (rl:close-window)))
            :title (string name) :width 800 :height 600 :vsync nil)
    (let* ((window (rl:make-offscreen-window 800 600))
           (software (progn (dotimes (i 5) (rl:frame window frame)) (rl:frame window frame)))
           (opengl (rl:load-image path))
           (same-size (and (= (rl:image-width opengl) 800) (= (rl:image-height opengl) 600)))
           (difference (if same-size (difference opengl software) 1.0)))
      (format t "~(~10A~) ~,2F% differs, at most ~,2F%~%" name (* 100 difference) (* 100 limit))
      (unless (<= difference limit) (setf *failed* t)))))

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
(uiop:quit (if *failed* 1 0))
