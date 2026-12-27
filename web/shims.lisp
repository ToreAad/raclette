;;;; What raclette uses of cffi, trivial-garbage, bordeaux-threads, ASDF and UIOP, for
;;;; ECL in a web page, where the libraries themselves have no place: there is
;;;; one thread, nothing to load at run time, and the files are in the page.
;;;;
;;;; A pointer is an address, a whole number.

(defpackage #:cffi
  (:use #:cl)
  (:export #:null-pointer #:null-pointer-p #:make-pointer #:mem-ref #:with-foreign-object #:with-foreign-objects
           #:with-foreign-string #:foreign-string-to-lisp #:with-pointer-to-vector-data))
(in-package #:cffi)

(ffi:clines "#include <stdint.h>" "#include <stdlib.h>")

(defun null-pointer () 0)
(defun null-pointer-p (pointer) (eql pointer 0))
(defun make-pointer (address) address)

(defun allocate (octets) (ffi:c-inline (octets) (:uint32-t) :uint32-t "(uint32_t)malloc(#0)" :one-liner t))
(defun free (pointer) (ffi:c-inline (pointer) (:uint32-t) :void "free((void*)#0)" :one-liner t))

(defun mem-ref (pointer type)
  (ecase type
    ((:uint32 :pointer) (ffi:c-inline (pointer) (:uint32-t) :uint32-t "*(uint32_t*)#0" :one-liner t))
    (:int (ffi:c-inline (pointer) (:uint32-t) :int32-t "*(int32_t*)#0" :one-liner t))
    (:char (ffi:c-inline (pointer) (:uint32-t) :uint8-t "*(uint8_t*)#0" :one-liner t))))

(defun (setf mem-ref) (value pointer type)
  (ecase type
    ((:uint32 :pointer) (ffi:c-inline (pointer value) (:uint32-t :uint32-t) :void "*(uint32_t*)#0 = #1" :one-liner t))
    (:int (ffi:c-inline (pointer value) (:uint32-t :int32-t) :void "*(int32_t*)#0 = #1" :one-liner t))
    (:char (ffi:c-inline (pointer value) (:uint32-t :uint8-t) :void "*(uint8_t*)#0 = #1" :one-liner t)))
  value)

(defmacro with-foreign-object ((name type &optional (count 1)) &body body)
  (declare (ignore type))
  `(let ((,name (allocate (* 4 ,count))))
     (unwind-protect (progn ,@body) (free ,name))))

(defmacro with-foreign-objects (bindings &body body)
  (if bindings
      `(with-foreign-object ,(first bindings) (with-foreign-objects ,(rest bindings) ,@body))
      `(progn ,@body)))

(defun call-with-foreign-string (function string)
  (let ((pointer (allocate (1+ (length string)))))
    (unwind-protect
         (progn
           (loop for char across string for at from pointer
                 do (setf (mem-ref at :char) (if (< (char-code char) 128) (char-code char) 63)))
           (setf (mem-ref (+ pointer (length string)) :char) 0)
           (funcall function pointer))
      (free pointer))))

(defmacro with-foreign-string ((name string) &body body)
  "BODY with NAME the address of STRING as ASCII: only shaders are handed over so."
  `(call-with-foreign-string (lambda (,name) ,@body) ,string))

(defun foreign-string-to-lisp (pointer)
  (coerce (loop for at from pointer
                for code = (mem-ref at :char)
                until (zerop code) collect (code-char code))
          'string))

(defun vector-address (vector)
  ;; The garbage collector moves nothing, so the address holds while the vector does.
  (ffi:c-inline (vector) (:object) :uint32-t "(uint32_t)(#0)->vector.self.b8" :one-liner t))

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

(defun make-lock (name) name)
(defmacro with-lock-held ((lock) &body body) `(progn ,lock ,@body))
(defun make-thread (function &key name)
  (declare (ignore function name))
  (error "There are no threads in a web page."))

(defpackage #:asdf
  (:use #:cl)
  (:export #:system-relative-pathname #:find-system #:defsystem #:test-op))
(in-package #:asdf)

(defun system-relative-pathname (system name)
  "Where the file NAME of SYSTEM is in the page: see nix/web.nix, which packs them in."
  (pathname (if (equal system "raclette") name (format nil "~A/~A" system name))))

(defun find-system (name &optional (error-p t))
  "In a page there are no systems to find, only what was compiled into it."
  (when error-p (error "There is no system ~A in a page." name)))

(defpackage #:uiop
  (:use #:cl)
  (:export #:xdg-data-home
           ;; Only so that ASD files can be read.
           #:symbol-call #:find-symbol*))
(in-package #:uiop)

(defun xdg-data-home ()
  "The one directory that the browser keeps: see raclette.js."
  #p"/data/")
