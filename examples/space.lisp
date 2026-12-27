;;;; Space: a camera in three dimensions, light, a mesh, and finding what the
;;;; mouse points at. Drag to look around, and use the wheel to go nearer.

(defpackage #:raclette-examples.space
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette))
  (:export #:main #:frame))
(in-package #:raclette-examples.space)

(defvar *camera* (rl:make-camera :position (rl:vec3 7 6 10) :target (rl:vec3 0 1 0)))

(defun torus (radius thickness &optional (around 48) (across 20))
  "A ring, as a mesh: points, and triangles that join them."
  (flet ((point (i j)
           (let ((a (* 2 pi (/ i around))) (b (* 2 pi (/ j across))))
             (rl:vec3 (* (+ radius (* thickness (cos b))) (cos a))
                      (* thickness (sin b))
                      (* (+ radius (* thickness (cos b))) (sin a)))))
         (index (i j) (+ (* across (mod i around)) (mod j across))))
    (rl:make-mesh (loop for i below around append (loop for j below across collect (point i j)))
                  (loop for i below around
                        append (loop for j below across
                                     append (list (index i j) (index i (1+ j)) (index (1+ i) (1+ j))
                                                  (index i j) (index (1+ i) (1+ j)) (index (1+ i) j)))))))

(defvar *torus* (torus 1.1 0.4))

(defvar *cubes*
  (loop for x from -3 to 3 by 3
        collect (list (rl:vec3 x 0.75 -2.5) (rl:hsv (* 40 (+ x 4)) 0.6 0.9))))

(defun cube-under-mouse ()
  (multiple-value-bind (origin direction) (rl:screen-ray (rl:mouse-x) (rl:mouse-y) *camera*)
    (let ((hits (loop for cube in *cubes*
                      for distance = (rl:ray-hits-cube origin direction (first cube) 1.5 1.5 1.5)
                      when distance collect (cons distance cube))))
      (rest (first (sort hits #'< :key #'first))))))

(defun frame ()
  (when (rl:mouse-down-p)
    (rl:orbit-camera *camera* :turn (* -0.4 (rl:mouse-dx)) :tilt (* 0.4 (rl:mouse-dy))))
  (rl:orbit-camera *camera* :zoom (expt 0.9 (rl:mouse-wheel)))
  (rl:clear #xE9EDF2FF)
  (let ((pointed (cube-under-mouse)) (time (rl:elapsed-time)))
    (rl:with-camera-3d (*camera* :light (rl:vec3 2 4 3))
      (rl:draw-grid 14 1)
      (dolist (cube *cubes*)
        (destructuring-bind (center color) cube
          (rl:draw-cube center 1.5 1.5 1.5 (if (eq cube pointed) rl:+gold+ color))
          (when (eq cube pointed)
            (rl:draw-cube center 1.52 1.52 1.52 rl:+dark-gray+ :outline t))))
      (rl:draw-sphere (rl:vec3 -3 (+ 1 (* 0.4 (abs (sin (* 3 time))))) 2) 0.9 rl:+red+)
      (rl:draw-cylinder (rl:vec3 3 0 2) 0 1 2.2 rl:+lime+)
      ;; WITH-MATRIX moves everything drawn inside it.
      (rl:with-matrix ((rl:mat4* (rl:mat4-translate 0 1.6 2) (rl:mat4-rotate (* 60 time) (rl:vec3 1 1 0.3))))
        (rl:draw-mesh *torus* rl:+blue+)))
    (when pointed
      (multiple-value-bind (x y) (rl:space-to-screen (first pointed) *camera*)
        (rl:draw-text "a cube" (- x 22) (- y 8) rl:+dark-gray+ :size 16)))
    (rl:draw-text "drag to look around, wheel to go nearer" 14 12 rl:+gray+ :size 16)))

(defun main ()
  (rl:run 'frame :title "Space" :width 900 :height 560))
