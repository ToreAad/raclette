;;;; Workbench: a debugger for the Lisp it runs in, made with raclette.ui and
;;;; its dock. This is what the library is for: a dense tool with many windows,
;;;; in one file one can read in an evening.
;;;;
;;;; Forms typed in the Listener are evaluated in a thread of their own. When
;;;; one signals an error or meets a breakpoint, that thread waits, and the
;;;; Debugger window shows its stack, the variables of each frame, and the
;;;; restarts, while the rest of the program goes on. Click beside a function in
;;;; the Source window to break when it is called.
;;;;
;;;; Try (average '(1 2 3)), then (average '()), and choose a restart.
;;;;
;;;; The parts that look into the stack are SBCL's.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (require :sb-introspect))

(defpackage #:raclette-examples.workbench
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui) (#:bt #:bordeaux-threads))
  (:export #:main #:frame))
(in-package #:raclette-examples.workbench)

;;; Something to look at. With DEBUG at 3, SBCL keeps the frames of functions that
;;; end in a call, and all their variables, for the Debugger window.

(declaim (optimize (debug 3)))

(defun fibonacci (n)
  (if (< n 2)
      n
      (+ (fibonacci (- n 1)) (fibonacci (- n 2)))))

(defun sum (numbers)
  (let ((total 0))
    (dolist (number numbers total)
      (incf total number))))

(defun average (numbers)
  "The mean of NUMBERS. It fails for an empty list, which is good for trying the
debugger."
  (let ((count (length numbers))
        (total (sum numbers)))
    (/ total count)))

(declaim (optimize (debug 1)))

;;; What the workbench knows. The thread that evaluates writes some of it, and
;;; the thread of the window reads it; the slots are only ever set whole.

(defstruct place "Some lines of a file." (title "") (lines #()) (line 0) (definitions '()))
(defstruct level "A frame of the stack." name variables)
(defstruct stop "Why evaluation waits." condition restarts levels (choice nil))

(defvar *lock* (bt:make-lock "workbench"))
(defvar *wake* (bt:make-condition-variable :name "workbench"))
(defvar *forms* '() "Strings that wait to be evaluated.")
(defvar *evaluator* nil "The thread that evaluates them.")
(defvar *busy* nil)
(defvar *stop* nil "A STOP while evaluation waits, or nil.")

(defvar *log* (make-array 0 :adjustable t :fill-pointer t) "Lines of the listener: (kind . text).")
(defvar *input* "(average '(1 2 3))")
(defvar *history* '())
(defvar *history-place* -1)
(defvar *result* (list 'nothing 'yet) "The last value.")

(defvar *place* nil "What the Source window shows.")
(defvar *follow* nil "The Source window is to scroll to its line.")
(defvar *function* 'average "The function that Disassembly shows.")
(defvar *level* 0 "The frame chosen in the Debugger window.")
(defvar *breakpoints* '() "Names of functions that stop when they are called.")

(defvar *package-name* "RACLETTE-EXAMPLES.WORKBENCH")
(defvar *filter* "")
(defvar *watches* (list "*result*" "(rl:fps)" "(length *history*)"))
(defvar *new-watch* "")
(defvar *times* (make-array 180 :initial-element 0.0))
(defvar *heap* (make-array 180 :initial-element 0.0))

(defun note (kind control &rest arguments)
  (let ((text (apply #'format nil control arguments)))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil) while line do (vector-push-extend (cons kind line) *log*)))))

;;; Evaluation.

(defun stack-levels ()
  "The frames below the error that is being handled, with their variables."
  (let ((levels '()) (frame (sb-di:top-frame)) (inside t))
    (loop while (and frame (< (length levels) 60))
          do (let ((name (sb-di:debug-fun-name (sb-di:frame-debug-fun frame))))
               ;; Leave out the machinery of the condition system, on top.
               (cond ((and inside (member name '(error break signal sb-kernel:internal-error sb-kernel::integer-/-integer
                                                 sb-kernel:two-arg-/)))
                      (setf levels '()))
                     ((eq name 'evaluate) (return))
                     (t (push (make-level :name name :variables (frame-variables frame)) levels))))
             (setf frame (sb-di:frame-down frame)))
    (nreverse levels)))

(defun frame-variables (frame)
  "The variables of FRAME that have a value now: a list of (name value)."
  (let ((location (sb-di:frame-code-location frame)) (variables '()))
    (ignore-errors
     (sb-di:do-debug-fun-vars (variable (sb-di:frame-debug-fun frame))
       (when (eq (sb-di:debug-var-validity variable location) :valid)
         (push (list (string-downcase (sb-di:debug-var-symbol variable)) (sb-di:debug-var-value variable frame)) variables))))
    (nreverse variables)))

(defun wait-for-restart (condition hook)
  "What the evaluator does instead of entering a debugger: show CONDITION in the
window, and wait until a restart is chosen there."
  (declare (ignore hook))
  (let ((stop (make-stop :condition condition :restarts (compute-restarts condition) :levels (stack-levels))))
    (note :error "~A: ~A" (type-of condition) condition)
    (setf *level* 0 *stop* stop)
    (bt:with-lock-held (*lock*)
      (loop until (stop-choice stop) do (bt:condition-wait *wake* *lock*)))
    (setf *stop* nil)
    (invoke-restart-interactively (stop-choice stop))))

(defun evaluate (text)
  "Evaluate the forms in TEXT, and note what they print and return."
  (note :input "~A" text)
  (with-simple-restart (give-up "Go back to the listener.")
    (let* ((*package* (or (find-package *package-name*) *package*))
           (output (make-string-output-stream))
           (values (let ((*standard-output* output) (*trace-output* output) (*error-output* output)
                         (sb-ext:*invoke-debugger-hook* #'wait-for-restart))
                     (unwind-protect
                          (with-input-from-string (in text)
                            (let ((values '()))
                              (loop for form = (read in nil in)
                                    until (eq form in)
                                    do (setf values (multiple-value-list (eval form))))
                              values))
                       (let ((printed (get-output-stream-string output)))
                         (when (plusp (length printed)) (note :output "~A" printed)))))))
      (setf *result* (first values))
      (dolist (value values) (note :value "~S" value)))))

(defun evaluator ()
  (loop
    (let ((text (bt:with-lock-held (*lock*)
                  (loop until *forms* do (bt:condition-wait *wake* *lock*))
                  (pop *forms*))))
      (setf *busy* t)
      (unwind-protect (evaluate text) (setf *busy* nil)))))

(defun submit (text)
  "Have TEXT evaluated by the evaluator."
  (unless (and *evaluator* (bt:thread-alive-p *evaluator*))
    (setf *evaluator* (bt:make-thread #'evaluator :name "workbench evaluator")))
  (push text *history*)
  (setf *history-place* -1)
  (bt:with-lock-held (*lock*)
    (setf *forms* (append *forms* (list text)))
    (bt:condition-notify *wake*)))

(defun choose-restart (restart)
  (bt:with-lock-held (*lock*)
    (setf (stop-choice *stop*) restart)
    (bt:condition-notify *wake*)))

;;; Breakpoints wrap a function in one that calls BREAK first.

(defun toggle-breakpoint (name)
  (cond ((member name *breakpoints*)
         (sb-int:unencapsulate name 'workbench)
         (setf *breakpoints* (remove name *breakpoints*)))
        ((and (fboundp name) (not (macro-function name)))
         (sb-int:encapsulate name 'workbench
                             (lambda (function &rest arguments)
                               ;; Only forms from the listener stop: the window goes on.
                               (when (eq (bt:current-thread) *evaluator*)
                                 (break "~S is called with ~S" name arguments))
                               (apply function arguments)))
         (push name *breakpoints*))))

;;; Source.

(defvar *marked-words*
  '("let" "let*" "if" "when" "unless" "cond" "loop" "do" "dolist" "dotimes" "lambda" "progn" "flet" "labels"
    "in-package" "declare" "setf")
  "Words that are coloured as those that begin with def are, when they come first in a form.")

(defun tokens (line in-string)
  "LINE in pieces, (text . colour), and whether it ends inside a string."
  (let ((pieces '()) (i 0) (n (length line)))
    (labels ((delimiter-p (char) (find char " ()\"';`,"))
             (piece (end color) (push (cons (subseq line i end) color) pieces) (setf i end))
             (string-end (from)
               (loop for j from from below n
                     do (case (char line j) (#\\ (incf j)) (#\" (setf in-string nil) (return (1+ j))))
                     finally (return n))))
      (when in-string (piece (string-end 0) :good))
      (loop while (< i n)
            do (let ((char (char line i)))
                 (cond ((char= char #\;) (piece n :text-dim))
                       ((char= char #\") (setf in-string t) (piece (string-end (1+ i)) :good))
                       ((delimiter-p char) (piece (1+ i) :text-dim))
                       (t (let* ((end (or (position-if #'delimiter-p line :start i) n)) (word (subseq line i end))
                                 (head (and (plusp i) (char= (char line (1- i)) #\())))
                            (piece end (cond ((and head (or (eql 0 (search "def" word))
                                                            (member word *marked-words* :test #'string=)))
                                              :accent-hot)
                                             ((char= (char word 0) #\:) :warning)
                                             ((digit-char-p (char word 0)) :bad)
                                             (t :text))))))))
      (values (nreverse pieces) in-string))))

(defun file-lines (path)
  (with-open-file (in path :external-format '(:utf-8 :replacement #\?))
    (let ((in-string nil))
      (coerce (loop for line = (read-line in nil)
                    while line
                    collect (multiple-value-bind (pieces open) (tokens line in-string)
                              (setf in-string open)
                              pieces))
              'vector))))

(defun line-at (path offset)
  "The number of the line that the character at OFFSET of the file is on."
  (with-open-file (in path :external-format '(:utf-8 :replacement #\?))
    (loop with line = 0
          repeat offset
          for char = (read-char in nil)
          while char do (when (char= char #\Newline) (incf line))
          ;; SBCL's offset is where the form before ended: go on to the next.
          finally (loop for text = (read-line in nil)
                        while (and text (not (eql 0 (position #\( text)))) do (incf line))
                  (return line))))

(defun definitions-in (lines)
  "Where functions are defined in LINES: a list of (line . name)."
  (loop for pieces across lines for i from 0
        when (and (equal (car (first pieces)) "(") (equal (car (second pieces)) "defun"))
          collect (cons i (car (fourth pieces)))))

(defun show-source (name)
  "Show where the function NAME is defined, if the file can be found."
  (when (and name (symbolp name) (fboundp name))
    (setf *function* name)
    (let* ((kind (cond ((macro-function name) :macro)
                       ((typep (fdefinition name) 'generic-function) :generic-function)
                       (t :function)))
           (source (first (ignore-errors (sb-introspect:find-definition-sources-by-name name kind))))
           (path (and source (sb-introspect:definition-source-pathname source))))
      (when (and path (probe-file path))
        (let ((lines (if (and *place* (equal (place-title *place*) (file-namestring path)))
                         (place-lines *place*)
                         (file-lines path)))
              (offset (sb-introspect:definition-source-character-offset source)))
          (setf *place* (make-place :title (file-namestring path) :lines lines :line (line-at path (or offset 0))
                                    :definitions (definitions-in lines))
                *follow* t))))))

(defun find-name (text)
  "The symbol TEXT names in the package chosen, without making one."
  (let ((package (find-package *package-name*)))
    (and package (find-symbol (string-upcase text) package))))

(defun source-line (index pieces)
  (let ((height (+ 2 (ui:text-height))) (definition (cdr (assoc index (place-definitions *place*)))))
    (when (ui:invisible-button index (ui:available-width) height)
      (let ((name (and definition (find-name definition)))) (when name (toggle-breakpoint name))))
    (multiple-value-bind (x y width) (ui:item-rectangle)
      (when (= index (place-line *place*)) (rl:draw-rectangle x y width height (ui:ink :selected)))
      (when definition
        (let ((set (member (find-name definition) *breakpoints*)))
          (cond (set (rl:draw-circle (+ x 9) (+ y (/ height 2)) 5 (ui:ink :bad)))
                ((ui:item-hovered-p) (rl:draw-circle (+ x 9) (+ y (/ height 2)) 5 (ui:ink :text-dim) :outline 1.5)))
          (ui:hint (if set "Remove the breakpoint" "Break when this function is called"))))
      (let ((number (format nil "~D" (1+ index))) (size (ui:style :font-size)))
        (rl:draw-text number (- (+ x 52) (rl:text-width number :size (- size 2) :font rl:*mono-font*)) (+ y 2) (ui:ink :text-dim)
                      :size (- size 2) :font rl:*mono-font*)
        (let ((at (+ x 66)))
          (loop for (text . color) in pieces
                do (setf at (rl:draw-text text at (+ y 1) (ui:ink color) :size size :font rl:*mono-font*))))))))

;;; The windows.

(defun menus ()
  (ui:main-menu-bar ()
    (ui:menu ("Workbench")
      (when (ui:menu-item "Evaluate (average '())") (submit "(average '())"))
      (when (ui:menu-item "Collect garbage") (submit "(sb-ext:gc :full t)"))
      (ui:separator)
      (when (ui:menu-item "Quit" :shortcut "Ctrl+Q") (rl:close-window)))
    (ui:menu ("Look")
      (when (ui:menu-item "Dark" :checked (eq ui:*style* ui:*dark-style*)) (setf ui:*style* ui:*dark-style*))
      (when (ui:menu-item "Light" :checked (eq ui:*style* ui:*light-style*)) (setf ui:*style* ui:*light-style*))))
  (when (ui:shortcut-p "Ctrl+Q") (rl:close-window)))

(defun symbols-window ()
  (ui:window ("Symbols")
    (ui:combo nil *package-name* (sort (mapcar #'package-name (list-all-packages)) #'string<) :width :fill)
    (ui:text-field nil *filter* :hint "Filter" :width :fill)
    (let* ((package (find-package *package-name*)) (filter (string-upcase *filter*))
           (names (coerce (sort (loop for s being the present-symbols of package
                              when (and (or (fboundp s) (boundp s)) (search filter (symbol-name s))) collect s)
                        #'string< :key #'symbol-name)
                          'vector)))
      (ui:child ("names" :height -1)
        (ui:do-visible (i (length names) :height (+ 4 (ui:text-height)))
          (let ((name (aref names i)))
            (ui:with-id (name)
              (when (ui:selectable (format nil "~A  ~(~A~)" (cond ((macro-function name) "m") ((fboundp name) "f") (t "v")) name)
                                   (eq name *function*))
                (if (fboundp name) (show-source name) (setf *result* (symbol-value name)))))))))))

(defun source-window ()
  (ui:window ("Source" :padding 4)
    (cond ((null *place*) (ui:dim-text "Choose a function under Symbols."))
          (t (ui:dim-text "~A" (place-title *place*))
             (ui:with-style (:gap-y 0)
               (let ((height (+ 2 (ui:text-height))) (lines (place-lines *place*)))
                 (ui:child ("lines" :height -1 :border nil)
                   (when *follow*
                     (setf *follow* nil)
                     (ui:scroll-to (* height (- (place-line *place*) 5))))
                   (ui:do-visible (i (length lines) :height height)
                     (source-line i (aref lines i))))))))))

(defvar *disassembly* (cons nil #()) "The function last disassembled, and its lines.")

(defun disassembly-window ()
  (ui:window ("Disassembly")
    (unless (eq *function* (car *disassembly*))
      (setf *disassembly*
            (cons *function*
                  (with-input-from-string (in (with-output-to-string (out)
                                                (ignore-errors
                                                 (disassemble (or (macro-function *function*) (fdefinition *function*))
                                                              :stream out))))
                    (coerce (loop for line = (read-line in nil) while line collect (string-left-trim "; " line)) 'vector)))))
    (ui:with-style (:font rl:*mono-font* :gap-y 2)
      (ui:child ("code" :height -1)
        (let ((lines (cdr *disassembly*)))
          (ui:do-visible (i (length lines))
            (let ((line (aref lines i)))
              (if (find #\: line :end (min 12 (length line))) (ui:text "~A" line) (ui:dim-text "~A" line)))))))))

(defun recall (step)
  "Put an older or newer form from the history in the input."
  (let ((place (+ *history-place* step)))
    (when (< -1 place (length *history*))
      (setf *history-place* place *input* (nth place *history*)))))

(defun listener-window ()
  (ui:window ("Listener")
    (ui:with-style (:font rl:*mono-font* :gap-y 3)
      (ui:child ("log" :height -34 :stick t)
        (ui:do-visible (i (length *log*))
          (destructuring-bind (kind . text) (aref *log* i)
            (ui:colored-text (ecase kind (:input :accent-hot) (:output :text-dim) (:value :text) (:error :bad))
                             "~A" (if (eq kind :input) (concatenate 'string "› " text) text)))))
      (let ((field-width -90))
        (ui:text-field nil *input* :width field-width :hint "A form to evaluate")
        (when (ui:item-active-p)
          (when (rl:key-pressed-p :up) (recall 1))
          (when (rl:key-pressed-p :down) (recall -1)))
        (let ((entered (ui:item-entered-p)))
          (ui:same-line)
          (ui:with-disabled ((and *busy* t))
            (when (or (ui:button (cond (*stop* "Stopped") (*busy* "Busy") (t "Evaluate"))
                                 :id "evaluate" :width :fill :primary t)
                      (and entered (not *busy*)))
              (unless (string= *input* "") (submit *input*) (setf *input* "")))))))))

(defun debugger-window ()
  (ui:window ("Debugger")
    (let ((stop *stop*))
      (cond
        ((null stop)
         (ui:dim-text (if *busy* "Running." "Nothing has stopped."))
         (dolist (name *breakpoints*)
           (ui:with-id (name)
             (when (ui:small-button "×") (toggle-breakpoint name))
             (ui:same-line) (ui:text "break in ~(~A~)" name))))
        (t
         (ui:colored-text :bad "~A" (type-of (stop-condition stop)))
         (ui:wrapped-text "~A" (substitute #\Space #\Newline (princ-to-string (stop-condition stop))))
         (loop for restart in (stop-restarts stop) for i from 0 below 6
               do (ui:with-id (i)
                    (when (ui:button (string-downcase (or (restart-name restart) "restart")) :width 110 :primary (zerop i))
                      (choose-restart restart))
                    (ui:same-line)
                    (ui:dim-text "~A" (substitute #\Space #\Newline (princ-to-string restart)))))
         (ui:separator "Stack")
         (ui:child ("stack" :height 150)
           (loop for level in (stop-levels stop) for i from 0
                 do (ui:with-id (i)
                      (when (ui:selectable (format nil "~2D  ~(~S~)" i (level-name level)) (= i *level*))
                        (setf *level* i)
                        (show-source (level-name level))))))
         (ui:separator "Variables")
         (let ((level (nth *level* (stop-levels stop))))
           (if (and level (level-variables level))
               (loop for (name value) in (level-variables level) do (ui:inspect-object value :label name))
               (ui:dim-text "None that can be seen."))))))))

(defun watch-value (text)
  "The value of the form in TEXT now, and whether it has one."
  (handler-case (let ((*package* (find-package '#:raclette-examples.workbench))) (values (eval (read-from-string text)) t))
    (error (condition) (values (princ-to-string condition) nil))))

(defun watch-window ()
  (ui:window ("Watch")
    (dolist (text *watches*)
      (ui:with-id (text)
        (when (ui:small-button "×") (setf *watches* (remove text *watches*)))
        (ui:same-line)
        (ui:group ()
          (multiple-value-bind (value good) (watch-value text)
            (if good
                (ui:inspect-object value :label text)
                (ui:colored-text :bad "~A: ~A" text (substitute #\Space #\Newline value)))))))
    (ui:text-field nil *new-watch* :width :fill :hint "A form to watch")
    (when (and (ui:item-entered-p) (string/= *new-watch* ""))
      (setf *watches* (append *watches* (list *new-watch*)) *new-watch* ""))))

(defun performance-window ()
  (ui:window ("Performance")
    (ui:plot-lines nil *times* :width :fill :height 70 :low 0 :overlay (format nil "frame ~,1F ms" (aref *times* 179)))
    (ui:plot-lines nil *heap* :width :fill :height 70 :low 0 :overlay (format nil "heap ~,1F MB" (aref *heap* 179)))
    (ui:table ("threads" '("Thread" ("State" :width 70)))
      (dolist (thread (bt:all-threads))
        (ui:row (:id thread)
          (ui:cell () (ui:text "~A" (bt:thread-name thread)))
          (ui:cell () (ui:dim-text (if (bt:thread-alive-p thread) "alive" "ended"))))))))

(defun measure ()
  (replace *times* *times* :start2 1)
  (replace *heap* *heap* :start2 1)
  (setf (aref *times* 179) (* 1000 (rl:frame-time))
        (aref *heap* 179) (/ (sb-kernel:dynamic-usage) 1048576.0)))

(defun frame ()
  (measure)
  (rl:clear #x16181DFF)
  (ui:with-ui ()
    (menus)
    (ui:dock-space :layout '(:row 0.2 ("Symbols")
                             (:row 0.62
                              (:column 0.64 ("Source" "Disassembly") ("Listener"))
                              (:column 0.6 ("Debugger") ("Watch" "Performance")))))
    (symbols-window)
    (source-window)
    (disassembly-window)
    (listener-window)
    (debugger-window)
    (watch-window)
    (performance-window)))

(defun main ()
  (ui:reset-ui)
  (show-source 'average)
  (rl:run 'frame :title "Workbench" :width 1280 :height 800))
