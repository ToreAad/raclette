(in-package #:raclette)

;;; The atlas: one image that holds every glyph drawn so far, at the sizes
;;; it was drawn at, and a white spot that shapes take their colour from.
;;; Since text and shapes use the same image, a whole user interface is one
;;; command to the graphics card. Glyphs are added when first needed, so there
;;; is no list of characters or sizes to declare when a font is loaded. Each
;;; window has an atlas of its own, so that windows fill and empty theirs
;;; without a thought for the others, in whatever threads they are drawn.

(defconstant +white-spot+ 1.5
  "The place in the atlas, both across and down, that is always white.")
(defconstant +atlas-width+ 1024)
(defconstant +atlas-limit+ 4096)

(defstruct (atlas (:constructor %make-atlas))
  (image (make-image +atlas-width+ 256) :type image)
  (shelves '() :type list)              ; (top height x), rows being filled
  (bottom 0 :type fixnum)               ; where the next shelf goes
  (sprites (make-hash-table :test #'eq) :type hash-table) ; for each font, where its glyphs are: see font.lisp
  (full nil :type boolean))

(defun empty-atlas (atlas)
  "Forget everything in ATLAS but the white spot."
  (let ((image (atlas-image atlas)))
    (fill (image-pixels image) #xFFFFFF00) ; clear, but white, so edges blend well
    (dotimes (y 3)
      (dotimes (x 3)
        (setf (pixel image x y) +white+))))
  (clrhash (atlas-sprites atlas))
  (setf (atlas-shelves atlas) '()
        (atlas-bottom atlas) 4
        (atlas-full atlas) nil)
  atlas)

(defun make-atlas () (empty-atlas (%make-atlas)))

(defvar *atlas* (make-atlas) "The atlas of the window that is being drawn.")
(declaim (type atlas *atlas*))

(defun grow-atlas (atlas)
  "Make ATLAS twice as high. What is in it stays where it is."
  (let ((image (atlas-image atlas)))
    (setf (image-pixels image)
          (replace (make-array (* 2 (length (image-pixels image)))
                               :element-type 'u32 :initial-element #xFFFFFF00)
                   (image-pixels image))
          (image-height image) (* 2 (image-height image)))
    (touch image)))

(defun atlas-place (atlas width height)
  "Room for WIDTH by HEIGHT pixels in ATLAS: x and y as values, or nil if it
is full. It is then emptied before the next frame."
  (let* ((width (1+ width)) (height (1+ height)) ; a clear pixel between glyphs
         (shelf (find-if (lambda (shelf)
                           (destructuring-bind (top shelf-height x) shelf
                             (declare (ignore top))
                             (and (<= height shelf-height (+ 4 (floor (* height 5) 4)))
                                  (<= (+ x width) +atlas-width+))))
                         (atlas-shelves atlas))))
    ;; What can never be there is no reason to empty the atlas.
    (when (or (> width +atlas-width+) (> height +atlas-limit+)) (return-from atlas-place nil))
    (unless shelf
      (loop while (and (> (+ (atlas-bottom atlas) height) (image-height (atlas-image atlas)))
                       (< (image-height (atlas-image atlas)) +atlas-limit+))
            do (grow-atlas atlas))
      (cond ((> (+ (atlas-bottom atlas) height) (image-height (atlas-image atlas)))
             (setf (atlas-full atlas) t)
             (return-from atlas-place nil))
            (t
             (setf shelf (list (atlas-bottom atlas) height 0))
             (incf (atlas-bottom atlas) height)
             (push shelf (atlas-shelves atlas)))))
    (multiple-value-prog1 (values (third shelf) (first shelf))
      (incf (third shelf) width))))

(defun use-atlas ()
  "Let what is drawn next take its colours from the atlas."
  (use-image *draw-list* (atlas-image *atlas*)))
