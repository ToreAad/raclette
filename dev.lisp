;;;; A Lisp to develop in: raclette, its examples and a Slynk server for Emacs.
;;;;
;;;;   just dev                 (on Windows: windows dev) then M-x sly-connect in Emacs
;;;;   (raclette-examples.widgets:main)
;;;;
;;;; A form typed here opens its window in this, the first thread, which macOS
;;;; insists on. From Emacs, on Linux and Windows, (rl:start 'my-app::frame) opens one in a
;;;; thread of its own and leaves the REPL free.

(require :asdf)
(asdf:load-system "raclette/examples")
(asdf:load-system "slynk")

(let ((port (parse-integer (or (uiop:getenvp "RACLETTE_SLYNK_PORT") "4005"))))
  (uiop:symbol-call '#:slynk '#:create-server :port port :dont-close t)
  (format t "~&Slynk listens on localhost, port ~D.~%" port))
