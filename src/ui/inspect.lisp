(in-package #:raclette.ui)

;;; Looking into any Lisp object, as a tree that opens where it is clicked.

(defgeneric object-parts (object)
  (:documentation "The parts of OBJECT that INSPECT-OBJECT shows: a list of (label value), or
(label value setter) for a part that can be changed, where SETTER is a function
of the new value. Define a method to show a class in your own way.")
  (:method (object)
    (let ((class (class-of object)))
      (when (typep object '(or structure-object standard-object condition))
        #+sbcl
        (loop for slot in (sb-mop:class-slots class)
              collect (let ((name (sb-mop:slot-definition-name slot)))
                        (list (string-downcase name)
                              (if (slot-boundp object name) (slot-value object name) '|unbound|)
                              (lambda (new) (setf (slot-value object name) new)))))
        #-sbcl (progn class nil))))
  (:method ((object cons))
    ;; A list as its elements, also if it is dotted or goes in circles.
    (let ((parts '()) (tail object))
      (loop for i from 0 below 1000
            while (consp tail)
            do (let ((cell tail))
                 (push (list (format nil "~D" i) (car cell) (lambda (new) (setf (car cell) new))) parts))
               (setf tail (cdr tail)))
      (when tail (push (list (if (consp tail) "..." ".") tail) parts))
      (nreverse parts)))
  (:method ((object array))
    (unless (stringp object)
      ;; A vector may have room for more than it has.
      (loop for i from 0 below (min 1000 (if (vectorp object) (length object) (array-total-size object)))
            collect (let ((i i))
                      (list (if (vectorp object) (format nil "~D" i) (format nil "row-major ~D" i))
                            (row-major-aref object i) (lambda (new) (setf (row-major-aref object i) new)))))))
  (:method ((object hash-table))
    (loop for key being the hash-keys of object using (hash-value value)
          repeat 1000
          collect (let ((key key))
                    (list (short-text key 40) value (lambda (new) (setf (gethash key object) new))))))
  (:method ((object symbol))
    (unless (or (null object) (keywordp object) (eq object t))
      (append (when (boundp object) (list (list "value" (symbol-value object))))
              (when (fboundp object) (list (list "function" (fdefinition object))))
              (when (symbol-plist object) (list (list "plist" (symbol-plist object))))
              (list (list "package" (symbol-package object))))))
  (:method ((object package))
    (list (list "nicknames" (package-nicknames object)) (list "uses" (package-use-list object))
          (list "used by" (package-used-by-list object))
          (list "exports" (sort (let ((names '())) (do-external-symbols (s object names) (push s names))) #'string<))))
  (:method ((object pathname))
    (list (list "directory" (pathname-directory object))
          (list "name" (pathname-name object))
          (list "type" (pathname-type object)))))

(defun short-text (object &optional (limit 100))
  "OBJECT printed on one line of at most LIMIT characters."
  (let ((text (handler-case
                  (let ((*print-length* 8) (*print-level* 3) (*print-pretty* nil) (*print-circle* t)
                        (*print-readably* nil))
                    ;; No more of a long string is printed than is shown.
                    (prin1-to-string (if (and (stringp object) (> (length object) limit)) (subseq object 0 limit) object)))
                (error () "#<cannot be printed>"))))
    (substitute #\Space #\Newline
                (if (> (length text) limit) (concatenate 'string (subseq text 0 limit) "…") text))))

(defun type-text (object)
  (let ((type (type-of object)))
    (string-downcase (princ-to-string (if (consp type) (first type) type)))))

(defun value-color (value)
  "The colour of the style that a value like VALUE is shown in."
  (typecase value
    (number :accent-hot) (string :good) (keyword :warning) (null :text-dim) (t :text)))

(defun inspect-object (object &key (label "") open setter)
  "Show OBJECT as a line of a tree that opens to its parts. Whole numbers, floats,
strings and booleans among the parts can be changed in place. SETTER, a function
of a new value, lets OBJECT itself be."
  (let* ((parts-p (typecase object
                    ((or number string character null keyword (eql t)) nil)
                    (function nil) (symbol (not (eq object '|unbound|))) (t t))))
    (flet ((value ()
             (same-line :at 170)
             (cond ((and setter (typep object '(or integer single-float double-float)))
                    (let ((new object) (speed (if (integerp object) 0.2 (max 0.001 (* 0.005 (abs object))))))
                      (when (drag '(:value) new :width (min 160 (available-width)) :speed speed)
                        (funcall setter new))))
                   ((and setter (stringp object) (< (length object) 1000)) ; more is not for a field of one line
                    (let ((new object))
                      (when (text-field '(:value) new :width (available-width)) (funcall setter new))))
                   ((and setter (member object '(t nil)))
                    (let ((new object)) (when (checkbox '(:value) new) (funcall setter new)))
                    (same-line) (dim-text "~A" (short-text object)))
                   (t (colored-text (value-color object) "~A" (fit-text (short-text object) (available-width)))))))
      (with-id ((list label :inspect))
        (if parts-p
            (let ((pane *pane*))
              (with-width ((max 40 (min 160 (available-width))))
                ;; The value is drawn on the line of the label before the parts are.
                (let ((opened nil))
                  (tree-node (label :open open) (setf opened t))
                  (value)
                  (when (and opened (eq pane *pane*))
                    (with-id (object)
                      (indent ()
                        (dim-text "~A" (type-text object))
                        (loop for (part value setter) in (object-parts object) for i from 0
                              do (with-id (i) (inspect-object value :label part :setter setter)))))))))
            (progn (tree-node (label :leaf t)) (value)))))
    nil))
