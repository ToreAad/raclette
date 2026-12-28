;;;; What raclette uses of cffi, trivial-garbage, bordeaux-threads, ASDF and UIOP, for
;;;; ECL in a web page and on Android, where the libraries themselves have no place:
;;;; there is nothing to load at run time, and the files come with the program.
;;;;
;;;; A pointer is an address, a whole number.

(defpackage #:cffi
  (:use #:cl)
  (:export #:null-pointer #:null-pointer-p #:make-pointer #:mem-ref #:mem-aref #:with-foreign-object #:with-foreign-objects
           #:with-foreign-string #:foreign-string-to-lisp #:with-pointer-to-vector-data #:foreign-alloc #:foreign-free))
(in-package #:cffi)

(ffi:clines "#include <stdint.h>" "#include <stdlib.h>")

;; Macros are expanded by the ECL of this machine, which compile.lisp has given the feature :ANDROID.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *pointer-type* #+android :uint64-t #-android :uint32-t "The whole numbers that addresses are."))

(defmacro in-c (arguments types result code)
  "C-INLINE, with :ADDRESS for the type of an address."
  `(ffi:c-inline ,arguments ,(substitute *pointer-type* :address types) ,(if (eq result :address) *pointer-type* result)
                 ,code :one-liner t))

(defun null-pointer () 0)
(defun null-pointer-p (pointer) (eql pointer 0))
(defun make-pointer (address) address)

(defun allocate (octets) (in-c (octets) (:uint32-t) :address "(uintptr_t)malloc(#0)"))
(defun free (pointer) (in-c (pointer) (:address) :void "free((void*)(uintptr_t)#0)"))
(defun foreign-alloc (type &key (count 1)) (declare (ignore type)) (allocate (* 8 count)))
(defun foreign-free (pointer) (free pointer))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defvar *types*
    '((:uint32 :uint32-t "uint32_t" 4) (:int :int32-t "int32_t" 4) (:char :uint8-t "uint8_t" 1) (:uint8 :uint8-t "uint8_t" 1)
      (:uint16 :uint16-t "uint16_t" 2) (:int16 :int16-t "int16_t" 2) (:float :float "float" 4)
      #+android (:uint64 :uint64-t "uint64_t" 8) (:pointer :address "uintptr_t" #+android 8 #-android 4))
    "The types of what is in memory: their names here, for ECL and in C, and how many octets they take."))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun by-type (type make)
    "The form that the function MAKE gives for TYPE, a form whose value is known only at run time."
    `(ecase ,type ,@(loop for entry in *types* collect (list (first entry) (apply make (rest entry)))))))

(defun mem-ref (pointer type &optional (offset 0))
  (macrolet ((read-it ()
               (by-type 'type (lambda (type c size) (declare (ignore size))
                                `(in-c (pointer offset) (:address :int32-t) ,type
                                       ,(format nil "*(~A*)((char*)(uintptr_t)#0 + #1)" c))))))
    (read-it)))

(defun (setf mem-ref) (value pointer type &optional (offset 0))
  (macrolet ((write-it ()
               (by-type 'type (lambda (type c size) (declare (ignore size))
                                `(in-c (pointer offset value) (:address :int32-t ,type) :void
                                       ,(format nil "*(~A*)((char*)(uintptr_t)#0 + #1) = #2" c))))))
    (write-it))
  value)

(defun size-of (type)
  (macrolet ((size () (by-type 'type (lambda (type c size) (declare (ignore type c)) size)))) (size)))
(defun mem-aref (pointer type &optional (index 0)) (mem-ref pointer type (* index (size-of type))))
(defun (setf mem-aref) (value pointer type &optional (index 0)) (setf (mem-ref pointer type (* index (size-of type))) value))

(defmacro with-foreign-object ((name type &optional (count 1)) &body body)
  (declare (ignore type))
  `(let ((,name (allocate (* 8 ,count))))
     (unwind-protect (progn ,@body) (free ,name))))

(defmacro with-foreign-objects (bindings &body body)
  (if bindings
      `(with-foreign-object ,(first bindings) (with-foreign-objects ,(rest bindings) ,@body))
      `(progn ,@body)))

;;; Text goes to C and comes back as UTF-8.

(defun octets-of (string)
  "The octets of STRING in UTF-8, as a list."
  (loop for char across string
        for code = (char-code char)
        append (flet ((rest-of (&rest shifts) (loop for shift in shifts collect (logior #x80 (ldb (byte 6 shift) code)))))
                 (cond ((< code #x80) (list code))
                       ((< code #x800) (cons (logior #xC0 (ash code -6)) (rest-of 0)))
                       ((< code #x10000) (cons (logior #xE0 (ash code -12)) (rest-of 6 0)))
                       (t (cons (logior #xF0 (ash code -18)) (rest-of 12 6 0)))))))

(defun octets-string (string)
  "STRING with a character for each octet, as ECL hands it to C."
  (map 'base-string #'code-char (octets-of string)))

(defun decode (octets)
  "The string that OCTETS, a list, are in UTF-8."
  (let ((chars '()))
    (loop while octets
          do (let* ((first (pop octets)) (more (cond ((< first #xC0) 0) ((< first #xE0) 1) ((< first #xF0) 2) (t 3)))
                    (code (if (zerop more) first (ldb (byte (- 6 more) 0) first))))
               (loop repeat more while octets do (setf code (logior (ash code 6) (ldb (byte 6 0) (pop octets)))))
               (push (or (code-char code) #\?) chars)))
    (coerce (nreverse chars) 'string)))

(defun lisp-string (string)
  "What came from C as STRING, with a character for each octet."
  (decode (map 'list #'char-code (or string ""))))

(defun call-with-foreign-string (function string)
  (let* ((octets (octets-of string)) (pointer (allocate (1+ (length octets)))))
    (unwind-protect
         (progn
           (loop for octet in octets for at from 0 do (setf (mem-ref pointer :uint8 at) octet))
           (setf (mem-ref pointer :uint8 (length octets)) 0)
           (funcall function pointer))
      (free pointer))))

(defmacro with-foreign-string ((name string) &body body)
  `(call-with-foreign-string (lambda (,name) ,@body) ,string))

(defun foreign-string-to-lisp (pointer &key encoding)
  (declare (ignore encoding))
  (if (null-pointer-p pointer)
      ""
      (decode (loop for at from 0 for octet = (mem-ref pointer :uint8 at) until (zerop octet) collect octet))))

(defun vector-address (vector)
  ;; The garbage collector moves nothing, so the address holds while the vector does.
  (in-c (vector) (:object) :address "(uintptr_t)(#0)->vector.self.b8"))

(defmacro with-pointer-to-vector-data ((name vector) &body body)
  (let ((kept (gensym)))
    `(let* ((,kept ,vector) (,name (vector-address ,kept)))
       (multiple-value-prog1 (progn ,@body) (identity ,kept)))))

(defpackage #:trivial-garbage
  (:use #:cl)
  (:export #:finalize #:make-weak-pointer #:weak-pointer-value #:make-weak-hash-table))
(in-package #:trivial-garbage)

(defun finalize (object function)
  (ext:set-finalizer object (lambda (object) (declare (ignore object)) (funcall function)))
  object)
(defun make-weak-pointer (object) (ext:make-weak-pointer object))
(defun weak-pointer-value (pointer) (ext:weak-pointer-value pointer))
(defun make-weak-hash-table (&rest options) (apply #'make-hash-table options))

(defpackage #:bordeaux-threads
  (:use #:cl)
  (:export #:make-lock #:with-lock-held #:make-thread))
(in-package #:bordeaux-threads)

#-android
(progn
  (defun make-lock (name) name)
  (defmacro with-lock-held ((lock) &body body) `(progn ,lock ,@body))
  (defun make-thread (function &key name)
    (declare (ignore function name))
    (error "There are no threads in a web page.")))
#+android
(progn
  (defun make-lock (name) (mp:make-lock :name name))
  (defmacro with-lock-held ((lock) &body body) `(mp:with-lock (,lock) ,@body))
  (defun make-thread (function &key name) (mp:process-run-function (or name "a thread") function)))

(defpackage #:asdf
  (:use #:cl)
  (:export #:system-relative-pathname #:find-system #:defsystem #:test-op))
(in-package #:asdf)

(defun system-relative-pathname (system name)
  "Where the file NAME of SYSTEM is: see nix/web.nix and nix/android.nix, which pack them in."
  (pathname (if (equal system "raclette") name (format nil "~A/~A" system name))))

(defun find-system (name &optional (error-p t))
  "Here there are no systems to find, only what was compiled into it."
  (when error-p (error "There is no system ~A here." name)))

(defpackage #:uiop
  (:use #:cl)
  (:export #:xdg-data-home
           ;; Only so that ASD files can be read.
           #:symbol-call #:find-symbol*))
(in-package #:uiop)

(defun xdg-data-home ()
  "The one directory that the browser keeps: see raclette.js; on Android, that which belongs to the program."
  #-android #p"/data/"
  #+android (pathname (ext:getenv "RACLETTE_DATA")))
