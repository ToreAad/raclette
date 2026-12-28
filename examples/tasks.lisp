;;;; Tasks: a small program of the kind one keeps: a list, a filter, a menu with
;;;; shortcuts, and a file that remembers it all.
;;;;
;;;; :IDLE T makes RUN draw only when something happens, so it costs nothing to
;;;; leave open.

(defpackage #:raclette-examples.tasks
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui))
  (:export #:main #:frame))
(in-package #:raclette-examples.tasks)

(defstruct task (title "") (done nil))

(defvar *tasks*
  (list (make-task :title "Read the tutorial" :done t)
        (make-task :title "Make a window")
        (make-task :title "Make something nice")))
(defvar *new* "")
(defvar *shown* :all)

(defun tasks-file ()
  (merge-pathnames "raclette-tasks.sexp" (uiop:xdg-data-home)))

(defun save-tasks ()
  (ensure-directories-exist (tasks-file))
  (with-open-file (out (tasks-file) :direction :output :if-exists :supersede)
    (with-standard-io-syntax
      (print (loop for task in *tasks* collect (list (task-title task) (task-done task))) out))))

(defun load-tasks ()
  (with-open-file (in (tasks-file) :if-does-not-exist nil)
    (when in
      (setf *tasks* (loop for (title done) in (with-standard-io-syntax (let ((*read-eval* nil)) (read in)))
                          collect (make-task :title title :done done))))))

(defun shown-tasks ()
  (ecase *shown*
    (:all *tasks*)
    (:open (remove-if #'task-done *tasks*))
    (:done (remove-if-not #'task-done *tasks*))))

(defun add-task ()
  (let ((title (string-trim " " *new*)))
    (unless (string= title "")
      (setf *tasks* (append *tasks* (list (make-task :title title))) *new* ""))))

(defun remove-done () (setf *tasks* (remove-if #'task-done *tasks*)))

(defun menus ()
  (ui:main-menu-bar ()
    (ui:menu ("File")
      (when (ui:menu-item "Save" :shortcut "Ctrl+S") (save-tasks))
      (when (ui:menu-item "Load") (load-tasks))
      (ui:separator)
      (when (ui:menu-item "Quit" :shortcut "Ctrl+Q") (rl:close-window)))
    (ui:menu ("Tasks")
      (when (ui:menu-item "Remove those done" :enabled (some #'task-done *tasks*)) (remove-done))))
  (when (ui:shortcut-p "Ctrl+S") (save-tasks))
  (when (ui:shortcut-p "Ctrl+Q") (rl:close-window)))

(defun button-room (label)
  "How wide a button with LABEL is, and the gap before it."
  (+ (rl:text-width label :size (ui:style :font-size)) (* 2 (ui:style :field-x)) (ui:style :gap-x) 2))

(defun task-line (task)
  ;; The task itself is the id: it may be anywhere in the list, and two tasks
  ;; may have the same title.
  (ui:with-id (task)
    (ui:checkbox nil (task-done task))
    (ui:same-line)
    (ui:text-field nil (task-title task) :width (- (button-room "×")))
    (ui:same-line)
    (when (ui:button "×") (setf *tasks* (remove task *tasks*)))
    (ui:hint "Remove this task")))

(defun menu-height () (+ 4 (ui:field-height)))

(defun frame ()
  ;; On a telephone there is no saying whether the program ever has the screen again.
  (when (member '(:background) (rl:events) :test #'equal) (save-tasks))
  (rl:clear #x1D2027FF)
  (ui:with-ui ()
    (menus)
    (ui:window ("Tasks" :x 0 :y (menu-height) :width (rl:window-width) :height (- (rl:window-height) (menu-height))
                        :fixed t :title-bar nil)
      (ui:heading "Tasks")
      (ui:dim-text "~D of ~D done" (count-if #'task-done *tasks*) (length *tasks*))
      (ui:progress-bar (/ (count-if #'task-done *tasks*) (max 1 (length *tasks*))))
      (loop for (value name) in '((:all "All") (:open "Open") (:done "Done"))
            do (ui:radio-button name *shown* value)
               (ui:same-line))
      (ui:spacing 0)
      (ui:child ("list" :height (- (+ (ui:field-height) (ui:style :gap-y))))
        (mapc #'task-line (shown-tasks)))
      (ui:text-field nil *new* :hint "What is to be done?" :width (- (button-room "Add")))
      (when (ui:item-entered-p) (add-task))
      (ui:same-line)
      (when (ui:button "Add" :primary t :width :fill) (add-task)))))

(defun main ()
  (ui:reset-ui)
  (load-tasks)
  (rl:run 'frame :title "Tasks" :width 460 :height 560 :idle t))
