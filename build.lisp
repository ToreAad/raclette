;;;; Save the examples as one executable, raclette-examples. A program of your
;;;; own is saved in the same way: see docs/shipping.md.

(require :asdf)
(asdf:load-system "raclette/examples")

(defpackage #:raclette-build (:use #:cl) (:local-nicknames (#:rl #:raclette)))
(in-package #:raclette-build)

(defvar *names* '("hello" "shapes" "bricks" "paint" "space" "shader" "widgets" "tasks" "page" "sounds" "signals" "workbench"))

(defun close-after (seconds)
  "Close the window when SECONDS have passed: for trying whether it opens."
  (bordeaux-threads:make-thread (lambda () (sleep seconds) (rl:call-in-window #'rl:close-window))))

(defun main ()
  (sb-ext:disable-debugger)
  (destructuring-bind (&optional (name "") seconds) (uiop:command-line-arguments)
    (cond ((member name *names* :test #'string=)
           (when seconds (close-after (parse-integer seconds)))
           (handler-case (uiop:symbol-call (format nil "RACLETTE-EXAMPLES.~:@(~A~)" name) '#:main)
             (rl:no-sdl (condition) (format *error-output* "~A~%" condition) (uiop:quit 1))))
          (t (format t "raclette-examples NAME, where NAME is one of:~{~%  ~A~}~%" *names*)
             (uiop:quit (if (string= name "") 0 1)))))
  (uiop:quit 0))

(sb-ext:save-lisp-and-die #+win32 "raclette-examples.exe" #-win32 "raclette-examples"
                          :toplevel #'main :executable t :save-runtime-options t)
