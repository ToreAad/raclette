;;;; Hello: a window with some text in it.
;;;;
;;;; FRAME draws the whole window, sixty times a second. Run this from a REPL
;;;; with (raclette-examples.hello:main), change FRAME in the editor, compile
;;;; it (C-c C-c), and see the window change.

(defpackage #:raclette-examples.hello
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette))
  (:export #:main #:frame))
(in-package #:raclette-examples.hello)

(defun frame ()
  (rl:clear rl:+ray-white+)
  (let* ((message "Congratulations! You opened a window.")
         (size (min 28 (/ (rl:window-width) 20)))) ; smaller on a telephone
    (rl:draw-text message
                  (/ (- (rl:window-width) (rl:text-width message :size size)) 2)
                  (- (/ (rl:window-height) 2) 20)
                  rl:+dark-gray+ :size size))
  (rl:draw-text (format nil "~D frames a second" (rl:fps)) 12 10 rl:+gray+ :size 16))

(defun main ()
  (rl:run 'frame :title "Hello" :width 800 :height 450))
