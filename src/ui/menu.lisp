(in-package #:raclette.ui)

;;; Menus, and tabs inside a window.

(defun call-with-main-menu-bar (function)
  (let* ((ui *ui*) (height (+ 4 (field-height))) (pane (get-pane (make-id :main-menu-bar +first-id+) :kind :bar)))
    (setf (pane-x pane) 0.0 (pane-y pane) (f32 (ui-work-y ui))
          (pane-width pane) (f32 (rl:window-width)) (pane-height pane) height)
    (use-whole-pane pane)
    (incf (ui-work-y ui) height)
    (decf (ui-work-height ui) height)
    (call-with-root
     (lambda ()
       (let ((*pane* pane))
         (rl:draw-rectangle (pane-x pane) (pane-y pane) (pane-width pane) height (ink :menu-bar))
         (rl:draw-rectangle (pane-x pane) (+ (pane-y pane) height -1) (pane-width pane) 1 (ink :border))
         (fill-pane pane function)))
     pane)))

(defmacro main-menu-bar (() &body body)
  "A bar along the top of the whole window for the MENUs in BODY. Call it before
DOCK-SPACE, which takes what is left."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-main-menu-bar #'body)))

(defun call-with-menu-bar (function)
  (let* ((pane *pane*) (height (+ 2 (field-height))) (padding (style-padding pane))
         (x (- (pane-cursor-x pane) padding)) (y (- (pane-cursor-y pane) padding)))
    (rl:draw-rectangle x y (pane-inner-width pane) height (ink :menu-bar))
    (setf (pane-cursor-x pane) (+ x 4) (pane-cursor-y pane) (+ y 1))
    (let ((*id* (make-id :menu-bar)) (left (pane-left pane)))
      (setf (pane-left pane) (+ x 4))
      (funcall function)
      (setf (pane-left pane) left))
    (setf (pane-cursor-x pane) (pane-left pane) (pane-cursor-y pane) (+ y height (style :gap-y))
          (pane-line-height pane) 0.0)
    nil))

(defmacro menu-bar (() &body body)
  "A bar for the MENUs in BODY, first in a window."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-menu-bar #'body)))

(defconstant +menu-width+ 120.0 "The least width of an item in a menu.")

(defun menu-width ()
  "The width of an item in the present menu, wide enough for the widest."
  (max (available-width) +menu-width+))

(defun pointing-p ()
  "True if the mouse is what is being used, and does not merely lie where a menu opened."
  (or (not (keyboard-used-p)) (/= 0 (rl:mouse-dx)) (/= 0 (rl:mouse-dy))))

(defun menu-asked-for-p (id inside)
  "True if an arrow opens the menu ID, or has gone to it from the menu beside it."
  (cond (*disabled* nil)
        ((eql id (ui-menu-to-open *ui*)) (setf (ui-menu-to-open *ui*) nil) t)
        (t (and (keyboard-on-p id) (rl:key-pressed-p (if inside :right :down))))))

(defun call-with-menu (function label enabled)
  (let* ((*disabled* (or *disabled* (not enabled))) (id (make-id label)) (popup-id (make-id :popup id)) (ui *ui*)
         (inside (eq (pane-kind *pane*) :popup)) (open (find-popup popup-id))
         (width (if inside (menu-width) (+ 16.0 (width-of label)))) (height (if inside (+ 2 (line-height)) (field-height)))
         (max-x (pane-max-x *pane*)))
    (multiple-value-bind (x y) (place-item width height)
      (when inside
        (setf (pane-max-x *pane*) (max max-x (+ x 50.0 (width-of label)))))
      (multiple-value-bind (clicked hovered)
          (interact id x y width height :keys (if inside '(:right) '(:down)) :kind (unless inside :bar))
        ;; Beside an open menu, pointing is enough. The mouse may be over another
        ;; pane than the bar only by way of an open menu, so look at both.
        (let ((asked (menu-asked-for-p id inside))
              (beside (and hovered (not open) (pointing-p)
                           (or inside (and (ui-popups ui) (> (length (ui-popups ui)) (current-depth)))))))
          (cond (*disabled*)
                ((and clicked (not inside)) (toggle-popup popup-id x (+ y height 2) :menu t :owner id))
                ((and (not open) (or clicked asked beside))
                 (if inside
                     (open-popup-id popup-id (+ x width) (- y 4) :menu t :owner id :flip x)
                     (open-popup-id popup-id x (+ y height 2) :menu t :owner id)))))
        (when (or hovered open)
          (rl:draw-rectangle x y width height (ink (if open :selected :hot)) :radius (style :radius)))
        (draw-keyboard-ring id x y width height)
        (put-text label (+ x (if inside 24 8)) (+ y (/ (- height (text-height)) 2)) (ink :text))
        (when inside (draw-arrow (- (+ x width) 18) (+ y (/ (- height 16) 2)) 16 :right (ink :text-dim)))))
    (unless inside (same-line :gap 2))
    (let ((*disabled* nil))
      (call-with-popup (lambda ()
                         ;; Not WITH-STYLE: an item may well be there to set *STYLE*.
                         (setf (pane-gap *pane*) 2)
                         (let ((*id* popup-id)) (funcall function)))
                       popup-id :min-width (+ +menu-width+ (* 2 (style :padding)))))))

(defmacro menu ((label &key (enabled t)) &body body)
  "A menu with the MENU-ITEMs, and further MENUs, in BODY. It goes in a menu bar, in
another menu, or in a popup."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-menu #'body ,label ,enabled)))

(defun menu-item (label &key id shortcut checked (enabled t))
  "A choice in a menu. Returns true when it is chosen. SHORTCUT is only shown: use
SHORTCUT-P, outside the menu, to act on it. CHECKED puts a mark before it."
  (let* ((*disabled* (or *disabled* (not enabled))) (id (make-id (or id label))) (width (menu-width)) (height (+ 2 (line-height)))
         (needed (+ 40.0 (width-of label) (if shortcut (+ 28 (width-of shortcut)) 0))) (pane *pane*) (max-x (pane-max-x pane)))
    (multiple-value-bind (x y) (place-item width height)
      (setf (pane-max-x pane) (max max-x (+ x needed)))
      (multiple-value-bind (clicked hovered) (interact id x y width height)
        (when hovered
          (rl:draw-rectangle x y width height (ink :hot) :radius (style :radius))
          ;; Pointing at an item closes the menu that was open beside it.
          (when (and (pointing-p) (> (length (ui-popups *ui*)) (current-depth)))
            (setf (ui-popups *ui*) (subseq (ui-popups *ui*) 0 (current-depth)))))
        (draw-keyboard-ring id x y width height)
        (when checked
          (let ((middle (+ y (/ height 2))))
            (rl:draw-lines (list (+ x 7) middle (+ x 10) (+ middle 3) (+ x 16) (- middle 4)) (ink :accent) :thickness 2)))
        (put-text label (+ x 24) (+ y (/ (- height (text-height)) 2)) (ink :text))
        (when shortcut (put-text shortcut (- (+ x width) (width-of shortcut) 8) (+ y (/ (- height (text-height)) 2)) (ink :text-dim)))
        (when clicked (close-popup))
        clicked))))

(defmacro menu-toggle (label place &rest options &environment environment)
  "A choice in a menu that turns PLACE from false to true and back. OPTIONS are as
for MENU-ITEM."
  (multiple-value-bind (bindings get set) (place-parts place environment)
    `(let* ,bindings
       (when (menu-item ,label :checked ,get ,@options)
         ,(funcall set `(not ,get))
         t))))

;;; Tabs.

(defstruct (tab-row (:copier nil))
  "The TABS around the present TAB."
  (id 0 :type fixnum)
  (y 0.0)
  (next-x 0.0)                          ; where the next tab goes
  (chosen nil)                          ; the id of the tab that is shown
  (seen nil))                           ; the chosen tab is among them

(defvar *tabs* nil "The row of tabs that the present TAB is in.")

(defun call-with-tabs (function name)
  (let* ((id (make-id name)) (height (+ 2 (field-height))) (width (available-width)))
    (multiple-value-bind (x y) (place-item 0 height)
      (rl:draw-rectangle x (+ y height -1) width 1 (ink :border))
      (let ((*tabs* (make-tab-row :id id :y y :next-x x :chosen (remembered id))) (*id* id))
        (funcall function)
        ;; If the chosen tab was not there, the first one is chosen.
        (unless (tab-row-seen *tabs*) (setf (remembered id) nil))
        nil))))

(defmacro tabs ((name) &body body)
  "A row of tabs, one for each TAB in BODY, of which one is shown at a time."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-tabs #'body ,name)))

(defun call-with-tab (function label id close)
  (let* ((row (or *tabs* (error "TAB works only inside TABS."))) (id (make-id (or id label)))
         (at (tab-row-next-x row)) (width (+ (width-of label) (if close 40 24))))
    (unless (tab-row-chosen row)
      (setf (tab-row-chosen row) id (remembered (tab-row-id row)) id))
    (let ((active (eql id (tab-row-chosen row))))
      (multiple-value-bind (clicked held closed)
          (draw-tab id label at (tab-row-y row) width (+ 1 (field-height)) :active active :close close)
        (declare (ignore held))
        (when clicked (setf (remembered (tab-row-id row)) id) (rl:request-frame 2))
        (when closed (funcall close)))
      (setf (pane-max-x *pane*) (max (pane-max-x *pane*) (+ at width))
            (tab-row-next-x row) (+ at width 2))
      (when active
        (setf (tab-row-seen row) t)
        (let ((*id* id) (*tabs* nil)) (funcall function))))))

(defmacro tab ((label &key id open) &body body &environment environment)
  "One of the TABS. The widgets in BODY are there while it is the chosen one. OPEN
is a place: the tab is there while it is true, and gets a button that makes it
false."
  (flet ((call (close)
           `(flet ((body () ,@body))
              (declare (dynamic-extent #'body))
              (call-with-tab #'body ,label ,id ,close))))
    (if open
        (multiple-value-bind (bindings get set) (place-parts open environment)
          `(let* ,bindings
             (when ,get ,(call `(lambda () ,(funcall set nil))))))
        (call nil))))
