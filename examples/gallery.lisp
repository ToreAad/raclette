;;;; Gallery: a list of the examples, to open one after another. It is what a telephone
;;;; begins with: see docs/android.md.

(defpackage #:raclette-examples.gallery
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui))
  (:export #:main #:frame))
(in-package #:raclette-examples.gallery)

(defvar *examples*
  '(("Widgets" "every widget there is") ("Tasks" "a list that is kept in a file") ("Bricks" "a game")
    ("Paint" "a canvas, and a camera over it") ("Space" "three dimensions") ("Shapes" "all that can be drawn")
    ("Page" "a layout that fits itself to the screen") ("Sounds" "a keyboard to play on") ("Signals" "plots that move")
    ("Shader" "the graphics card at work") ("Hello" "the least there is")))

(defvar *chosen* nil "The example to open next.")

(defun frame ()
  (rl:clear #x1D2027FF)
  (ui:with-ui ()
    (ui:window ("Gallery" :x 0 :y 0 :width (rl:window-width) :height (rl:window-height) :fixed t :title-bar nil)
      (ui:heading "raclette")
      (loop for (name about) in *examples*
            do (when (ui:button name :width :fill :primary (equal name "Widgets"))
                 (setf *chosen* name)
                 (rl:close-window))
               (ui:dim-text "~A" about)))))

(defun main ()
  (loop
    (setf *chosen* nil)
    (ui:reset-ui)
    (rl:run 'frame :title "raclette" :width 420 :height 640 :idle t)
    (unless *chosen* (return))
    (funcall (find-symbol "MAIN" (format nil "RACLETTE-EXAMPLES.~:@(~A~)" *chosen*)))))
