(in-package #:raclette)

;;; A colour is a 32-bit integer, #xRRGGBBAA. It is written as a literal,
;;; compared with =, kept in specialised arrays, and never allocated. Pixels
;;; in images and vertices in draw lists hold the same integers.

(deftype color ()
  "A colour: a 32-bit integer #xRRGGBBAA."
  'u32)

(declaim (inline rgba red green blue alpha))
(defun rgba (red green blue &optional (alpha 255))
  "The colour with these components, integers from 0 to 255."
  (logior (ash (the u8 red) 24) (ash (the u8 green) 16) (ash (the u8 blue) 8) (the u8 alpha)))

(defun red (color) "The red component of COLOR, 0 to 255." (ldb (byte 8 24) (the color color)))
(defun green (color) "The green component of COLOR, 0 to 255." (ldb (byte 8 16) (the color color)))
(defun blue (color) "The blue component of COLOR, 0 to 255." (ldb (byte 8 8) (the color color)))
(defun alpha (color) "The alpha component of COLOR, 0 (clear) to 255." (ldb (byte 8 0) (the color color)))

(defun fade (color amount)
  "COLOR with its alpha multiplied by AMOUNT, 0 to 1."
  (dpb (round (* (alpha color) (clamp (f32 amount) 0.0 1.0))) (byte 8 0) color))

(defun mix (a b amount)
  "The colour AMOUNT (0 to 1) of the way from A to B."
  (let ((amount (clamp (f32 amount) 0.0 1.0)))
    (flet ((channel (x y) (round (lerp (f32 x) (f32 y) amount))))
      (rgba (channel (red a) (red b)) (channel (green a) (green b))
            (channel (blue a) (blue b)) (channel (alpha a) (alpha b))))))

(defun hsv (hue saturation value &optional (alpha 255))
  "The colour with HUE in degrees and SATURATION and VALUE from 0 to 1."
  (let ((hue (mod (f32 hue) 360.0)) (s (f32 saturation)) (v (f32 value)))
    (flet ((channel (n)
             (let ((k (mod (+ n (/ hue 60.0)) 6.0)))
               (round (* 255 v (- 1.0 (* s (clamp (min k (- 4.0 k)) 0.0 1.0))))))))
      (rgba (channel 5) (channel 3) (channel 1) alpha))))

(defun color-hsv (color)
  "The hue (degrees), saturation and value (0 to 1) of COLOR, as three values."
  (let* ((r (/ (red color) 255.0)) (g (/ (green color) 255.0)) (b (/ (blue color) 255.0))
         (high (max r g b)) (range (- high (min r g b))))
    (values (cond ((zerop range) 0.0)
                  ((= high r) (* 60.0 (mod (/ (- g b) range) 6.0)))
                  ((= high g) (* 60.0 (+ 2.0 (/ (- b r) range))))
                  (t (* 60.0 (+ 4.0 (/ (- r g) range)))))
            (if (zerop high) 0.0 (/ range high))
            high)))

(defmacro define-colors (&body names-and-values)
  `(progn
     ,@(loop for (name value) on names-and-values by #'cddr
             collect `(defconstant ,name ,value
                        ,(format nil "The colour #x~8,'0X." value)))))

;; Raylib's palette.
(define-colors
  +light-gray+ #xC8C8C8FF +gray+ #x828282FF +dark-gray+ #x505050FF
  +yellow+ #xFDF900FF +gold+ #xFFCB00FF +orange+ #xFFA100FF
  +pink+ #xFF6DC2FF +red+ #xE62937FF +maroon+ #xBE2137FF
  +green+ #x00E430FF +lime+ #x009E2FFF +dark-green+ #x00752CFF
  +sky-blue+ #x66BFFFFF +blue+ #x0079F1FF +dark-blue+ #x0052ACFF
  +purple+ #xC87AFFFF +violet+ #x873CBEFF +dark-purple+ #x701F7EFF
  +beige+ #xD3B083FF +brown+ #x7F6A4FFF +dark-brown+ #x4C3F2FFF
  +white+ #xFFFFFFFF +black+ #x000000FF +blank+ #x00000000
  +magenta+ #xFF00FFFF +ray-white+ #xF5F5F5FF)
