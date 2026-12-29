(in-package #:raclette)

;;; How android/raclette.c begins a program, and what becomes of an error in it. Nobody
;;; could answer a debugger on a telephone, so an error ends the program, and is shown:
;;; unless SLY is connected to it, which only a program made with debuggable = true lets in.

#+ecl (ffi:clines "#include \"android/raclette.h\"")

(define-foreign (raclette-log "raclette_log" find-sdl-function) :void (text :string))
(define-foreign (raclette-show-error "raclette_show_error" find-sdl-function) :void (text :string))

(defun debugged-p ()
  "True while SLY is connected, so that there is somebody to answer a debugger."
  (let ((connections (and (find-package "SLYNK") (find-symbol "*CONNECTIONS*" "SLYNK"))))
    (and connections (symbol-value connections) t)))

(defun start-program (name)
  "Call the function NAME, written as in PACKAGE:MAIN, which should call RUN."
  (let ((failed (block program
                  (handler-bind ((serious-condition ; to run out of memory or stack is not an ERROR
                                   (lambda (condition) (unless (debugged-p) (return-from program condition)))))
                    (let ((colon (position #\: name)))
                      (funcall (or (find-symbol (string-upcase (subseq name (1+ (position #\: name :from-end t))))
                                                (string-upcase (subseq name 0 colon)))
                                   (error "There is no ~A." name)))
                      nil)))))
    (when failed
      (let ((text (or (ignore-errors (princ-to-string failed)) (string (type-of failed)))))
        (raclette-log (format nil "error: ~A" text))
        (raclette-show-error text)))
    (not failed)))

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
(defun end-thread (condition hook)
  "What SBCL calls in place of its debugger, in a thread that the program made: START-PROGRAM sees to its own."
  (declare (ignore hook))
  (raclette-log (format nil "error in ~A: ~A" (sb-thread:thread-name sb-thread:*current-thread*) condition))
  (sb-thread:abort-thread))

#+sbcl
(defun prepare-sbcl ()
  (open-sdl)
  (uiop:call-image-restore-hook)
  (setf sb-ext:*invoke-debugger-hook* 'end-thread))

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
  ;; Only a core that was made to be debugged has it: see serve.lisp.
  (when (fboundp 'serve-sly) (funcall 'serve-sly))
  (if (start-program name) 0 1))
