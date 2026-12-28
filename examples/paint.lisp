;;;; Paint: a canvas that keeps what is drawn on it, and a camera to look at it
;;;; from near and far.
;;;;
;;;; Draw with the left button, move with the right, zoom with the wheel. C
;;;; clears, S saves the picture to paint.png.

(defpackage #:raclette-examples.paint
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette))
  (:export #:main #:frame))
(in-package #:raclette-examples.paint)

(defvar *colors* (list rl:+black+ rl:+red+ rl:+orange+ rl:+gold+ rl:+lime+ rl:+sky-blue+ rl:+blue+ rl:+purple+ rl:+white+))

(defstruct painting
  (canvas (rl:make-canvas 1200 800))
  (fresh t)                             ; it is yet to be made white
  (color rl:+blue+)
  (size 12)
  (x 40.0) (y 70.0) (zoom 0.6)          ; where the camera is
  (last nil))                           ; where the brush was

(defvar *painting* (make-painting))

(defun canvas-point (painting)
  "Where on the canvas the mouse is."
  (values (/ (- (rl:mouse-x) (painting-x painting)) (painting-zoom painting))
          (/ (- (rl:mouse-y) (painting-y painting)) (painting-zoom painting))))

(defun zoom (painting factor)
  "Zoom so that what is under the mouse stays there."
  (multiple-value-bind (x y) (canvas-point painting)
    (setf (painting-zoom painting) (rl:clamp (* factor (painting-zoom painting)) 0.1 20.0)
          (painting-x painting) (- (rl:mouse-x) (* x (painting-zoom painting)))
          (painting-y painting) (- (rl:mouse-y) (* y (painting-zoom painting))))))

(defun paint (painting)
  ;; All of its width is seen at first, also on a telephone.
  (when (and (painting-fresh painting) (< (rl:window-width) 760))
    (setf (painting-zoom painting) (/ (rl:window-width) 1200.0) (painting-x painting) 0.0))
  (rl:with-canvas ((painting-canvas painting))
    (when (or (painting-fresh painting) (rl:key-pressed-p :c))
      (rl:clear rl:+white+)
      (setf (painting-fresh painting) nil))
    (cond ((and (rl:mouse-down-p) (> (rl:mouse-y) 48) (not (rest (rl:fingers))))
           (multiple-value-bind (x y) (canvas-point painting)
             (destructuring-bind (last-x last-y) (or (painting-last painting) (list x y))
               (rl:draw-line last-x last-y x y (painting-color painting) :thickness (painting-size painting))
               (rl:draw-circle x y (/ (painting-size painting) 2) (painting-color painting)))
             (setf (painting-last painting) (list x y))))
          (t (setf (painting-last painting) nil)))))

(defun draw-palette (painting)
  (rl:draw-rectangle 0 0 (rl:window-width) 48 #x22252DFF)
  (loop for color in *colors* for x from 28 by 36
        do (when (= color (painting-color painting)) (rl:draw-circle x 24 16 rl:+white+ :outline 2))
           (rl:draw-circle x 24 12 color)
           (when (and (rl:mouse-pressed-p) (rl:point-in-circle-p (rl:mouse-x) (rl:mouse-y) x 24 16))
             (setf (painting-color painting) color)))
  (rl:draw-text (format nil "~D%~:[~;   left: draw   right: move   wheel: zoom   C: clear   S: save~]"
                        (round (* 100 (painting-zoom painting))) (> (rl:window-width) 760))
                (if (> (rl:window-width) 760) 370 350) 14 rl:+light-gray+ :size 15))

(defun frame ()
  (let ((painting *painting*))
    (unless (zerop (rl:mouse-wheel)) (zoom painting (expt 1.15 (rl:mouse-wheel))))
    (when (or (rl:mouse-down-p :right) (rest (rl:fingers))) ; two fingers move it, and a pinch zooms like the wheel
      (incf (painting-x painting) (rl:mouse-dx))
      (incf (painting-y painting) (rl:mouse-dy)))
    (paint painting)
    (when (rl:key-pressed-p :s)
      (rl:save-image (rl:canvas-image (painting-canvas painting)) "paint.png"))
    (rl:clear #x3A3E49FF)
    (rl:with-transform (:x (painting-x painting) :y (painting-y painting) :scale (painting-zoom painting))
      (rl:draw-image (painting-canvas painting) 0 0))
    (draw-palette painting)))

(defun main ()
  (rl:run 'frame :title "Paint" :width 960 :height 640))
