(in-package #:raclette)

;;; How android/raclette.c begins a program, and what becomes of an error in it. Nobody
;;; could answer a debugger on a telephone, so an error ends the program, and is shown.

#+ecl (ffi:clines "#include \"android/raclette.h\"")

(define-foreign (raclette-log "raclette_log" find-sdl-function) :void (text :string))
(define-foreign (raclette-show-error "raclette_show_error" find-sdl-function) :void (text :string))

(defun start-program (name)
  "Call the function NAME, written as in PACKAGE:MAIN, which should call RUN."
  (handler-case
      (let ((colon (position #\: name)))
        (funcall (or (find-symbol (string-upcase (subseq name (1+ (position #\: name :from-end t))))
                                  (string-upcase (subseq name 0 colon)))
                     (error "There is no ~A." name)))
        t)
    (serious-condition (condition) ; to run out of memory or stack is not an ERROR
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
                    (serious-condition (condition) (format nil "error: ~A" condition))))))

;;; What only SBCL needs. It calls PREPARE-SBCL when it has loaded the core, before it looks for the
;;; variable raclette_start, which it finds only once the library of the app is open.

#+sbcl
(defun prepare-sbcl ()
  (open-sdl)
  (uiop:call-image-restore-hook)
  ;; For threads that the program makes: START-PROGRAM sees to its own.
  (setf sb-ext:*invoke-debugger-hook*
        (lambda (condition hook)
          (declare (ignore hook))
          (raclette-log (format nil "error in ~A: ~A" (sb-thread:thread-name sb-thread:*current-thread*) condition))
          (sb-thread:abort-thread))))

#+sbcl
(defun guard-stack ()
  "Make endless recursion an error in this thread too, and not the end of the program. SBCL sees to that only
in threads that it has made itself."
  (macrolet ((protect (name)
               `(sb-alien:alien-funcall
                 (sb-alien:extern-alien ,name (function sb-alien:void sb-alien:int sb-sys:system-area-pointer))
                 1 (sb-sys:int-sap (sb-thread::thread-primitive-thread sb-thread:*current-thread*)))))
    (protect "protect_control_stack_hard_guard_page")
    (protect "protect_control_stack_guard_page")))

#+sbcl
(sb-alien:define-alien-callable raclette-start sb-alien:int ((name sb-alien:c-string))
  "What raclette.c calls then."
  (guard-stack)
  (if (start-program name) 0 1))
