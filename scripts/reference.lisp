;;;; Write docs/reference.md: everything raclette exports, with its arguments
;;;; and documentation, in the order and under the headings of src/package.lisp.

(require :asdf)
(asdf:load-system "raclette")

(defpackage #:raclette-reference (:use #:cl))
(in-package #:raclette-reference)

(defun names-in (text package)
  "The symbols of PACKAGE that are written #:so in TEXT."
  (loop with start = 0
        for at = (search "#:" text :start2 start)
        while at
        collect (let ((end (or (position-if (lambda (c) (find c " )")) text :start at) (length text))))
                  (setf start end)
                  (find-symbol (string-upcase (subseq text (+ at 2) end)) package))))

(defun exports ()
  "What src/package.lisp exports: a list of (package (heading symbol...)...). The
comment before an :export is its heading."
  (let ((packages '()) (heading nil) (text nil))
    (flet ((take ()
             (when text (push (cons heading (names-in text (first (first packages)))) (rest (first packages))))
             (setf text nil)))
      (with-open-file (in (asdf:system-relative-pathname "raclette" "src/package.lisp"))
        (loop for line = (read-line in nil) while line
              do (let ((line (string-left-trim " " line)))
                   (flet ((begins (prefix) (eql 0 (search prefix line))))
                     (cond ((begins "(defpackage #:")
                            (take)
                            (setf heading nil)
                            (push (list (string-upcase (subseq line 14))) packages))
                           ((begins ";; ") (take) (setf heading (subseq line 3)))
                           ((begins "(:export") (take) (setf text line))
                           (text (setf text (concatenate 'string text " " line))))))))
      (take))
    (loop for (name . groups) in (reverse packages) collect (cons name (reverse groups)))))

(defun show (argument)
  "ARGUMENT of a lambda list, as one would write it."
  (cond ((null argument) "()")
        ((keywordp argument) (format nil "~(~S~)" argument))
        ((symbolp argument) (string-downcase argument))
        ((and (integerp argument) (> argument 65535)) (format nil "#x~8,'0X" argument)) ; a colour
        ((atom argument) (prin1-to-string argument))
        ((and (eq (first argument) 'quote) (rest argument)) (format nil "'~A" (show (second argument))))
        ((and (eq (first argument) 'function) (rest argument)) (format nil "#'~A" (show (second argument))))
        (t (format nil "(~{~A~^ ~})" (mapcar #'show argument)))))

(defun signature (symbol)
  (format nil "(~(~A~)~{ ~A~})" symbol
          (mapcar #'show (sb-kernel:%fun-lambda-list (or (macro-function symbol) (fdefinition symbol))))))

(defun describe-symbol (symbol)
  "What SYMBOL is, how it is written, and its documentation, as values."
  (flet ((name () (string-downcase symbol)))
    (cond ((and (find-class symbol nil) (subtypep symbol 'condition)) (values "condition" (name) (documentation symbol 'type)))
          ((macro-function symbol) (values "macro" (signature symbol) (documentation symbol 'function)))
          ((fboundp symbol) (values "function" (signature symbol) (documentation symbol 'function)))
          ((constantp symbol) (values "constant" (name) (documentation symbol 'variable)))
          ((boundp symbol) (values "variable" (name) (documentation symbol 'variable)))
          ((find-class symbol nil) (values "type" (name) (documentation symbol 'type)))
          ((string= symbol '#:retry-frame) (values "restart" (name) "Draw the frame again, when its function has been mended."))
          ((string= symbol '#:skip-frame) (values "restart" (name) "Give up this frame and go on with the next.")))))

(defun write-group (heading symbols out)
  (when heading (format out "~%### ~A~%" heading))
  (dolist (symbol (remove-if #'constantp symbols))
    (multiple-value-bind (kind text documentation) (describe-symbol symbol)
      (format out "~%```lisp~%~A ; ~A~%```~%~%```text~%~A~%```~%" text kind documentation)))
  ;; The colours are many and alike.
  (let ((constants (remove-if-not #'constantp symbols)))
    (when constants (format out "~%Constants: ~{`~(~A~)`~^, ~}.~%" constants))))

(with-open-file (out (asdf:system-relative-pathname "raclette" "docs/reference.md")
                     :direction :output :if-exists :supersede :external-format :utf-8)
  (format out "# Reference

Everything raclette exports, with its docstring. `just reference` writes this
file from the source. In Emacs, `C-c C-d d` shows the same text and `M-.` goes to
the definition.
")
  (loop for (package . groups) in (exports)
        do (format out "~%## ~(~A~)~%~%~A~%" package (documentation (find-package package) t))
           (loop for (heading . symbols) in groups do (write-group heading symbols out))))
