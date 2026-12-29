(in-package #:raclette-tests)

;;; The Lisp in the documentation is compiled and run. A block that begins with
;;; ```lisp is checked; one that needs files or a real window is marked
;;; ```common-lisp, and is not.

(in-suite raclette)

(defun code-blocks (path)
  "The text of the blocks marked lisp in the Markdown file PATH."
  (with-open-file (in path :external-format :utf-8)
    (loop with block = nil with blocks = '()
          for line = (read-line in nil)
          while line
          do (cond ((and block (string= line "```"))
                    (push (format nil "~{~A~%~}" (reverse block)) blocks)
                    (setf block nil))
                   (block (push line block))
                   ((string= line "```lisp") (setf block (list ""))))
          finally (return (nreverse blocks)))))

(defun definition-p (form)
  (and (consp form) (symbolp (first form)) (or (eq (first form) 'in-package) (eql 0 (search "DEF" (symbol-name (first form)))))))

(defun compile-strictly (forms)
  "A function that runs FORMS. A warning is an error, and so is a function that is unknown or
called with arguments it does not take, of which SBCL warns only as of style."
  (let ((complaints '()))
    (let ((function (handler-bind ((warning (lambda (warning)
                                              (when (or (not (typep warning 'style-warning))
                                                        (loop for sign in '("undefined" "is called with" "known argument keyword")
                                                              thereis (search sign (princ-to-string warning))))
                                                (push (princ-to-string warning) complaints))
                                              (muffle-warning warning))))
                      (let ((*error-output* (make-broadcast-stream)))
                        (with-compilation-unit (:override t) (compile nil `(lambda () ,@forms)))))))
      (when complaints (error "~{~A~^; ~}" complaints))
      function)))

(defun run-block (text)
  "Evaluate the definitions in TEXT, and draw a few frames of the rest."
  (let ((loose '()) (*standard-output* (make-broadcast-stream)))
    (with-input-from-string (in text)
      (loop for form = (read in nil in)
            until (eq form in)
            do (if (definition-p form) (funcall (compile-strictly (list form))) (push form loose))
               (when (eq (first form) 'in-package) (eval form))))
    (let ((frame (find-symbol "FRAME" *package*)) (window (rl:make-offscreen-window 800 600)))
      (when loose
        (let ((function (compile-strictly (reverse loose))))
          (if (search "make-offscreen-window" text) (funcall function) (dotimes (i 3) (rl:frame window function)))))
      (when (and (search "(defun frame" text) frame) (dotimes (i 3) (rl:frame window frame '(:mouse-move 100 100)))))))

(test the-documentation-works
  (is (< 5 (length (uiop:directory-files (asdf:system-relative-pathname "raclette" "docs/") "*.md"))))
  (dolist (path (cons (asdf:system-relative-pathname "raclette" "README.md")
                      (remove "reference" (uiop:directory-files (asdf:system-relative-pathname "raclette" "docs/") "*.md")
                              :key #'pathname-name :test #'string=)))
    (let ((*package* (make-package (format nil "DOCUMENT-~A" (pathname-name path)) :use '(#:cl))))
      (#+sbcl sb-ext:add-package-local-nickname #+ecl ext:add-package-local-nickname "RL" "RACLETTE")
      (#+sbcl sb-ext:add-package-local-nickname #+ecl ext:add-package-local-nickname "UI" "RACLETTE.UI")
      (#+sbcl sb-ext:add-package-local-nickname #+ecl ext:add-package-local-nickname "LAY" "RACLETTE.LAYOUT")
      (loop for text in (code-blocks path) for i from 1
            do (is (null (nth-value 1 (ignore-errors (run-block text) t)))
                   "Block ~D of ~A: ~A" i (file-namestring path)
                   (nth-value 1 (ignore-errors (run-block text))))))))
