(in-package #:raclette)

;;; How C is called where ECL compiles raclette, in a web page and on Android: the C
;;; is linked in, so a call in Lisp becomes a call in C. This takes the place of
;;; src/foreign.lisp.

#+emscripten (ffi:clines "#include \"web/raclette.h\"")
#+android (ffi:clines "#include \"android/raclette.h\"")

(defmacro define-foreign ((name foreign-name finder) result &rest arguments)
  "Define NAME to call the C function FOREIGN-NAME, which is linked in."
  (declare (ignore finder))
  (labels ((c-type (type)
             (ecase type
               (:pointer cffi::*pointer-type*)
               (:uint32 :uint32-t) (:uint64 :uint64-t) (:int64 :int64-t) (:int32 :int32-t) (:uint8 :uint8-t)
               (:string :cstring)
               ((:int :long :float :void) type)))
           (passed (type digit)
             (format nil "~A#~A" (if (eq type :pointer) "(void*)" "") digit)))
    (let ((call `(ffi:c-inline ,(loop for (name type) in arguments
                                      collect (if (eq type :string) `(cffi::octets-string ,name) name))
                               ,(loop for (nil type) in arguments collect (c-type type))
                               ,(c-type result)
                               ,(format nil "~A~A~A(~{~A~^, ~})"
                                        (if (eq result :pointer) "(uintptr_t)" "")
                                        ;; OpenGL ES has no pixels of 32 bits, so these two turn them.
                                        (if (member foreign-name '("glTexImage2D" "glReadPixels") :test #'string=) "raclette_" "")
                                        foreign-name
                                        (loop for (nil type) in arguments for digit across "0123456789ABCDEF"
                                              collect (passed type digit)))
                               :one-liner t)))
      `(defun ,name ,(mapcar #'first arguments)
         ,(if (eq result :string) `(cffi::lisp-string ,call) call)))))

(defmacro with-foreign-floats (() &body body) `(progn ,@body))
(defun open-sdl () nil)
(defun forget-entries () nil)
