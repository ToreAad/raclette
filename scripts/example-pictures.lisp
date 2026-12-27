;;;; Draw the examples without a window, for the documentation and to see that
;;;; they work: docs/images/<name>.png. Run it with "just pictures".

(require :asdf)
(asdf:load-system "raclette/examples")

(defpackage #:raclette-pictures
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui)))
(in-package #:raclette-pictures)

(defun picture (name width height &key (frames 40) (events '()) (mouse '(-10 -10)) setup)
  "Draw some FRAMES of the example NAME and save the last. EVENTS are lists of a
frame's number and the events before it."
  (setf ui:*style* ui:*dark-style*)
  (let ((window (rl:make-offscreen-window width height))
        (function (uiop:find-symbol* '#:frame (format nil "RACLETTE-EXAMPLES.~:@(~A~)" name)))
        (image nil))
    (when setup (funcall setup))
    (dotimes (i frames)
      (setf image (apply #'rl:frame window function
                         (append (when (zerop i) (list (list* :mouse-move mouse)))
                                 (rest (assoc i events))))))
    (let ((path (asdf:system-relative-pathname "raclette" (format nil "docs/images/~A.png" name))))
      (rl:save-image image path)
      (format t "~A~%" path))))

(defun click (frame x y)
  "Events that click at X, Y."
  (list (list frame (list :mouse-move x y)) (list (+ 1 frame) '(:mouse-down :left)) (list (+ 2 frame) '(:mouse-up :left))))

(defun stroke (frame points)
  "Events that draw through POINTS, a list of (x y)."
  (append (list (list frame (list* :mouse-move (first points))) (list (1+ frame) '(:mouse-down :left)))
          (loop for point in (rest points) for i from (+ 2 frame) collect (list i (list* :mouse-move point)))
          (list (list (+ frame 1 (length points)) '(:mouse-up :left)))))

(picture "hello" 800 450)
(picture "shapes" 800 600 :frames 60)
(picture "bricks" 800 500 :frames 110 :events (list (list 20 '(:key-down :space)) (list 60 '(:mouse-move 520 300))))
(picture "paint" 960 640 :frames 120
         :events (append (stroke 5 (loop for i from 0 to 40
                                         collect (list (+ 200 (* i 13)) (round (+ 320 (* 110 (sin (* i 0.35))))))))
                         (click 55 64 24)
                         (stroke 60 (loop for i from 0 to 30
                                          collect (list (round (+ 460 (* 130 (cos (* i 0.21)))))
                                                        (round (+ 320 (* 130 (sin (* i 0.21))))))))))
(picture "space" 900 560 :mouse '(515 245) :frames 50)
(picture "widgets" 960 720 :frames 130)
(picture "tasks" 460 560)
(picture "page" 920 620 :mouse '(100 170))
(picture "sounds" 616 440 :events (list (list 38 '(:key-down :d) '(:key-down :j))))
(picture "signals" 800 560 :frames 700 :mouse '(560 180))
(picture "workbench" 1280 800 :frames 150
         :setup (lambda ()
                  (funcall (uiop:find-symbol* '#:show-source '#:raclette-examples.workbench)
                           (uiop:find-symbol* '#:average '#:raclette-examples.workbench)))
         :events (list (list 5 '(:mouse-move 500 783)) (list 6 '(:mouse-down :left)) (list 7 '(:mouse-up :left))
                       (list 8 '(:key-down :return)) (list 9 '(:key-up :return))
                       (list 30 '(:text "(average '())")) (list 31 '(:key-down :return)) (list 32 '(:key-up :return))))
(sb-ext:exit :code 0 :abort t)          ; the workbench's evaluator still waits
