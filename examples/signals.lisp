;;;; Signals: plots of data that keeps coming. Two signals are measured as time
;;;; goes by, and below them how much memory Lisp uses. Zoom with the wheel, move
;;;; the plot with the mouse, and point at it to read it; a double click goes back.

(defpackage #:raclette-examples.signals
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui))
  (:export #:main #:frame))
(in-package #:raclette-examples.signals)

(defconstant +most+ 20000 "How many samples are kept, at least.")

(defun make-column () (make-array 1024 :adjustable t :fill-pointer 0))

;;; Each is a column of numbers, and what belongs together has the same index.
(defvar *times* (make-column))
(defvar *pressures* (make-column))
(defvar *flows* (make-column))
(defvar *memory* (make-column))

(defvar *measuring* t)
(defvar *seconds* 10 "How much of the past is in view.")

(defun add-sample (column value)
  "Put VALUE at the end of COLUMN. When there are very many, the older half goes."
  (when (>= (length column) (* 2 +most+))
    (replace column column :start2 +most+)
    (setf (fill-pointer column) +most+))
  (vector-push-extend value column))

(defvar *cost* #+sbcl "Memory in use, MB" #-sbcl "Time for a frame, ms" "What the lower plot shows.")
(defun cost ()
  "What the program costs: how much memory Lisp uses, or where it does not tell, how long a frame takes."
  #+sbcl (/ (sb-kernel:dynamic-usage) 1e6)
  #-sbcl (* 1000 (rl:frame-time)))

(defun measure (time)
  "What instruments would tell at TIME. The one for the flow falls out now and then."
  (flet ((noise (size) (- (random size) (/ size 2))))
    (add-sample *times* time)
    (add-sample *pressures* (+ 4 (sin (* 1.3 time)) (* 0.4 (sin (* 5.1 time))) (noise 0.15)))
    (add-sample *flows* (when (< (mod time 7) 6.5) (+ 2 (* 0.8 (cos (* 0.7 time))) (noise 0.1))))
    (add-sample *memory* (cost))))

(defun latest (column) (aref column (1- (length column))))

(defun show-plots ()
  (let* ((now (latest *times*)) (start (- now *seconds*)) (half (/ (- (ui:available-height) 60) 2)))
    (ui:text "Instruments")
    (ui:plot "instruments" (list (list "Pressure, bar" *pressures* :xs *times*) (list "Flow, l/s" *flows* :xs *times*))
             :x-low start :x-high now :low 0 :height half :x-format "~,1F s")
    (ui:text "~A" *cost*)
    (ui:plot "memory" (list (list nil *memory* :xs *times*)) :x-low start :x-high now :low 0 :height :fill :x-format "~,1F s")))

(defun frame ()
  (rl:clear #x16181DFF)
  (when (or *measuring* (zerop (length *times*))) (measure (rl:elapsed-time)))
  (ui:with-ui ()
    (ui:window ("Signals" :x 0 :y 0 :width (rl:window-width) :height (rl:window-height) :fixed t :title-bar nil)
      (ui:checkbox "Measure" *measuring*)
      (ui:same-line)
      (ui:slider "Seconds" *seconds* 1 60 :width 180)
      (show-plots))))

(defun main ()
  ;; Time begins anew with the window, and a plot wants its times in order.
  (dolist (column (list *times* *pressures* *flows* *memory*)) (setf (fill-pointer column) 0))
  (rl:run 'frame :title "Signals" :width 800 :height 560))
