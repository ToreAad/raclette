(in-package #:raclette)

;;; Let SLY in. This is only in a core that nix/android.nix made with debuggable = true and SBCL:
;;; image.lisp loads it when it has loaded Slynk. A program without it cannot be made to listen.

(defun numbered-host (function name)
  "What SB-BSD-SOCKETS:GET-HOST-BY-NAME gives for a NAME that is an address in numbers. The C library of Android
keeps what it finds of a host in another order than that of Linux, which this SBCL was made for; so SBCL reads
the wrong part of it, and fails for every name. FUNCTION is the one that does."
  (let ((address (ignore-errors (sb-bsd-sockets:make-inet-address name))))
    (if address
        (make-instance 'sb-bsd-sockets:host-ent :name name :type sockint::af-inet :aliases '() :addresses (list address))
        (funcall function name))))

(defun debug-or-end-thread (condition hook)
  "What SBCL calls in place of its debugger: that of SLY while SLY is connected, and otherwise what a program
that cannot be debugged calls."
  (if (debugged-p)
      (slynk:slynk-debugger-hook condition hook)
      (end-thread condition hook)))

(defun serve-sly ()
  "Listen for SLY on the port that RacletteActivity named, which it does only when Android says that the program
may be debugged. Only this telephone can reach the port: \"just android-connect\" brings it to the desk."
  (let ((port (uiop:getenv "RACLETTE_SLYNK_PORT")))
    (when port
      (handler-case
          (progn
            ;; Slynk would put its debugger in every thread when SLY first connects, and leave it there when SLY
            ;; has gone again: then nobody answers it, and SBCL ends the program.
            (setf slynk:*global-debugger* nil
                  sb-ext:*invoke-debugger-hook* 'debug-or-end-thread)
            ;; Slynk looks its own address up, though it is in numbers.
            (sb-int:encapsulate 'sb-bsd-sockets:get-host-by-name 'raclette #'numbered-host)
            (unwind-protect (slynk:create-server :port (parse-integer port) :interface "127.0.0.1" :dont-close t)
              (sb-int:unencapsulate 'sb-bsd-sockets:get-host-by-name 'raclette))
            (raclette-log (format nil "SLY may connect to port ~A" port)))
        (serious-condition (condition)
          (raclette-log (format nil "error: nothing listens for SLY: ~A" condition)))))))
