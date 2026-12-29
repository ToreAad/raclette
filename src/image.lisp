(in-package #:raclette)

;;; Images. Raylib has an Image in memory and a Texture2D on the graphics
;;; card, and the program copies the one to the other, keeps track of both,
;;; and unloads them. Here there is only the image: a Lisp array of colours.
;;; The first time an image is drawn in a window, its pixels are copied to
;;; the card; when they change (see TOUCH), they are copied again; when the
;;; image is garbage, or the window closes, the copy goes away. An image can
;;; thus be made at any time, kept in a DEFVAR, and saved in an executable.

(defstruct (image (:constructor %make-image (width height pixels &optional (filter :linear)))
                  (:copier nil))
  "A picture: WIDTH times HEIGHT colours in PIXELS, row by row from the top."
  (width 0 :type (integer 0 32768))
  (height 0 :type (integer 0 32768))
  (pixels (make-u32-vector 0) :type u32-vector)
  (filter :linear :type (member :linear :nearest)) ; how it is sampled when scaled
  (version 0 :type fixnum)              ; counts changes, so copies know their age
  (texture nil))                        ; the copy on the graphics card, see gl.lisp

(document image-width "How many pixels wide the image is."
          image-height "How many pixels high the image is."
          image-pixels "The colours of the image, row by row from the top. Call TOUCH after changing them."
          image-filter "How the image looks when it is scaled: :LINEAR is smooth, :NEAREST keeps the pixels. Setf-able.")

(define-condition bad-image (error)
  ((reason :initarg :reason :reader bad-image-reason))
  (:documentation "The data given to an image reader is damaged or of an unknown kind.")
  (:report (lambda (condition stream)
             (format stream "This is not an image raclette can read: ~A." (bad-image-reason condition)))))

(defun bad-image (control &rest arguments)
  (error 'bad-image :reason (apply #'format nil control arguments)))

(defmethod print-object ((image image) stream)
  (print-unreadable-object (image stream :type t :identity t)
    (format stream "~Dx~D" (image-width image) (image-height image))))

(defun make-image (width height &key (color +blank+) (filter :linear))
  "A new image filled with COLOR. FILTER says how it looks when it is drawn
larger or smaller than it is: :LINEAR blends pixels, :NEAREST keeps their edges."
  (let ((width (max 0 (round width))) (height (max 0 (round height))))
    (%make-image width height
                 (make-array (* width height) :element-type 'u32 :initial-element color)
                 filter)))

(defun touch (image)
  "Tell raclette that the pixels of IMAGE have changed, and return IMAGE.
Needed after writing to IMAGE-PIXELS; (setf pixel) and the functions here do it."
  (incf (image-version image))
  image)

(declaim (inline %pixel))
(defun %pixel (image x y)
  (if (and (< -1 x (image-width image)) (< -1 y (image-height image)))
      (aref (image-pixels image) (+ x (* y (image-width image))))
      +blank+))

(defun pixel (image x y)
  "The colour of IMAGE at column X, row Y; clear outside the image. Setf-able.
X and Y may be any numbers, as the place of the mouse: the pixel is the one they are in."
  (%pixel image (floor x) (floor y)))

(defun (setf pixel) (color image x y)
  (let ((x (floor x)) (y (floor y)))
    (when (and (< -1 x (image-width image)) (< -1 y (image-height image)))
      (setf (aref (image-pixels image) (+ x (* y (image-width image)))) color)
      (touch image)))
  color)

(defun generate-image (width height function &key (filter :linear))
  "An image in which the colour at X, Y is what FUNCTION returns for X and Y."
  (let* ((image (make-image width height :filter filter)) (pixels (image-pixels image)) (i 0))
    (dotimes (y height image)
      (dotimes (x width)
        (setf (aref pixels i) (funcall function x y))
        (incf i)))))

(defun map-image (function image)
  "A new image with FUNCTION applied to every colour of IMAGE."
  (%make-image (image-width image) (image-height image)
               (map 'u32-vector function (image-pixels image)) (image-filter image)))

(defun copy-image (image)
  "A new image with the same pixels as IMAGE."
  (%make-image (image-width image) (image-height image)
               (copy-seq (image-pixels image)) (image-filter image)))

(defun crop-image (image x y width height)
  "A new image: the WIDTH by HEIGHT pixels of IMAGE from X, Y."
  (let ((x (round x)) (y (round y)))
    (generate-image (max 0 (round width)) (max 0 (round height)) (lambda (column row) (%pixel image (+ x column) (+ y row)))
                    :filter (image-filter image))))

(defun flip-image (image &key horizontal vertical)
  "A new image: IMAGE mirrored left to right, top to bottom, or both."
  (let ((width (image-width image)) (height (image-height image)))
    (generate-image width height
                    (lambda (x y)
                      (%pixel image (if horizontal (- width x 1) x) (if vertical (- height y 1) y)))
                    :filter (image-filter image))))

(declaim (inline blend))
(defun blend (source target)
  "The colour of SOURCE drawn over TARGET."
  (declare (type color source target))
  (let ((sa (alpha source)))
    (case sa
      (255 source)
      (0 target)
      (t (let* ((ta (alpha target)) (rest (- 255 sa)))
           (if (= ta 255)
               (flet ((channel (s d) (floor (+ (* s sa) (* d rest) 127) 255)))
                 (declare (inline channel))
                 (rgba (channel (red source) (red target)) (channel (green source) (green target))
                       (channel (blue source) (blue target)) 255))
               ;; OUT is the resulting alpha times 255.
               (let* ((out (+ (* 255 sa) (* ta rest))))
                 (flet ((channel (s d)
                          (min 255 (floor (+ (* 255 s sa) (* d ta rest) (ash out -1)) out))))
                   (declare (inline channel))
                   (rgba (channel (red source) (red target)) (channel (green source) (green target))
                         (channel (blue source) (blue target)) (min 255 (floor (+ out 127) 255)))))))))))

(defun blit (source target x y)
  "Draw the image SOURCE into the image TARGET with its corner at X, Y."
  (let ((x (round x)) (y (round y)))
    (dotimes (row (image-height source) (touch target))
      (dotimes (column (image-width source))
        (let ((tx (+ x column)) (ty (+ y row)))
          (when (and (< -1 tx (image-width target)) (< -1 ty (image-height target)))
            (let ((i (+ tx (* ty (image-width target)))))
              (setf (aref (image-pixels target) i)
                    (blend (%pixel source column row) (aref (image-pixels target) i))))))))))

(defun resize-image (image width height)
  "A new image: IMAGE scaled to WIDTH by HEIGHT. Each new pixel is the mean of
the ones it covers, or with the filter :NEAREST, the one in their middle."
  (let* ((width (max 0 (round width))) (height (max 0 (round height)))
         ;; An image of no pixels is made of none.
         (sx (/ (image-width image) (max 1 width))) (sy (/ (image-height image) (max 1 height))))
    (generate-image
     width height
     (if (eq (image-filter image) :nearest)
         (lambda (x y) (%pixel image (floor (* (+ x 1/2) sx)) (floor (* (+ y 1/2) sy))))
         (lambda (x y)
           (let ((x0 (floor (* x sx))) (x1 (max (1+ (floor (* x sx))) (ceiling (* (1+ x) sx))))
                 (y0 (floor (* y sy))) (y1 (max (1+ (floor (* y sy))) (ceiling (* (1+ y) sy))))
                 (r 0) (g 0) (b 0) (a 0) (n 0))
             (loop for j from y0 below y1
                   do (loop for i from x0 below x1
                            do (let* ((c (%pixel image i j)) (alpha (alpha c)))
                                 (incf r (* alpha (red c))) (incf g (* alpha (green c)))
                                 (incf b (* alpha (blue c))) (incf a alpha) (incf n))))
             (if (zerop a)
                 +blank+
                 (rgba (round r a) (round g a) (round b a) (round a n))))))
     :filter (image-filter image))))
