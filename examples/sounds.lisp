;;;; Sounds: a keyboard instrument. The middle row of letters are the white keys
;;;; and the row above it the black ones; the mouse plays too.

(defpackage #:raclette-examples.sounds
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui))
  (:export #:main #:frame))
(in-package #:raclette-examples.sounds)

(defvar *keys* '(:a :w :s :e :d :f :t :g :y :h :u :j :k)
  "The computer's keys, a half tone apart, from C.")

(defvar *shape* :triangle)
(defvar *length* 0.9)
(defvar *cache* (make-hash-table :test #'equal))

(defun note (half-tones)
  "The sound HALF-TONES over middle C, made the first time it is asked for."
  (let ((key (list half-tones *shape* *length*)))
    (or (gethash key *cache*)
        (setf (gethash key *cache*)
              (rl:tone (* 261.63 (expt 2 (/ half-tones 12))) *length* :shape *shape* :volume 0.3 :release (* 0.9 *length*))))))

(defun black-p (half-tones) (member (mod half-tones 12) '(1 3 6 8 10)))

(defun key-rectangle (half-tones)
  "Where the piano key is: x, y, width and height, as values. The eight white ones fit in the window."
  (let ((whites (count-if-not #'black-p (loop for i below half-tones collect i)))
        (step (min 72 (/ (- (rl:window-width) 40) 8))))
    (if (black-p half-tones)
        (values (+ 20 (* whites step) (* -0.3 step)) 200 (* 0.6 step) 130)
        (values (+ 20 (* whites step)) 200 (- step 2) 220))))

(defun key-at (x y)
  (flet ((over (n) (multiple-value-call #'rl:point-in-rectangle-p x y (key-rectangle n))))
    (let ((all (loop for n below 13 when (over n) collect n)))
      (or (find-if #'black-p all) (first all)))))

(defvar *held* '() "The keys that were held in the last frame.")

(defun held-keys ()
  "The keys under the mouse if it is down, or under each finger, for chords."
  (unless (ui:wants-mouse-p)
    (remove nil (cons (when (or (rl:mouse-down-p) (rl:mouse-pressed-p)) (key-at (rl:mouse-x) (rl:mouse-y)))
                      (loop for (nil x y) in (rl:fingers) collect (key-at x y))))))

(defun frame ()
  (rl:clear #x23262EFF)
  (let ((before (shiftf *held* (held-keys))))
    (loop for key in *keys* for n from 0
          do (when (or (rl:key-pressed-p key) (and (member n *held*) (not (member n before)))) (rl:play-sound (note n)))))
  (dolist (black '(nil t))              ; black keys lie over white ones
    (loop for key in *keys* for n from 0
          when (eq black (and (black-p n) t))
            do (multiple-value-bind (x y width height) (key-rectangle n)
                 (let ((down (or (rl:key-down-p key) (member n *held*))))
                   (rl:draw-rectangle x y width height (cond (down rl:+orange+) (black #x17191FFF) (t rl:+ray-white+))
                                      :radius '(0 0 6 6))
                   (rl:draw-text (string key) (+ x (/ width 2) -5) (+ y height -28) (if black rl:+light-gray+ rl:+gray+)
                                 :size 16)))))
  (ui:with-ui ()
    (ui:window ("Tone" :x 20 :y 20 :width (min 380 (- (rl:window-width) 40)) :height 170 :fixed t :title-bar nil)
      (ui:combo "Shape" *shape* '(:sine :triangle :square :saw :noise) :key #'string-capitalize)
      (ui:slider "Length" *length* 0.1 3.0 :format "~,1F s")
      (ui:slider "Volume" rl:*volume* 0.0 1.0 :format 2))))

(defun main ()
  (ui:reset-ui)
  (rl:run 'frame :title "Sounds" :width 616 :height 440))
