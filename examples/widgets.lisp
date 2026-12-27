;;;; Widgets: every widget of raclette.ui in one window. How each is made is in
;;;; the source of UI:DEMO, src/ui/demo.lisp: put the cursor on it and press M-.

(defpackage #:raclette-examples.widgets
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui))
  (:export #:main #:frame))
(in-package #:raclette-examples.widgets)

(defvar *ground* #x2B3240FF)
(defvar *seconds* (make-array 120 :initial-element 0.0))

(defun frame ()
  (rl:clear *ground*)
  (replace *seconds* *seconds* :start2 1)
  (setf (aref *seconds* 119) (* 1000 (rl:frame-time)))
  (ui:with-ui ()
    (ui:demo)
    (ui:window ("This window" :x 540 :y 40)
      (ui:color-field "Ground" *ground*)
      (ui:plot-lines "Frame time" *seconds* :low 0 :height 60
                                             :overlay (format nil "~,1F ms" (aref *seconds* 119))))))

(defun main ()
  (ui:reset-ui)
  (rl:run 'frame :title "Widgets" :width 960 :height 720))
