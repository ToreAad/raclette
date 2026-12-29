(in-package #:raclette)

;;; Number types and small arithmetic. Everything that is drawn ends up as
;;; single floats; the public functions take any real number and convert once,
;;; at the door.

(deftype f32 () 'single-float)
(deftype u8 () '(unsigned-byte 8))
(deftype u32 () '(unsigned-byte 32))
(deftype index ()
  "A place in a vector, or a count of vertices: so small that a few sums of them are fixnums on any machine."
  '(unsigned-byte 26))
(deftype f32-vector () '(simple-array single-float (*)))
(deftype u8-vector () '(simple-array (unsigned-byte 8) (*)))
(deftype u32-vector () '(simple-array (unsigned-byte 32) (*)))

(defconstant +pi+ (coerce pi 'single-float))

(declaim (inline f32 radians))
(defun f32 (x)
  "X, any real number, as a single float."
  (if (typep x 'single-float) x (coerce (the real x) 'single-float)))

(defun radians (degrees)
  "DEGREES as radians, a single float."
  (* (f32 degrees) (/ +pi+ 180.0)))

(defmacro with-f32 ((&rest variables) &body body)
  "Run BODY with each of VARIABLES rebound to its value as a single float."
  `(let ,(loop for v in variables collect `(,v (f32 ,v)))
     (declare (type single-float ,@variables) (ignorable ,@variables))
     ,@body))

(declaim (inline clamp lerp))
(defun clamp (x low high)
  "X limited to the range LOW to HIGH."
  (max low (min high x)))

(defun lerp (a b amount)
  "The number AMOUNT (0 to 1) of the way from A to B."
  (let ((a (f32 a)) (b (f32 b)))
    (+ a (* (- b a) (f32 amount)))))

(defun remap (x from-low from-high to-low to-high)
  "X moved from the range FROM-LOW..FROM-HIGH to the range TO-LOW..TO-HIGH."
  (with-f32 (x from-low from-high)
    (lerp to-low to-high (/ (- x from-low) (- from-high from-low)))))

(defmacro document (&rest names-and-strings)
  "Give functions that DEFSTRUCT made their documentation."
  `(progn ,@(loop for (name string) on names-and-strings by #'cddr
                  collect `(setf (documentation ',name 'function) ,string))))

(defun make-f32-vector (n) (make-array n :element-type 'single-float :initial-element 0.0))
(defun make-u8-vector (n) (make-array n :element-type 'u8 :initial-element 0))
(defun make-u32-vector (n) (make-array n :element-type 'u32 :initial-element 0))

(defun small-vector (&rest elements)
  "A vector of the fixnums ELEMENTS."
  (coerce elements '(simple-array fixnum (*))))

(defmacro define-constants (&body names-and-values)
  "Define each name as a constant with the value after it: for the numbers of
foreign libraries, which are many."
  `(progn ,@(loop for (name value) on names-and-values by #'cddr
                  collect `(defconstant ,name ,value))))

(defun grown (vector needed)
  "VECTOR, or a copy of it with room for at least NEEDED elements."
  (if (<= needed (length vector))
      vector
      (replace (make-array (max needed (* 2 (length vector)))
                           :element-type (array-element-type vector))
               vector)))

(defun file-path (path)
  "PATH as the pathname of one file. A name may have [, * or ? in it, as NotoSans[wght].ttf has, and
a string with those would be read as a pattern for many files."
  #+sbcl (let ((read (and (stringp path) (ignore-errors (pathname path)))))
           (cond ((not (stringp path)) path)
                 ((and read (not (wild-pathname-p read))) read)
                 (t (sb-ext:parse-native-namestring path))))
  #-sbcl path)

(defun read-file-bytes (path)
  "The contents of the file PATH as a vector of octets."
  (with-open-file (in (file-path path) :element-type 'u8)
    (let ((bytes (make-u8-vector (file-length in))))
      (read-sequence bytes in)
      bytes)))

(defun asset (name)
  "The path of the file NAME in raclette's assets directory."
  (asdf:system-relative-pathname "raclette" (concatenate 'string "assets/" name)))
