(in-package #:raclette.ui)

;;; Editing text: a string, a cursor and the other end of the selection, and
;;; what keys do to them. Nothing here draws. The string is never changed, only
;;; replaced, so the undo list is a list of the strings there were.

(defstruct (editor (:copier nil))
  (id nil)
  (text "" :type simple-string)
  (cursor 0 :type fixnum)
  (anchor 0 :type fixnum)               ; the selection is from here to the cursor
  (undo '() :type list) (redo '() :type list) ; of (text cursor)
  (typing nil)                          ; the last change was typing: the next joins it
  (lines nil)                           ; may it have several?
  (goal nil)                            ; the x that up and down aim for
  (secret nil)                          ; a password, which is not to be copied
  (blink 0.0 :type single-float)
  (scroll-x 0.0 :type single-float))

(defun editing-p ()
  "True if what has the keyboard is a field of text."
  (let ((editor (ui-editor *ui*))) (and editor (ui-keyboard *ui*) (eql (editor-id editor) (ui-keyboard *ui*)))))

(defun selection (editor)
  "The start and end of what is selected, as values."
  (values (min (editor-cursor editor) (editor-anchor editor))
          (max (editor-cursor editor) (editor-anchor editor))))

(defun selected-text (editor)
  (multiple-value-bind (start end) (selection editor) (subseq (editor-text editor) start end)))

(defun move-cursor (editor position &optional extend)
  "Put the cursor at POSITION. If EXTEND, what it passes is selected."
  (setf (editor-cursor editor) (rl:clamp position 0 (length (editor-text editor)))
        (editor-typing editor) nil (editor-blink editor) 0.0)
  (unless extend (setf (editor-anchor editor) (editor-cursor editor))))

(defun replace-selection (editor string &key typing)
  "Put STRING where the selection is, and the cursor after it."
  (multiple-value-bind (start end) (selection editor)
    (unless (and (= start end) (zerop (length string)))
      (unless (and typing (editor-typing editor) (= start end))
        (push (list (editor-text editor) (editor-cursor editor)) (editor-undo editor)))
      (setf (editor-text editor) (coerce (concatenate 'string (subseq (editor-text editor) 0 start) string
                                                      (subseq (editor-text editor) end))
                                         'simple-string)
            (editor-redo editor) '())
      (move-cursor editor (+ start (length string)))
      (setf (editor-typing editor) typing (editor-goal editor) nil)
      t)))

(defun undo-edit (editor)
  "Take back the last change; return true if there was one."
  (when (editor-undo editor)
    (push (list (editor-text editor) (editor-cursor editor)) (editor-redo editor))
    (destructuring-bind (text cursor) (pop (editor-undo editor))
      (setf (editor-text editor) text)
      (move-cursor editor cursor))
    t))

(defun redo-edit (editor)
  "Do again the last change taken back; return true if there was one."
  (when (editor-redo editor)
    (push (list (editor-text editor) (editor-cursor editor)) (editor-undo editor))
    (destructuring-bind (text cursor) (pop (editor-redo editor))
      (setf (editor-text editor) text)
      (move-cursor editor cursor))
    t))

(defun word-char-p (char) (or (alphanumericp char) (find char "-_*+%&")))

(defun word-start (text position)
  "Where the word before POSITION begins."
  (let* ((end (position-if #'word-char-p text :end position :from-end t))
         (gap (and end (position-if-not #'word-char-p text :end end :from-end t))))
    (cond ((null end) 0) (gap (1+ gap)) (t 0))))

(defun word-end (text position)
  "Where the word after POSITION ends."
  (let ((start (position-if #'word-char-p text :start position)))
    (or (and start (position-if-not #'word-char-p text :start start)) (length text))))

(defun line-start (text position)
  (let ((newline (position #\Newline text :end position :from-end t))) (if newline (1+ newline) 0)))
(defun line-end (text position)
  (or (position #\Newline text :start position) (length text)))

(defun select-word (editor)
  "Select the word at the cursor."
  (let* ((text (editor-text editor)) (at (editor-cursor editor))
         (before (position-if-not #'word-char-p text :end at :from-end t))
         (after (position-if-not #'word-char-p text :start at)))
    (setf (editor-anchor editor) (if before (1+ before) 0)
          (editor-cursor editor) (or after (length text)))))

(defun delete-to (editor position)
  "Delete the selection, or if there is none, all between the cursor and POSITION."
  (when (= (editor-cursor editor) (editor-anchor editor))
    (setf (editor-anchor editor) (rl:clamp position 0 (length (editor-text editor)))))
  (replace-selection editor ""))

(defun clean-input (string lines)
  "STRING without what a field cannot hold: control characters, and unless
LINES, newlines."
  (remove-if (lambda (char) (and (not (and lines (char= char #\Newline))) (or (< (char-code char) 32) (= (char-code char) 127))))
             (if lines string (substitute #\Space #\Newline string))))

(defun edit-with-keys (editor move-line)
  "Do what the keyboard says to EDITOR. MOVE-LINE is called with a number of
lines to go up or down, and returns a position. Returns true if the text changed."
  (let* ((before (editor-text editor)) (shift (rl:key-down-p :shift)) (command (command-key-p))
         (by-word #+darwin (rl:key-down-p :alt) #-darwin command))
    (flet ((pressed (key) (rl:key-pressed-p key :repeat t))
           (text () (editor-text editor)) (cursor () (editor-cursor editor))
           (go-to (position) (move-cursor editor position shift) (setf (editor-goal editor) nil)))
      (multiple-value-bind (start end) (selection editor)
        (when (pressed :left)
          (go-to (cond (by-word (word-start (text) (cursor))) ((and (< start end) (not shift)) start) (t (1- (cursor))))))
        (when (pressed :right)
          (go-to (cond (by-word (word-end (text) (cursor))) ((and (< start end) (not shift)) end) (t (1+ (cursor)))))))
      (when (pressed :home) (go-to (if command 0 (line-start (text) (cursor)))))
      (when (pressed :end) (go-to (if command (length (text)) (line-end (text) (cursor)))))
      (when (editor-lines editor)
        (loop for (key lines) in '((:up -1) (:down 1) (:page-up -15) (:page-down 15))
              do (when (pressed key)
                   (let ((goal (editor-goal editor)))
                     (move-cursor editor (funcall move-line lines) shift)
                     (setf (editor-goal editor) (or goal (editor-goal editor)))))))
      (when (pressed :backspace)
        (delete-to editor (if by-word (word-start (text) (cursor)) (1- (cursor)))))
      (when (pressed :delete)
        (cond ((and shift (not command)) (cut-text editor))
              (t (delete-to editor (if by-word (word-end (text) (cursor)) (1+ (cursor)))))))
      (when (and (editor-lines editor) (or (pressed :return) (pressed :keypad-enter)) (not command))
        ;; A new line begins under the one before it.
        (let* ((start (line-start (text) (min (cursor) (editor-anchor editor))))
               (indent (or (position #\Space (text) :start start :test-not #'char=) (length (text)))))
          (replace-selection editor (format nil "~%~A" (make-string (min (- indent start) (- (cursor) start))
                                                                    :initial-element #\Space)))))
      (when command
        (when (pressed :a) (setf (editor-anchor editor) 0 (editor-cursor editor) (length (text))))
        (when (or (pressed :c) (pressed :insert)) (copy-text editor))
        (when (pressed :x) (cut-text editor))
        (when (pressed :v)              ; with nothing to paste, what is selected stays
          (let ((pasted (clean-input (remove #\Return (rl:clipboard)) (editor-lines editor))))
            (when (plusp (length pasted)) (replace-selection editor pasted))))
        (when (pressed :z) (if shift (redo-edit editor) (undo-edit editor)))
        (when (pressed :y) (redo-edit editor)))
      ;; With AltGr, which is Ctrl+Alt to some systems, signs are still typed.
      (when (and (plusp (length (rl:typed-text))) (or (not command) (rl:key-down-p :alt)))
        (let ((typed (clean-input (rl:typed-text) nil)))
          (when (plusp (length typed)) (replace-selection editor typed :typing t)))))
    (not (eq before (editor-text editor)))))

(defun copy-text (editor)
  (let ((text (selected-text editor)))
    (when (and (plusp (length text)) (not (editor-secret editor))) (setf (rl:clipboard) text))))
(defun cut-text (editor)
  (unless (editor-secret editor)        ; what cannot be copied is not taken away either
    (copy-text editor)
    (unless (= (editor-cursor editor) (editor-anchor editor)) (replace-selection editor ""))))
