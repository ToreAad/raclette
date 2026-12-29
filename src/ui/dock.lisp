(in-package #:raclette.ui)

;;; The dock: windows side by side, with tabs, that the user rearranges by
;;; dragging. It is a tree. A split has two parts, beside or above each other;
;;; a leaf has the names of the windows that are its tabs. Written down, a dock
;;; is a list, and that is also how a program says what it wants at first:
;;;
;;;   (:row 0.25 ("Files" "Outline") (:column 0.7 ("Source") ("Console")))
;;;
;;; is Files and Outline as tabs in the left quarter, and right of them Source
;;; above Console, which has three tenths of the height.

(defstruct (node (:copier nil))
  (parent nil)
  (x 0.0) (y 0.0) (width 0.0) (height 0.0)
  (visible t))

(defstruct (split (:include node) (:copier nil))
  (axis :row :type (member :row :column))
  (ratio 0.5 :type real)                ; the first part's share
  (first nil) (second nil))

(defstruct (leaf (:include node) (:copier nil))
  (tabs '() :type list)                 ; names of windows
  (active nil)
  (seen '() :type list))                ; tabs whose windows were there in the last frame

(defun parse-dock (form &optional parent)
  "The tree that the list FORM describes."
  (cond ((null form) nil)
        ((member (first form) '(:row :column))
         (destructuring-bind (axis ratio first second) form
           (let ((split (make-split :parent parent :axis axis :ratio ratio)))
             (setf (split-first split) (parse-dock first split)
                   (split-second split) (parse-dock second split))
             split)))
        (t (make-leaf :parent parent :tabs (copy-list form) :active (first form)))))

(defun dock-form (node)
  "The list that describes the tree NODE."
  (etypecase node
    (null nil)
    (split (list (split-axis node) (/ (round (split-ratio node) 0.001) 1000.0)
                 (dock-form (split-first node)) (dock-form (split-second node))))
    (leaf (copy-list (leaf-tabs node)))))

(defun map-leaves (function node)
  (etypecase node
    (null nil)
    (split (map-leaves function (split-first node)) (map-leaves function (split-second node)))
    (leaf (funcall function node))))

(defun first-leaf (node)
  (loop while (split-p node) do (setf node (split-first node)))
  node)

(defun find-leaf (name)
  "The leaf that has the window NAME as a tab, or nil."
  (map-leaves (lambda (leaf) (when (member name (leaf-tabs leaf) :test #'equal) (return-from find-leaf leaf)))
              (ui-dock *ui*))
  nil)

(defun show-tab (pane)
  (let ((leaf (find-leaf (pane-name pane))))
    (when leaf (setf (leaf-active leaf) (pane-name pane)))))

(defun dock-layout ()
  "How windows are docked, as a list that DOCK-SPACE takes. Setf-able."
  (dock-form (ui-dock *ui*)))

(defun (setf dock-layout) (form)
  ;; DOCK-SPACE then keeps its own layout to itself, also if this one is of nothing docked.
  (setf (ui-dock *ui*) (parse-dock form) (ui-dock-given *ui*) t)
  form)

;;; Changing the tree.

(defun replace-node (old new)
  "Put NEW, a node or nil, where OLD is in the tree."
  (let ((parent (node-parent old)))
    (when new (setf (node-parent new) parent))
    (cond ((null parent) (setf (ui-dock *ui*) new))
          ((eq old (split-first parent)) (setf (split-first parent) new))
          (t (setf (split-second parent) new)))))

(defun undock (name)
  "Take the window NAME out of the dock. A split with one part left becomes it."
  (let ((leaf (find-leaf name)))
    (when leaf
      (setf (leaf-tabs leaf) (remove name (leaf-tabs leaf) :test #'equal)
            (leaf-seen leaf) (remove name (leaf-seen leaf) :test #'equal))
      (when (equal name (leaf-active leaf))
        (setf (leaf-active leaf) (or (first (leaf-seen leaf)) (first (leaf-tabs leaf)))))
      (unless (leaf-tabs leaf)
        (let ((parent (node-parent leaf)))
          (if parent
              (replace-node parent (if (eq leaf (split-first parent)) (split-second parent) (split-first parent)))
              (setf (ui-dock *ui*) nil)))))))

(defun dock (name target side)
  "Put the window NAME in the dock: as a tab of the leaf TARGET if SIDE is
:CENTER, or on a SIDE of the node TARGET, :LEFT, :RIGHT, :TOP or :BOTTOM."
  (cond ((null (ui-dock *ui*)) (setf (ui-dock *ui*) (make-leaf :tabs (list name) :active name)))
        ((eq side :center)
         ;; With no window of the dock open there is no leaf to drop it on, so it goes to the first there is.
         (let ((leaf (or target (first-leaf (ui-dock *ui*)))))
           (setf (leaf-tabs leaf) (append (leaf-tabs leaf) (list name))
                 (leaf-active leaf) name)))
        (t (let* ((leaf (make-leaf :tabs (list name) :active name)) (before (member side '(:left :top)))
                  (split (make-split :axis (if (member side '(:left :right)) :row :column)
                                     ;; Beside a part it takes half; beside everything, a quarter.
                                     :ratio (cond ((node-parent target) 0.5) (before 0.25) (t 0.75)))))
             (replace-node target split)
             (setf (split-first split) (if before leaf target) (split-second split) (if before target leaf)
                   (node-parent leaf) split (node-parent target) split))))
  (rl:request-frame 3))

;;; Drawing it.

(defun measure-node (node x y width height)
  "Give NODE and its parts their places. Parts whose windows are closed take no room."
  (setf (node-x node) (f32 x) (node-y node) (f32 y) (node-width node) (f32 width) (node-height node) (f32 height))
  (when (split-p node)
    (let ((a (split-first node)) (b (split-second node)))
      (cond ((not (node-visible b)) (measure-node a x y width height))
            ((not (node-visible a)) (measure-node b x y width height))
            (t (let ((gap 4.0))
                 (if (eq (split-axis node) :row)
                     (let ((first (fround (* (split-ratio node) (- width gap)))))
                       (measure-node a x y first height)
                       (measure-node b (+ x first gap) y (- width first gap) height))
                     (let ((first (fround (* (split-ratio node) (- height gap)))))
                       (measure-node a x y width first)
                       (measure-node b x (+ y first gap) width (- height first gap))))))))))

(defun note-visible (node)
  "Find which windows of NODE are there; return true if any is."
  (setf (node-visible node)
        (etypecase node
          (split (let ((a (note-visible (split-first node))) (b (note-visible (split-second node)))) (or a b)))
          (leaf
           (let ((frame (ui-frame *ui*)))
             (setf (leaf-seen node)
                   (remove-if-not (lambda (name)
                                    (let ((pane (find-window-pane name)))
                                      (and pane (>= (pane-frame pane) (1- frame)))))
                                  (leaf-tabs node)))
             (unless (or (null (leaf-seen node)) (member (leaf-active node) (leaf-seen node) :test #'equal))
               (setf (leaf-active node) (first (leaf-seen node))))
             (and (leaf-seen node) t))))))

(defun draw-splitters (node)
  "The gaps between the parts of NODE, which can be dragged."
  (when (split-p node)
    (let ((a (split-first node)) (b (split-second node)))
      (when (and (node-visible a) (node-visible b))
        (let* ((row (eq (split-axis node) :row)) (id (make-id node (make-id :splitter)))
               (x (if row (- (node-x b) 6) (node-x node))) (y (if row (node-y node) (- (node-y b) 6)))
               (width (if row 8 (node-width node))) (height (if row (node-height node) 8)))
          (multiple-value-bind (clicked hovered held) (interact id x y width height :tab nil :pull t)
            (declare (ignore clicked))
            (when (or hovered held)
              (rl:set-cursor (if row :resize-x :resize-y))
              (if row
                  (rl:draw-rectangle (- (node-x b) 4) y 4 height (ink :accent))
                  (rl:draw-rectangle x (- (node-y b) 4) width 4 (ink :accent))))
            (when held
              (setf (split-ratio node)
                    (rl:clamp (if row
                                  (/ (- (rl:mouse-x) (node-x node)) (max 1.0 (node-width node)))
                                  (/ (- (rl:mouse-y) (node-y node)) (max 1.0 (node-height node))))
                              0.05 0.95))))))
      (draw-splitters a)
      (draw-splitters b))))

(defun draw-tab (id title x y width height &key active close pull)
  "One tab. Returns true, as values, if it was clicked, is held, and was closed."
  (let ((closed (and close
                     (or active (mouse-over-p x y width height))
                     (draw-close-button (make-id :close id) (- (+ x width) 20) (+ y (/ (- height 16) 2)) 16))))
    (multiple-value-bind (clicked hovered held) (interact id x y width height :pull pull)
      (rl:draw-rectangle x y width height
                         (cond (active (ink :window)) ((or hovered held) (ink :field-hot)) (t rl:+blank+))
                         :radius (list (style :radius) (style :radius) 0 0))
      (when active (rl:draw-rectangle (+ x 1) y (- width 2) 2 (ink :accent) :radius 1))
      (draw-keyboard-ring id x y width height)
      (put-text (fit-text title (- width (if close 32 20))) (+ x 10) (+ y (/ (- height (text-height)) 2))
                (ink (if (or active hovered) :text :text-dim)))
      ;; The cross is under the ground of the tab: draw it again.
      (when (and close (or active hovered))
        (let ((cx (- (+ x width) 12)) (cy (+ y (/ height 2))))
          (rl:draw-line (- cx 3) (- cy 3) (+ cx 3) (+ cy 3) (ink :text-dim) :thickness 1.3)
          (rl:draw-line (+ cx 3) (- cy 3) (- cx 3) (+ cy 3) (ink :text-dim) :thickness 1.3)))
      (when (or (and hovered (rl:mouse-pressed-p :middle)) (and (keyboard-on-p id) (rl:key-pressed-p :delete)))
        (setf closed close))
      (values clicked held closed))))

(defun tab-width (pane room)
  "How wide the tab of the window PANE is, where there is ROOM for each tab."
  (min room (+ (width-of (pane-title pane)) (if (pane-close pane) 40 24))))

(defun draw-leaf-tabs (leaf)
  "The row of tabs over the windows of LEAF. A tab that is dragged away takes its
window out of the dock; one dragged along the row changes places."
  (let* ((x (node-x leaf)) (y (node-y leaf)) (height (title-height)) (tabs (leaf-seen leaf)))
    (rl:draw-rectangle x y (node-width leaf) height (ink :title))
    (rl:with-clip (x y (node-width leaf) height)
      (let ((room (/ (- (node-width leaf) 4) (max 1 (length tabs)))) (at (+ x 2)) (before 0.0))
        (loop for (name next) on tabs
              do
          (let* ((pane (find-window-pane name)) (title (pane-title pane))
                 (width (tab-width pane room))
                 (id (make-id name (make-id :tab))))
            (multiple-value-bind (clicked held closed)
                (draw-tab id title at (+ y 3) width (- height 3) :pull t
                          :active (equal name (leaf-active leaf)) :close (pane-close pane))
              (declare (ignore clicked))
              (when closed (funcall (pane-close pane)))
              (when held
                (unless (equal name (leaf-active leaf)) (setf (leaf-active leaf) name))
                (setf (ui-focused *ui*) pane)
                ;; It changes places with the tab beside it when the mouse is past the middle of that one.
                ;; Past its edge is too early: beside a wider tab, the mouse would then be on the other
                ;; side of this one, and they would change back.
                (cond ((> (abs (- (rl:mouse-y) (ui-grab-y *ui*))) 14) (tear-off pane leaf))
                      ((and (< (rl:mouse-x) (- at (/ before 2))) (not (equal name (first tabs)))) (move-tab leaf name -1))
                      ((and next (> (rl:mouse-x) (+ at width (/ (tab-width (find-window-pane next) room) 2))))
                       (move-tab leaf name 1)))))
            (incf at width)
            (setf before width)))))))

(defun move-tab (leaf name step)
  (let* ((tabs (copy-list (leaf-tabs leaf))) (i (position name tabs :test #'equal)) (j (+ i step)))
    (when (< -1 j (length tabs))
      (rotatef (nth i tabs) (nth j tabs))
      (setf (leaf-tabs leaf) tabs))))

(defun tear-off (pane leaf)
  "Take PANE out of LEAF and let the mouse carry it."
  (let ((width (min 480.0 (max 240.0 (node-width leaf)))) (height (min 360.0 (max 160.0 (node-height leaf)))))
    (undock (pane-name pane))
    (setf (pane-dock pane) nil (pane-width pane) width (pane-height pane) height (pane-fits pane) nil)
    (start-moving pane (min 60.0 (/ width 2)) (/ (title-height) 2))
    (raise pane)
    (move-with-mouse pane)))

(defun dock-space (&key layout)
  "Let windows be docked in all of the window under the main menu bar. LAYOUT is
how they are docked at first: (:row share first second) for two parts beside
each other, (:column share first second) for one above the other, and a list of
titles for windows that share a place as tabs. Call it before the windows are
made. DOCK-LAYOUT returns how they are docked now."
  (let* ((ui *ui*) (pane (get-pane (make-id :dock-space +first-id+) :kind :dock)))
    (when (and layout (< (pane-frame pane) 0) (not (ui-dock-given ui)))
      (setf (dock-layout) layout))
    (setf (pane-x pane) (f32 (ui-work-x ui)) (pane-y pane) (f32 (ui-work-y ui))
          (pane-width pane) (f32 (ui-work-width ui)) (pane-height pane) (f32 (ui-work-height ui))
          (pane-frame pane) (ui-frame ui)
          (ui-dock-pane ui) pane)
    (use-whole-pane pane)
    (call-with-root
     (lambda ()
       (let ((*pane* pane) (*id* (pane-id pane)) (root (ui-dock ui)))
         (when (and root (note-visible root))
           (measure-node root (pane-x pane) (pane-y pane) (pane-width pane) (pane-height pane))
           (rl:draw-rectangle (pane-x pane) (pane-y pane) (pane-width pane) (pane-height pane) (ink :menu-bar))
           (draw-splitters root)
           (map-leaves (lambda (leaf) (when (node-visible leaf) (draw-leaf-tabs leaf))) root))))
     pane)
    nil))

(defun over-dock-p ()
  "True if something is docked. An empty dock lets the mouse through to what is
drawn behind the user interface."
  (let ((root (ui-dock *ui*))) (and root (node-visible root))))

(defun call-with-docked-window (function pane leaf was-there background)
  (let ((name (pane-name pane)) (bar (title-height)))
    ;; A window that comes back shows itself.
    (when (and (not was-there) (plusp (pane-frame pane))) (setf (leaf-active leaf) name))
    (setf (pane-frame pane) (ui-frame *ui*) (pane-hidden pane) t (pane-collapsed pane) nil)
    (cond ((and (equal name (leaf-active leaf)) (ui-dock-pane *ui*) (plusp (node-width leaf)))
           (setf (pane-hidden pane) nil
                 (pane-x pane) (node-x leaf) (pane-y pane) (+ (node-y leaf) bar)
                 (pane-width pane) (node-width leaf) (pane-height pane) (max 0.0 (- (node-height leaf) bar)))
           (use-whole-pane pane)
           (call-with-root
            (lambda ()
              (let ((*pane* pane))
                (rl:draw-rectangle (pane-x pane) (pane-y pane) (pane-width pane) (pane-height pane) (ink (or background :window)))
                (fill-pane pane function)))
            pane))
          (t (rl:request-frame 2) nil))))

;;; Dropping a window that is being moved.

(defun leaf-at (x y)
  (map-leaves (lambda (leaf)
                (when (and (node-visible leaf)
                           (rl:point-in-rectangle-p x y (node-x leaf) (node-y leaf) (node-width leaf) (node-height leaf)))
                  (return-from leaf-at leaf)))
              (ui-dock *ui*))
  nil)

(defun dock-targets ()
  "Where the window being moved can be dropped: a list of (node side x y width
height), the last four being the button to drop it on."
  (let ((pane (ui-dock-pane *ui*)) (size 34.0) (root (ui-dock *ui*)))
    (when (and pane (= (pane-frame pane) (ui-frame *ui*)))
      (flet ((around (node x y width height step)
               (let ((cx (+ x (/ (- width size) 2))) (cy (+ y (/ (- height size) 2))))
                 (loop for (side dx dy) in '((:left -1 0) (:right 1 0) (:top 0 -1) (:bottom 0 1))
                       collect (list node side
                                     (if step
                                         (+ cx (* dx step))
                                         (cond ((minusp dx) (+ x 10)) ((plusp dx) (- (+ x width) size 10)) (t cx)))
                                     (if step
                                         (+ cy (* dy step))
                                         (cond ((minusp dy) (+ y 10)) ((plusp dy) (- (+ y height) size 10)) (t cy)))
                                     size size)))))
        (if (or (null root) (not (node-visible root)))
            (list (list nil :center (+ (pane-x pane) (/ (- (pane-width pane) size) 2))
                        (+ (pane-y pane) (/ (- (pane-height pane) size) 2)) size size))
            (let ((leaf (leaf-at (rl:mouse-x) (rl:mouse-y))))
              (append
               (when leaf
                 (cons (list leaf :center (+ (node-x leaf) (/ (- (node-width leaf) size) 2))
                             (+ (node-y leaf) (/ (- (node-height leaf) size) 2)) size size)
                       (around leaf (node-x leaf) (node-y leaf) (node-width leaf) (node-height leaf) (+ size 5))))
               (when (split-p root)
                 (around root (node-x root) (node-y root) (node-width root) (node-height root) nil)))))))))

(defun target-under-mouse ()
  (find-if (lambda (target) (apply #'rl:point-in-rectangle-p (rl:mouse-x) (rl:mouse-y) (cddr target)))
           (dock-targets)))

(defun draw-dock-targets ()
  "While a window is moved, show where it can be dropped and what it would cover."
  (when (ui-moving *ui*)
    (let ((chosen (target-under-mouse)))
      (when chosen
        (destructuring-bind (node side &rest place) chosen
          (declare (ignore place))
          (let* ((area (or node (ui-dock-pane *ui*)))
                 (x (if node (node-x area) (pane-x area))) (y (if node (node-y area) (pane-y area)))
                 (width (if node (node-width area) (pane-width area))) (height (if node (node-height area) (pane-height area))))
            (multiple-value-call #'rl:draw-rectangle
              (ecase side
                (:center (values x y width height))
                (:left (values x y (/ width 2) height))
                (:right (values (+ x (/ width 2)) y (/ width 2) height))
                (:top (values x y width (/ height 2)))
                (:bottom (values x (+ y (/ height 2)) width (/ height 2))))
              (style :selected)))))
      (loop for target in (dock-targets)
            for (nil side x y width height) = target
            do (rl:draw-rectangle x y width height (style :popup) :radius 5)
               (rl:draw-rectangle x y width height (style (if (equal target chosen) :accent :border)) :radius 5 :outline 1.5)
               (let ((color (style (if (equal target chosen) :accent :text-dim))) (a 8) (b (- width 16)))
                 (rl:draw-rectangle (+ x a) (+ y a) b b color :radius 2 :outline 1.2)
                 (ecase side
                   (:center (rl:draw-rectangle (+ x a) (+ y a) b b color :radius 2))
                   (:left (rl:draw-rectangle (+ x a) (+ y a) (/ b 2) b color))
                   (:right (rl:draw-rectangle (+ x a (/ b 2)) (+ y a) (/ b 2) b color))
                   (:top (rl:draw-rectangle (+ x a) (+ y a) b (/ b 2) color))
                   (:bottom (rl:draw-rectangle (+ x a) (+ y a (/ b 2)) b (/ b 2) color))))))))

(defun finish-moving ()
  (let ((pane (ui-moving *ui*)))
    (when (and pane (rl:mouse-released-p))
      (let ((target (target-under-mouse)))
        (when target (dock (pane-name pane) (first target) (second target))))
      (setf (ui-moving *ui*) nil))))

;;; Keeping the arrangement.

(defun written-dock (form)
  "FORM, a dock as a list, without the windows whose names cannot be written. A part that is left with nothing
is left out."
  (cond ((null form) nil)
        ((member (first form) '(:row :column))
         (destructuring-bind (axis ratio first second) form
           (let ((first (written-dock first)) (second (written-dock second)))
             (if (and first second) (list axis ratio first second) (or first second)))))
        (t (remove-if-not #'written-p form))))

(defun save-layout (path)
  "Write where windows are, docked and floating, to the file PATH. A window whose :ID is an object, and not a
name that can be written, is left out."
  (with-open-file (out path :direction :output :if-exists :supersede)
    (with-standard-io-syntax
      (print (list :raclette-layout 1 :dock (written-dock (dock-layout))
                   :windows (loop for pane being the hash-values of (ui-panes *ui*)
                                  when (and (eq (pane-kind pane) :window) (null (pane-dock pane)) (written-p (pane-name pane)))
                                    ;; A collapsed window is as high as its title: what it comes back to is kept.
                                    collect (list (pane-name pane) (pane-x pane) (pane-y pane) (pane-width pane)
                                                  (if (pane-collapsed pane) (pane-full-height pane) (pane-height pane))
                                                  :collapsed (pane-collapsed pane) :fits (pane-fits pane))))
             out)))
  path)

(defun load-layout (path)
  "Put windows where they were when SAVE-LAYOUT wrote the file PATH; return true
if there was such a file. Call it before the first frame: before RUN for a
window on the desktop."
  (with-open-file (in path :if-does-not-exist nil)
    (when in
      (let ((form (with-standard-io-syntax (let ((*read-eval* nil)) (read in nil)))))
        (when (and (consp form) (eq (first form) :raclette-layout))
          (setf (dock-layout) (getf (cddr form) :dock))
          (loop for (name x y width height . more) in (getf (cddr form) :windows)
                do (let ((pane (get-pane (window-id name) :name name :kind :window)))
                     ;; A width above nothing is how a window knows that it has a place.
                     (setf (pane-x pane) x (pane-y pane) y (pane-width pane) (max 1.0 width) (pane-height pane) height
                           (pane-full-height pane) height
                           (pane-collapsed pane) (getf more :collapsed) (pane-fits pane) (getf more :fits))))
          t)))))
