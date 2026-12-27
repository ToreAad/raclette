;;;; Shader: a function of your own for every pixel. Change the text of the
;;;; shader while the window is open and evaluate the form again: it is
;;;; compiled when it is next drawn. If it does not compile, the debugger shows
;;;; what the graphics card said, and RETRY-FRAME tries again.

(defpackage #:raclette-examples.shader
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette))
  (:export #:main #:frame))
(in-package #:raclette-examples.shader)

(defvar *ripple* (rl:make-shader ""))

(setf (rl:shader-source *ripple*) "
uniform vec2 center;
uniform float strength;

vec4 effect(vec4 color, sampler2D image, vec2 uv, vec2 position) {
  vec2 away = position - center;
  float distance = length(away);
  float wave = sin(distance * 0.08 - time * 6.0) * exp(-distance * 0.006) * strength;
  vec4 texel = texture(image, uv + normalize(away + 0.001) * wave * 0.03);
  return color * (texel + wave * 0.15);
}")

(defvar *tiles*
  (rl:generate-image 512 320
                     (lambda (x y)
                       (if (evenp (+ (floor x 32) (floor y 32)))
                           (rl:hsv (+ 190 (* 0.1 x)) 0.55 0.85)
                           (rl:hsv (+ 200 (* 0.1 y)) 0.35 0.98)))))

(defun frame ()
  (rl:clear rl:+black+)
  (rl:with-shader (*ripple* :center (list (rl:mouse-x) (rl:mouse-y)) :strength (if (rl:mouse-down-p) 2 1))
    (rl:draw-image *tiles* 0 0 :width (rl:window-width) :height (rl:window-height)))
  (rl:draw-text "move the mouse, and hold a button" 14 12 rl:+white+ :size 16))

(defun main ()
  (rl:run 'frame :title "Shader" :width 800 :height 500))
