(in-package #:raclette)

;;; How android/raclette.c begins a program, and what becomes of an error in it. Nobody
;;; could answer a debugger on a telephone, so an error ends the program, and is shown.

(ffi:clines "#include \"android/raclette.h\"")

(define-foreign (raclette-log "raclette_log" nil) :void (text :string))
(define-foreign (raclette-show-error "raclette_show_error" nil) :void (text :string))

(defun start-program (name)
  "Call the function NAME, written as in PACKAGE:MAIN, which should call RUN."
  (handler-case
      (let ((colon (position #\: name)))
        (funcall (or (find-symbol (string-upcase (subseq name (1+ (position #\: name :from-end t))))
                                  (string-upcase (subseq name 0 colon)))
                     (error "There is no ~A." name)))
        t)
    (error (condition)
      (let ((text (or (ignore-errors (princ-to-string condition)) (string (type-of condition)))))
        (raclette-log (format nil "error: ~A" text))
        (raclette-show-error text))
      nil)))

(defun run-text (pointer)
  "Evaluate the Lisp at POINTER, which this frees, and write what came out to Android's log. It comes from
\"just android-evaluate\", and only programs made with debuggable = true listen to that."
  (let ((text (cffi:foreign-string-to-lisp pointer)))
    (cffi:foreign-free pointer)
    (raclette-log (handler-case (let ((*package* (find-package "RACLETTE")))
                                  (format nil "result: ~S" (eval (read-from-string text))))
                    (error (condition) (format nil "error: ~A" condition))))))
