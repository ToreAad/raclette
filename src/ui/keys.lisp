(in-package #:raclette.ui)

;;; Where the keyboard is, and the keys that take it elsewhere. Every widget
;;; that can be used leaves a STOP behind when it is drawn, so at the end of a
;;; frame it is known what there is to go to, and where on the screen it is.
;;;
;;; Tab goes through a window in the order of the program; the arrows go to
;;; what is seen in that direction, unless the widget needs them itself.
;;; Ctrl+Tab goes to the next window, Alt to the menu bar, and Escape back.

(defun find-stop (id) (and id (find id (ui-stops *ui*) :key #'stop-id)))
(defun stop-root (stop) (pane-root (stop-pane stop)))

(defun go-to-stop (stop)
  "Give the keyboard to the widget of STOP, and scroll so that it is seen."
  (activate-keyboard (stop-id stop) :shown t)
  (show-stop stop)
  (rl:request-frame 2)
  t)

(defun show-stop (stop)
  "Scroll the panes around STOP as far as it takes to see it."
  (let ((y (stop-y stop)) (height (stop-height stop)) (margin 8.0))
    (loop for pane = (stop-pane stop) then (pane-parent pane)
          do (let* ((above (- y (pane-inner-y pane))) (below (- (+ above height) (pane-inner-height pane))))
               (when (plusp (scroll-limit pane))
                 (setf (pane-scroll-goal pane)
                       (cond ((minusp above) (max 0.0 (+ (pane-scroll-y pane) above (- margin))))
                             ;; What is higher than the pane is shown from its top.
                             ((plusp below) (+ (pane-scroll-y pane) (min above (+ below margin))))))
                 (when (minusp above) (setf (pane-stick pane) nil)))
               ;; For the pane around this one, it is where it will have been scrolled to.
               (setf y (rl:clamp y (pane-inner-y pane)
                                 (max (pane-inner-y pane) (- (+ (pane-inner-y pane) (pane-inner-height pane)) height)))))
          while (eq (pane-kind pane) :child))))

;;; Tab.

(defun top-popup ()
  "The popup in front, if it is there to be used."
  (let ((popup (car (last (ui-popups *ui*)))))
    (when (and popup (popup-pane popup) (= (pane-frame (popup-pane popup)) (ui-frame *ui*))
               (not (pane-hidden (popup-pane popup))))
      popup)))

(defun stops-in (root)
  "The stops in the outermost pane ROOT, in the order of the program."
  (reverse (remove root (ui-stops *ui*) :key #'stop-root :test-not #'eq)))

(defun stops-in-reach (here)
  "What Tab goes through: the popup in front, or the window that the stop HERE is
in, or the one last worked in; and if there is nothing in that, everything."
  (let ((popup (top-popup)))
    (or (stops-in (cond (popup (popup-pane popup)) (here (stop-root here)) (t (ui-focused *ui*))))
        (unless (and popup (popup-modal popup)) (reverse (ui-stops *ui*))))))

(defun tab-stop-p (stop here)
  "True if Tab goes from HERE to STOP. The lines of a DO-VISIBLE may be a million:
Tab goes through one of those in view, and then on to what is after them all."
  (let ((line (stop-line stop)) (from (and here (stop-line here))) (pane (stop-pane stop)))
    (cond ((null line))
          ((and from (eq (car line) (car from))) (eql (cdr line) (cdr from)))
          (t (< (pane-inner-y pane)
                (+ (stop-y stop) (/ (stop-height stop) 2))
                (+ (pane-inner-y pane) (pane-inner-height pane)))))))

(defun go-to-next (here back)
  "Take the keyboard to the stop after HERE, or if BACK, the one before it."
  (let* ((stops (stops-in-reach here)) (stops (if back (reverse stops) stops))
         (next (find-if (lambda (stop) (tab-stop-p stop here)) (append (rest (member here stops)) stops))))
    (when next (go-to-stop next))))

;;; The arrows.

(defun stop-within-p (stop pane)
  "True if STOP is in PANE, or in a pane in it that shows it."
  (loop for inner = (stop-pane stop) then (pane-parent inner)
        until (eq inner pane)
        always (and (eq (pane-kind inner) :child)
                    (<= (pane-inner-y inner) (+ (stop-y stop) (/ (stop-height stop) 2))
                        (+ (pane-inner-y inner) (pane-inner-height inner))))))

(defun stop-distance (here stop key)
  "How far STOP is from HERE in the direction of the arrow KEY, or nil if it is not there."
  (flet ((span (stop across)
           (if across
               (values (stop-x stop) (+ (stop-x stop) (stop-width stop)))
               (values (stop-y stop) (+ (stop-y stop) (stop-height stop))))))
    (let ((sideways (member key '(:left :right))) (back (member key '(:left :up))))
      (multiple-value-bind (a0 a1) (span here sideways)
        (multiple-value-bind (b0 b1) (span stop sideways)
          (multiple-value-bind (c0 c1) (span here (not sideways))
            (multiple-value-bind (d0 d1) (span stop (not sideways))
              (let ((gap (if back (- a0 b1) (- b0 a1))) (aside (max 0.0 (- d0 c1) (- c0 d1)))
                    (shared (- (min c1 d1) (max c0 d0))))
                (when (and (> gap (* -0.5 (min (- a1 a0) (- b1 b0))))
                           ;; To the side is only what is on the same line.
                           (or (not sideways) (> shared (* 0.3 (min (- c1 c0) (- d1 d0))))))
                  ;; The next line counts for more than what is straight below.
                  (+ (max 0.0 gap) (* 0.1 aside) (* 0.01 (abs (- (+ c0 c1) (+ d0 d1))))))))))))))

(defun nearest-stop (here key pane)
  "The stop in PANE to go to from HERE with the arrow KEY."
  (let ((best nil) (least 0.0))
    (dolist (stop (reverse (ui-stops *ui*)) best)
      (when (and (not (eq stop here)) (stop-within-p stop pane))
        (let ((distance (stop-distance here stop key)))
          (when (and distance (or (null best) (< distance least))) (setf best stop least distance)))))))

(defun scroll-by (pane distance)
  "Scroll PANE down by DISTANCE, and return true, unless it is at its end."
  (let* ((from (or (pane-scroll-goal pane) (pane-scroll-y pane)))
         (to (rl:clamp (+ from distance) 0.0 (scroll-limit pane))))
    (when (> (abs (- to from)) 0.5)
      (setf (pane-scroll-goal pane) (f32 to) (pane-stick pane) nil)
      (rl:request-frame 2)
      t)))

(defun go-with-arrow (here key)
  "Take the keyboard from HERE to what is in the direction of KEY. A pane is gone
through to its end, scrolling, before the keyboard leaves it."
  (loop with step = (case key (:up -48.0) (:down 48.0) (t 0.0))
        for pane = (stop-pane here) then (pane-parent pane)
        do (let ((stop (nearest-stop here key pane)))
             (cond (stop (return (go-to-stop stop)))
                   ((scroll-by pane step) (return t))))
        while (eq (pane-kind pane) :child)
        finally (return (or (step-in-menu key)
                            ;; In a menu, the first comes after the last.
                            (when (and (top-popup) (member key '(:up :down))) (go-to-next here (eq key :up)))))))

(defun scroll-page (here direction)
  "Scroll what HERE is in, or the window last worked in, by a page."
  (loop for pane = (if here (stop-pane here) (ui-focused *ui*)) then (pane-parent pane)
        while pane
        until (scroll-by pane (* direction 0.9 (pane-inner-height pane)))
        while (eq (pane-kind pane) :child)))

;;; Menus.

(defun step-in-menu (key)
  "Left goes back from a menu inside another; else left and right open the menu
beside the one that is open in the bar."
  (let* ((ui *ui*) (popups (ui-popups ui)) (last (car (last popups))))
    (when (and last (member key '(:left :right)))
      (let* ((from (position-if (lambda (popup)
                                  (let ((owner (find-stop (popup-owner popup)))) (and owner (eq (stop-kind owner) :bar))))
                                popups :from-end t))
             (inside (if from (> (length popups) (1+ from)) (rest popups))))
        (cond ((and inside (eq key :left) (popup-menu last))
               (setf (ui-popups ui) (butlast popups))
               (return-from-popups))
              (from
               (let* ((owner (find-stop (popup-owner (nth from popups))))
                      (bar (remove :bar (stops-in (stop-root owner)) :key #'stop-kind :test-not #'eq))
                      (bar (if (eq key :left) (reverse bar) bar))
                      (next (or (second (member owner bar)) (first bar))))
                 (setf (ui-popups ui) (subseq popups 0 from) (ui-popups-before ui) (ui-popups ui)
                       (ui-menu-to-open ui) (stop-id next))
                 (go-to-stop next))))))))

(defun note-alt ()
  "True in the frame in which Alt is let go, if nothing else was done while it was down."
  (let ((ui *ui*) (keys (keys-pressed)))
    (when (or keys (rl:mouse-pressed-p) (plusp (length (rl:typed-text))))
      (setf (ui-alt ui) (equal keys '(:left-alt))))
    ;; When the window loses the keyboard, as with Alt+Tab, all keys are let go.
    (when (rl:key-released-p :left-alt)
      (and (shiftf (ui-alt ui) nil) (rl:window-focused-p)))))

(defun leave-menu-bar ()
  "Take the keyboard back to where it was before Alt was pressed."
  (activate-keyboard (shiftf (ui-before-menu *ui*) nil) :shown t)
  (rl:request-frame 2)
  t)

(defun go-to-menu-bar (here)
  "Take the keyboard to the menu bar of the window last worked in, or to the main
one; and if it is there, or a menu is open, back."
  (let* ((ui *ui*) (popups (ui-popups ui))
         (bars (remove :bar (reverse (ui-stops ui)) :key #'stop-kind :test-not #'eq))
         (stop (or (find (ui-focused ui) bars :key #'stop-root)
                   (find :bar bars :key (lambda (stop) (pane-kind (stop-root stop)))))))
    (cond ((find-if #'popup-modal popups))
          ((or popups (and here (eq (stop-kind here) :bar)))
           (setf (ui-popups ui) '() (ui-popups-before ui) '())
           (leave-menu-bar))
          (stop
           (setf (ui-before-menu ui) (ui-keyboard ui))
           (go-to-stop stop)))))

;;; Popups and windows that come and go.

(defun enter-popup (here)
  "If the keyboard is in use, take it to a popup that has opened: to what is
chosen there, or to the first widget."
  (let ((popup (top-popup)))
    (when (and popup (keyboard-used-p) (not (and here (eq (stop-root here) (popup-pane popup)))))
      (let ((stops (stops-in (popup-pane popup))))
        (when stops (go-to-stop (or (find :chosen stops :key #'stop-kind) (first stops))))))))

(defun return-from-popups ()
  "If the keyboard was in a popup that has closed, take it back to what opened it."
  (let* ((ui *ui*) (gone (find-if-not (lambda (popup) (member popup (ui-popups ui))) (ui-popups-before ui)))
         (owner (and gone (find-stop (popup-owner gone)))))
    (setf (ui-popups-before ui) (ui-popups ui))
    (when (and owner (keyboard-used-p))
      ;; After a choice in a menu, one is done with the menu bar too.
      (if (and (eq (stop-kind owner) :bar) (not (rl:key-pressed-p :escape)))
          (leave-menu-bar)
          (go-to-stop owner)))))

(defun go-to-next-window (back)
  "Put the next window in front, or if BACK, the one before, and the keyboard in it."
  (let* ((ui *ui*) (windows (if back (ui-windows ui) (reverse (ui-windows ui))))
         (next (or (second (member (ui-focused ui) windows)) (first windows))))
    (when (and next (notany #'popup-modal (ui-popups ui)))
      (setf (ui-popups ui) '() (ui-popups-before ui) '())
      (focus-window (pane-name next))
      (when (pane-collapsed next) (collapse-pane next))
      (activate-keyboard nil)
      ;; What is behind another tab is not laid out yet, so its widgets come later.
      (setf (ui-entering ui) (cons next (+ (ui-frame ui) 4)))
      (rl:request-frame 4))))

(defun enter-window ()
  "Take the keyboard to the first widget of the window that Ctrl+Tab went to."
  (let ((ui *ui*))
    (when (ui-entering ui)
      (destructuring-bind (pane . until) (ui-entering ui)
        (let ((stop (or (find :bar (stops-in pane) :key #'stop-kind :test-not #'eq) (first (stops-in pane)))))
          (when (or stop (> (ui-frame ui) until) (rl:mouse-pressed-p)) (setf (ui-entering ui) nil))
          (when (and stop (null (ui-keyboard ui))) (go-to-stop stop)))))))

(defun keep-keyboard ()
  "When the widget that has the keyboard is gone, because it was removed or
scrolled away, take the keyboard to what is nearest to where it was."
  (let* ((ui *ui*) (before (ui-last-stop ui)))
    (when (and (ui-keyboard ui) (not (ui-keyboard-seen ui)))
      (let ((near nil) (least 0.0))
        (when (and before (keyboard-used-p))
          (dolist (stop (ui-stops ui))
            (let ((distance (abs (- (stop-y stop) (stop-y before)))))
              (when (and (eq (stop-pane stop) (stop-pane before)) (or (null near) (<= distance least)))
                (setf near stop least distance)))))
        (activate-keyboard (and near (stop-id near)) :shown t)))
    (setf (ui-last-stop ui) (find-stop (ui-keyboard ui)))))

(defun leave-what-is-behind-a-dialog ()
  "Take the keyboard from a widget that a dialog is in front of: nothing there can be used until it closes."
  (let* ((ui *ui*) (modal (find-if #'popup-modal (ui-popups ui) :from-end t)) (pane (and modal (popup-pane modal)))
         (here (find-stop (ui-keyboard ui))))
    ;; A dialog is hidden in its first frame, and after that the keyboard has had its chance to go into it.
    (when (and pane here (= (pane-frame pane) (ui-frame ui)) (not (pane-hidden pane))
               (< (pane-depth (stop-root here)) (pane-depth pane)))
      (activate-keyboard nil))))

(defun move-keyboard ()
  "Do what the keys that move the keyboard say, at the end of a frame."
  (let* ((ui *ui*) (here (find-stop (ui-keyboard ui))) (alt (note-alt)) (back (rl:key-down-p :shift))
         (ctrl (or (rl:key-down-p :ctrl) (command-key-p))) (plain (not (or ctrl (rl:key-down-p :alt))))
         (own (and here (stop-keys here))))
    (flet ((pressed (key) (and plain (rl:key-pressed-p key :repeat t))))
      (cond ((return-from-popups))
            ((enter-window))
            ((enter-popup here))
            (alt (go-to-menu-bar here))
            ((and (rl:key-down-p :ctrl) (rl:key-pressed-p :tab :repeat t)) (go-to-next-window back))
            ((pressed :tab) (go-to-next here back))
            ((and (pressed :escape) (keyboard-used-p) (null (ui-popups ui)) (not (ui-cancelled ui)))
             (if (and here (eq (stop-kind here) :bar)) (leave-menu-bar) (activate-keyboard nil)))
            ((or back (eq own t)))
            ((pressed :page-up) (scroll-page here -1))
            ((pressed :page-down) (scroll-page here 1))
            (t (let ((key (find-if #'pressed '(:up :down :left :right))))
                 (cond ((or (null key) (member key own)))
                       ((and here (keyboard-used-p)) (go-with-arrow here key))
                       ;; A popup that the mouse opened can be gone on with from the keyboard.
                       ((and (null here) (top-popup)) (go-to-next nil (eq key :up)))))))
      (leave-what-is-behind-a-dialog)
      (keep-keyboard))))
