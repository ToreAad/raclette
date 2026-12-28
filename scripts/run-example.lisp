;;;; Open the example that the last argument names: .\windows run workbench

(require :asdf)
(asdf:load-system "raclette/examples")

(let* ((name (first (last sb-ext:*posix-argv*)))
       (package (find-package (format nil "RACLETTE-EXAMPLES.~:@(~A~)" name))))
  (unless package
    (format *error-output* "There is no example ~A.~%" name)
    (uiop:quit 1))
  (uiop:symbol-call package '#:main))
