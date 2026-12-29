(in-package #:raclette.ui)

;;; Widgets. One that changes a value takes a place, as SETF and INCF do:
;;;
;;;   (slider "Speed" (ship-speed ship) 0 10)
;;;
;;; reads the place, sets it when the user moves the slider, and returns true
;;; in the frame in which it does. The forms in the place are evaluated once,
;;; as SETF has it. Behind each such macro is a function that takes the value
;;; and returns true and the new one.

(defmacro define-place-widget (name (place &rest lambda-list) documentation function &rest call)
  "Define the macro NAME, whose second argument PLACE is changed by FUNCTION. CALL
is the rest of the arguments of FUNCTION; the first two are label and value."
  `(defmacro ,name (label ,place ,@lambda-list &environment environment)
     ,documentation
     (multiple-value-bind (bindings get set) (place-parts ,place environment)
       (let ((changed (gensym "CHANGED")) (value (gensym "VALUE")))
         `(let* ,bindings
            (multiple-value-bind (,changed ,value)
                (,',function (or ,label ',(list :place ,place)) ,get ,,@call)
              (when ,changed ,(funcall set value))
              ,changed))))))

(defun label-text (label)
  "What is shown of LABEL: nothing, if it was made from a place."
  (if (stringp label) label nil))

;;; Text.

(defun put-line (string color)
  (multiple-value-bind (width height) (rl:measure-text string :size (style :font-size) :font (font))
    (multiple-value-bind (x y) (place-item width height :text t)
      (setf (ui-item-hovered *ui*) (mouse-over-p x y width height))
      (put-text string x y color)))
  nil)

(defun format-text (control arguments)
  (if arguments (apply #'format nil control arguments) control))

(defun text (control &rest arguments)
  "Show some text. With ARGUMENTS, CONTROL is for FORMAT; alone, it is shown as it is."
  (put-line (format-text control arguments) (ink :text)))

(defun dim-text (control &rest arguments)
  "Show text that matters less."
  (put-line (format-text control arguments) (ink :text-dim)))

(defun colored-text (color control &rest arguments)
  "Show text in COLOR, or in the colour of the style that COLOR names, such as :BAD."
  (put-line (format-text control arguments) (if (keywordp color) (ink color) color)))

(defun wrapped-text (control &rest arguments)
  "Show text on as many lines as it takes to fit in the pane."
  (let ((width (if (measured-p) (* 30 (style :font-size)) (available-width))))
    (put-line (format nil "~{~A~^~%~}" (rl:wrap-text (format-text control arguments) width :size (style :font-size) :font (font)))
              (ink :text))))

(defun bullet-text (control &rest arguments)
  "Show text after a dot."
  (multiple-value-bind (x y) (place-item 8 (text-height) :text t)
    (rl:draw-circle (+ x 4) (+ y (/ (text-height) 2)) 2.2 (ink :text-dim)))
  (same-line)
  (put-line (format-text control arguments) (ink :text)))

(defun heading (control &rest arguments)
  "Show text that is larger than the rest."
  (with-style (:font-size (* 1.35 (style :font-size)))
    (put-line (format-text control arguments) (ink :text))))

(defun value-text (label control &rest arguments)
  "Show a value with its LABEL to the right, as the fields do."
  (let ((width (resolve-width nil)) (text (format-text control arguments)))
    (multiple-value-bind (x y) (place-item width (text-height) :text t)
      (rl:with-clip (x y width (text-height)) (put-text text x y (ink :text))))
    (put-label label)))

(defun separator (&optional label)
  "Draw a line across the pane, with LABEL in it if there is one."
  (let* ((pane *pane*) (left (pane-cursor-x pane)) (right (pane-right pane)))
    (multiple-value-bind (x y) (place-item 0 (if label (text-height) 5))
      (declare (ignore x))
      (let ((middle (+ y (if label (/ (text-height) 2) 2))) (at left))
        (when label
          (rl:draw-rectangle left (fround middle) 12 1 (ink :border))
          (put-text label (+ left 20) y (ink :text-dim))
          (setf at (+ left 28 (width-of label))))
        (rl:draw-rectangle at (fround middle) (max 0 (- right at)) 1 (ink :border)))))
  nil)

(defun put-label (label)
  "Show LABEL to the right of the field just drawn."
  (let ((text (label-text label)))
    (when text
      ;; The label belongs to the field: what is asked of the last item is about that.
      (call-keeping-item
       (lambda ()
         (same-line :gap 6)
         (multiple-value-bind (x y) (place-item (width-of text) (text-height) :text t)
           (put-text text x y (ink :text))))))))

(defun hint (control &rest arguments)
  "Explain the last widget, beside the mouse, when that has been over it a moment."
  (when (and (item-hovered-p :after 0.45) (null (ui-cargo *ui*)))
    (tooltip () (apply #'wrapped-text control arguments))))

;;; Buttons.

(defun draw-button-ground (x y width height hovered held &optional (kind :button))
  (rl:draw-rectangle x y width height
                     (ink (ecase kind
                            (:button (cond (held :button-active) (hovered :button-hot) (t :button)))
                            (:accent (cond (held :accent-active) (hovered :accent-hot) (t :accent)))
                            (:field (cond (held :field-active) (hovered :field-hot) (t :field)))))
                     :radius (style :radius)))

(defun button (label &key id width height primary)
  "A button. Returns true when it is clicked. WIDTH is as for WITH-WIDTH; without
it the button is as wide as its label. PRIMARY makes it stand out."
  (let* ((width (if width (resolve-width width) (fround (+ (width-of label) (* 2 (+ 4 (style :field-x)))))))
         (height (if height (resolve-height height) (field-height))) (id (make-id (or id label))))
    (multiple-value-bind (x y) (place-item width height)
      (multiple-value-bind (clicked hovered held) (interact id x y width height)
        (draw-button-ground x y width height hovered held (if primary :accent :button))
        (draw-keyboard-ring id x y width height)
        (let ((text (fit-text label (- width 6))))
          (put-text text (+ x (/ (- width (width-of text)) 2)) (+ y (/ (- height (text-height)) 2))
                    (ink (if primary :on-accent :text))))
        clicked))))

(defun small-button (label &key id)
  "A button no higher than a line of text, to go inside text."
  (let ((width (fround (+ (width-of label) 12))) (height (text-height)) (id (make-id (or id label))))
    (multiple-value-bind (x y) (place-item width height :text t)
      (multiple-value-bind (clicked hovered held) (interact id x y width height)
        (draw-button-ground x y width height hovered held)
        (draw-keyboard-ring id x y width height)
        (put-text label (+ x 6) y (ink :text))
        clicked))))

(defun arrow-button (direction &key id)
  "A square button with an arrow: :LEFT, :RIGHT, :UP or :DOWN."
  (let ((size (field-height)) (id (make-id (or id direction))))
    (multiple-value-bind (x y) (place-item size size)
      (multiple-value-bind (clicked hovered held) (interact id x y size size)
        (draw-button-ground x y size size hovered held)
        (draw-keyboard-ring id x y size size)
        (draw-arrow x y size direction (ink :text))
        clicked))))

(defun invisible-button (id width height)
  "Room that can be clicked but shows nothing: draw in ITEM-RECTANGLE what it is
to look like. Returns, as values, true if it was clicked, is under the mouse, and
is held."
  (let ((width (f32 width)) (height (f32 height)) (id (make-id id)))
    (multiple-value-bind (x y) (place-item width height)
      (draw-keyboard-ring id x y width height)
      (interact id x y width height :pull t))))

(defun link (label &key id)
  "Text that can be clicked."
  (let ((width (width-of label)) (height (text-height)) (id (make-id (or id label))))
    (multiple-value-bind (x y) (place-item width height :text t)
      (multiple-value-bind (clicked hovered) (interact id x y width height)
        (when hovered
          (rl:set-cursor :pointer)
          (rl:draw-rectangle x (+ y height -2) width 1 (ink :accent-hot)))
        (draw-keyboard-ring id x y width height)
        (put-text label x y (ink (if hovered :accent-hot :accent)))
        clicked))))

(defun image (image &key width height (tint rl:+white+) source)
  "Show IMAGE, in its own size or that given."
  (let* ((sw (if source (abs (third source)) (rl:image-width image))) (sh (if source (abs (fourth source)) (rl:image-height image)))
         (width (cond ((eq width :fill) (available-width)) (width) (height (/ (* height sw) (max 1 sh))) (t sw)))
         (height (or height (/ (* width sh) (max 1 sw)))))
    (multiple-value-bind (x y) (place-item width height)
      (setf (ui-item-hovered *ui*) (mouse-over-p x y width height))
      (rl:draw-image image x y :width width :height height :tint (if *disabled* (rl:fade tint 0.4) tint) :source source))
    nil))

(defun image-button (id image &key (width (rl:image-width image)) (height (rl:image-height image)) source)
  "A button with IMAGE on it. Returns true when it is clicked."
  (let ((w (f32 (+ width 8))) (h (f32 (+ height 8))) (id (make-id id)))
    (multiple-value-bind (x y) (place-item w h)
      (multiple-value-bind (clicked hovered held) (interact id x y w h)
        (draw-button-ground x y w h hovered held)
        (draw-keyboard-ring id x y w h)
        (rl:draw-image image (+ x 4) (+ y 4) :width width :height height :source source)
        clicked))))

;;; Choices.

(defun %choice (label chosen shape)
  "The box or circle of a checkbox or radio button, and its label."
  (let* ((id (make-id label)) (text (label-text label)) (size (fround (+ 4 (text-height)))) (height (line-height))
         (width (if text (+ size 8 (width-of text)) size)))
    (multiple-value-bind (x top) (place-item width height)
      (multiple-value-bind (clicked hovered held) (interact id x top width height)
        (let* ((y (+ top (fround (/ (- height size) 2))))
               (color (if chosen
                         (ink (cond (held :accent-active) (hovered :accent-hot) (t :accent)))
                         (ink (cond (held :field-active) (hovered :field-hot) (t :field)))))
              (middle (+ x (/ size 2))) (centre (+ y (/ size 2))))
          (ecase shape
            (:box
             (rl:draw-rectangle x y size size color :radius 4)
             (unless chosen (rl:draw-rectangle x y size size (ink :border) :radius 4 :outline 1))
             (when chosen
               (rl:draw-lines (list (+ x (* size 0.27)) (+ y (* size 0.52)) (+ x (* size 0.44)) (+ y (* size 0.69))
                                    (+ x (* size 0.74)) (+ y (* size 0.33)))
                              (ink :on-accent) :thickness 2)))
            (:circle
             (rl:draw-circle middle centre (/ size 2) color)
             (unless chosen (rl:draw-circle middle centre (/ size 2) (ink :border) :outline 1))
             (when chosen (rl:draw-circle middle centre (* size 0.19) (ink :on-accent)))))
          (draw-keyboard-ring id x y size size)
          (when text (put-text text (+ x size 8) (+ y 2) (ink :text))))
        clicked))))

(defun %checkbox (label value)
  (if (%choice label value :box) (values (changed) (not value)) (values nil value)))

(define-place-widget checkbox (place)
  "A box to tick. PLACE is true while it is ticked. Returns true when it changes."
  %checkbox)

(defun %radio-button (label value choice test)
  (if (%choice label (funcall test value choice) :circle) (values (changed) choice) (values nil value)))

(define-place-widget radio-button (place choice &key (test '#'eql))
  "One of several choices for PLACE: a click sets it to CHOICE."
  %radio-button choice test)

(defun selectable (label selected &key id width height (close t))
  "A line that can be chosen, lit up if SELECTED. Returns true when it is clicked.
In a popup that closes it, unless CLOSE is nil."
  (let* ((width (f32 (cond ((numberp width) width)
                           ((measured-p) (max (available-width) (+ 12 (width-of label))))
                           (t (available-width)))))
         (height (f32 (or height (line-height)))) (id (make-id (or id label)))
         (needed (+ 12 (width-of label))) (pane *pane*) (max-x (pane-max-x pane)))
    (multiple-value-bind (x y) (place-item width height)
      ;; It fills the width there is, but needs only its label's.
      (setf (pane-max-x pane) (max max-x (+ x (min needed width))))
      (multiple-value-bind (clicked hovered held) (interact id x y width height :kind (when selected :chosen))
        (when (or selected hovered held)
          (rl:draw-rectangle x y width height (ink (if selected :selected :hot)) :radius (style :radius)))
        (when (and selected hovered) (rl:draw-rectangle x y width height (ink :hot) :radius (style :radius)))
        (draw-keyboard-ring id x y width height)
        (put-text (fit-text label (- width 8)) (+ x 6) (+ y (/ (- height (text-height)) 2)) (ink :text))
        (when (and clicked close (eq (pane-kind pane) :popup)) (close-popup))
        clicked))))

(defun %combo (label value choices key test width placeholder)
  (let* ((id (make-id label)) (popup-id (make-id :popup id)) (width (resolve-width width))
         (height (field-height)) (open (find-popup popup-id))
         (found (position value choices :test test)) (result value) (picked nil))
    (multiple-value-bind (x y) (place-item width height)
      (multiple-value-bind (clicked hovered held) (interact id x y width height)
        (draw-button-ground x y width height (or hovered open) held :field)
        (draw-keyboard-ring id x y width height)
        (put-text (fit-text (if found (princ-to-string (funcall key value)) placeholder)
                            (- width height (style :field-x)))
                  (+ x (style :field-x)) (+ y (style :field-y)) (ink (if found :text :text-dim)))
        (draw-arrow (- (+ x width) height) y height :down (ink :text-dim))
        (when clicked (toggle-popup popup-id x (+ y height 3))))
      (call-with-popup
       (lambda ()
         (let ((*id* popup-id))
           (flet ((choices ()
                    (map nil (lambda (choice)
                               (with-id (choice)
                                 (let ((now (funcall test choice value)))
                                   (when (selectable (princ-to-string (funcall key choice)) now) (setf picked t result choice))
                                   (when (and now (< (pane-frame *pane*) 0)) (scroll-to-here)))))
                         choices)))
             (if (> (length choices) 12)
                 (child ("choices" :height (* 12 (+ (line-height) 6)) :width (- width 20) :border nil :background nil) (choices))
                 (choices)))))
       popup-id :min-width width)
      (set-item-rectangle x y width height))
    (put-label label)
    (if (and picked (not (funcall test value result))) (values (changed) result) (values nil value))))

(define-place-widget combo (place choices &key (key '#'identity) (test '#'equal) width (placeholder ""))
  "A field that opens a list of CHOICES, a sequence, to set PLACE to one of them.
KEY returns what to show for a choice."
  %combo choices key test width placeholder)

(defun %list-box (label value choices key test width height)
  (let ((result value) (picked nil))
    (group ()
      (child (label :width (resolve-width width) :height (or height (* 7 (+ (line-height) 6))))
        (map nil (lambda (choice)
                   (with-id (choice)
                     (when (selectable (princ-to-string (funcall key choice)) (funcall test choice value) :close nil)
                       (setf picked t result choice))))
             choices)))
    (put-label label)
    (if (and picked (not (funcall test value result))) (values (changed) result) (values nil value))))

(define-place-widget list-box (place choices &key (key '#'identity) (test '#'equal) width height)
  "A list of CHOICES, all in view or scrolled to, to set PLACE to one of them."
  %list-box choices key test width height)

;;; Numbers.

(defun number-text (value format)
  (cond ((stringp format) (format nil format value))
        ((integerp value) (format nil "~D" value))
        (t (format nil "~,VF" (or format 3) value))))

(defun read-real (string)
  "The number written in STRING, or nil. It is not READ, so it cannot do harm."
  (let ((string (substitute #\. #\, (string-trim " " string))))
    (when (and (plusp (length string)) (some #'digit-char-p string)
               (every (lambda (c) (or (digit-char-p c) (find c "+-.eE"))) string))
      (ignore-errors (parse-number string)))))

(defun like (number model)
  "NUMBER as the same kind of number as MODEL."
  (etypecase model
    (integer (round number))
    (ratio (rational number))
    ;; What is typed may be larger than a float can be.
    (float (let ((most (if (typep model 'double-float) most-positive-double-float most-positive-single-float)))
             (coerce (rl:clamp number (- most) most) (type-of model))))))

(defun number-kind (value low high)
  "A number of the kind that VALUE is to have: whole only if the limits are too."
  (if (and (integerp value) (or (null low) (integerp low)) (or (null high) (integerp high)))
      value
      (if (floatp value) value (f32 value))))

(defun within (number low high)
  "NUMBER held to the limits LOW and HIGH. Either may be nil, for no limit, and they may be the wrong way round."
  (when (and low high (> low high)) (rotatef low high))
  (let ((number (if high (min number high) number)))
    (if low (max number low) number)))

(defun typed-text (value format)
  "VALUE as it is written while it is typed: by FORMAT only if that is a number of decimals."
  (number-text value (if (stringp format) nil format)))

(defun typing-id (id)
  "The id of the field of text that the number field ID is while it is typed in."
  (make-id :typing id))

(defvar *typing* :text "What is typed in a field, as EXPECT-TEXT has it.")

(defun edit-number (id x y width height value format low high)
  "While the number field ID is being typed in, draw that. Returns true, as
values, if it is, if the number changed, and the number."
  (let ((editor (ui-editor *ui*)) (field (typing-id id)) (by-key (keyboard-used-p)))
    (when (and editor (eql (editor-id editor) field) (eql (ui-keyboard *ui*) field))
      (multiple-value-bind (changed text entered) (let ((*typing* :number)) (edit-line field x y width height (editor-text editor)))
        (declare (ignore changed))
        ;; If the keyboard came from the number, it goes back there.
        (when (or entered (null (ui-keyboard *ui*))) (activate-keyboard (and by-key id) :shown by-key))
        (let ((number (read-real text)))
          ;; Until something is typed, the number is as it was, with all its decimals.
          (if (and number (string/= text (typed-text value format)))
              (let ((new (like (within number low high) value)))
                (values t (/= new value) new))
              (values t nil value)))))))

(defun start-number (id value format)
  "Turn the number field ID into a field of text."
  (let ((field (typing-id id)) (text (coerce (typed-text value format) 'simple-string)))
    (setf (ui-active *ui*) nil
          (ui-editor *ui*) (make-editor :id field :text text :cursor (length text) :anchor 0))
    (activate-keyboard field :shown (keyboard-on-p id))
    (rl:request-frame 2)))

(defun arrow-steps (id)
  "How many steps to the right the arrow keys ask for, if the number field ID has the keyboard."
  (if (keyboard-on-p id)
      (- (if (rl:key-pressed-p :right :repeat t) 1 0) (if (rl:key-pressed-p :left :repeat t) 1 0))
      0))

(defun nudge (id value step low high)
  "VALUE after the left and right arrows, if the number field ID has the keyboard. What they do not touch is not
held to the limits either: a program may have put it outside them."
  (let ((steps (arrow-steps id)))
    (if (zerop steps) value (like (within (+ value (* steps step)) low high) value))))

(defun slider-share (value low high logarithmic)
  "How far along a slider from LOW to HIGH the number VALUE is, from 0 to 1."
  (let ((value (within value low high)))
    (cond ((= low high) 0.0)
          (logarithmic (/ (log (/ value low)) (log (/ high low))))
          (t (/ (- value low) (- high low))))))

(defun slider-value (share low high logarithmic)
  "The number that is SHARE of the way along a slider from LOW to HIGH."
  (if logarithmic (* low (expt (/ high low) share)) (rl:lerp low high share)))

(defun slider-nudged (value steps low high step logarithmic)
  "VALUE after STEPS presses of the right arrow, each STEP, or a hundredth of the way along the slider."
  (let ((way (if (< high low) -1 1)))
    (cond (step (+ value (* steps way step)))
          (logarithmic
           (let ((new (slider-value (rl:clamp (+ (slider-share value low high t) (* 0.01 steps)) 0.0 1.0) low high t)))
             ;; A whole number may be too small for a hundredth of the way to change it.
             (if (and (integerp value) (= (round new) value)) (+ value (* steps way)) new)))
          ((integerp value) (+ value (* steps way)))
          (t (+ value (* steps (/ (- high low) 100)))))))

(defun %slider (label value low high format width logarithmic step)
  (let* ((id (make-id label)) (width (resolve-width width)) (height (field-height))
         (model (number-kind value low high)) (new model))
    (multiple-value-bind (x y) (place-item width height)
      (multiple-value-bind (editing changed number) (edit-number id x y width height model format low high)
        (cond
          (editing (setf new number) (unless changed (setf new model)))
          (t
           (multiple-value-bind (clicked hovered held) (interact id x y width height :keys '(:left :right) :pull :x)
             (when (or (key-clicked-p id) (and hovered (rl:mouse-pressed-p) (or (rl:double-clicked-p) (command-key-p))))
               (start-number id model format))
             (let ((steps (arrow-steps id)))
               ;; A finger that comes down may be going to scroll, so the slider waits until it knows.
               (when (if (eq (rl:pointer-kind) :touch) (or clicked (and held (nth-value 2 (finger-pan)))) held)
                 (let* ((share (rl:clamp (/ (- (rl:mouse-x) x 7) (max 1 (- width 14))) 0.0 1.0))
                        (v (slider-value share low high logarithmic))
                        (v (if step (* step (round v step)) v)))
                   (setf new (like (within v low high) model))))
               (unless (zerop steps)
                 (setf new (like (within (slider-nudged new steps low high step logarithmic) low high) model)))
               (let ((thumb (+ x 7 (* (rl:clamp (f32 (slider-share new low high logarithmic)) 0.0 1.0) (- width 14)))))
                 (draw-button-ground x y width height hovered held :field)
                 (rl:draw-rectangle x y (- thumb x -7) height (rl:fade (ink :accent) (if (or hovered held) 0.6 0.45))
                                    :radius (style :radius))
                 (rl:draw-rectangle (- thumb 3) (+ y 3) 6 (- height 6)
                                    (ink (cond (held :accent-active) (hovered :accent-hot) (t :accent))) :radius 3))
               (let ((text (number-text new format)))
                 (put-text text (+ x (/ (- width (width-of text)) 2)) (+ y (style :field-y)) (ink :text)))
               (draw-keyboard-ring id x y width height)))))))
    (put-label label)
    (if (/= new model) (values (changed) new) (values nil value))))

(define-place-widget slider (place low high &key format width logarithmic step)
  "A number between LOW and HIGH, set by dragging, or by the arrow keys. A double
click lets it be typed. PLACE holds a whole number if it and the limits are whole.
FORMAT is how many decimals to show, or a string for FORMAT, such as \"~,1F dB\".
STEP makes it a multiple of that; LOGARITHMIC gives small numbers more room, and
needs LOW and HIGH above 0. HIGH may be the lower of the two, and is then at the
left. A number that is outside them stays so until the user moves it."
  %slider low high format width logarithmic step)

(defun %drag (label value speed low high format width)
  (let* ((id (make-id label)) (width (resolve-width width)) (height (field-height))
         (model (number-kind value low high)) (new model))
    (multiple-value-bind (x y) (place-item width height)
      (multiple-value-bind (editing changed number) (edit-number id x y width height model format low high)
        (cond
          (editing (when changed (setf new number)))
          (t
           (multiple-value-bind (clicked hovered held) (interact id x y width height :keys '(:left :right) :pull :x)
             (when (or hovered held) (rl:set-cursor :resize-x))
             (when (or (key-clicked-p id) (and hovered (rl:mouse-pressed-p) (or (rl:double-clicked-p) (command-key-p)))
                       ;; A finger types with one tap, as people expect on a telephone.
                       (and clicked (eq (rl:pointer-kind) :touch) (< (abs (- (rl:mouse-x) (ui-grab-x *ui*))) 8)))
               (start-number id model format))
             (when held
               (unless (ui-grabbed *ui*) (setf (ui-grabbed *ui*) (list model)))
               (let ((v (+ (first (ui-grabbed *ui*))
                           (* (- (rl:mouse-x) (ui-grab-x *ui*)) speed
                              (cond ((rl:key-down-p :shift) 10) ((rl:key-down-p :alt) 0.1) (t 1))))))
                 (setf new (like (within v low high) model))))
             (setf new (nudge id new (if (integerp model) 1 speed) low high))
             (draw-button-ground x y width height hovered held :field)
             (let ((text (number-text new format)))
               (put-text text (+ x (/ (- width (width-of text)) 2)) (+ y (style :field-y)) (ink :text)))
             (draw-keyboard-ring id x y width height))))))
    (put-label label)
    (if (/= new model) (values (changed) new) (values nil value))))

(define-place-widget drag (place &key (speed 0.1) low high format width)
  "A number changed by dragging it to the sides, SPEED for each step of the mouse;
ten times that with Shift, a tenth with Alt. A double click, or a tap with a finger, lets it be typed. LOW
and HIGH, if given, limit it. FORMAT is as for SLIDER."
  %drag speed low high format width)

(defun %number-field (label value step low high format width)
  (let* ((new value) (button (field-height)) (width (resolve-width width)))
    (flet ((limit (v) (within v low high)))
      (group ()
        (multiple-value-bind (changed number)
            (%drag (list :number label) value (if (integerp value) 0.1 step) low high format (- width (* 2 (+ button 3))))
          (when changed (setf new number)))
        (same-line :gap 3)
        (when (arrow-button :left :id (list :less label)) (setf new (like (limit (- value step)) value)))
        (same-line :gap 3)
        (when (arrow-button :right :id (list :more label)) (setf new (like (limit (+ value step)) value))))
      (put-label label)
      (if (/= new value) (values (changed) new) (values nil value)))))

(define-place-widget number-field (place &key (step 1) low high format width)
  "A number with buttons that make it STEP less or more."
  %number-field step low high format width)

(defun progress-bar (share &key width label)
  "Show how much of something is done: SHARE is from 0 to 1. LABEL is written on
it, instead of the percentage."
  (let ((width (resolve-width (or width :fill))) (height (field-height)) (share (rl:clamp (f32 share) 0.0 1.0)))
    (multiple-value-bind (x y) (place-item width height)
      (setf (ui-item-hovered *ui*) (mouse-over-p x y width height))
      (rl:draw-rectangle x y width height (ink :field) :radius (style :radius))
      (when (plusp share)
        (rl:with-clip (x y (* width share) height)
          (rl:draw-rectangle x y width height (ink :accent) :radius (style :radius))))
      (let ((text (or label (format nil "~D%" (round (* 100 share))))))
        (put-text text (+ x (/ (- width (width-of text)) 2)) (+ y (style :field-y)) (ink :text)))))
  nil)

;;; Text fields.

(defun position-at (text x &optional (start 0) (end (length text)))
  "The position in the line of TEXT from START to END nearest to X."
  (let ((at 0.0))
    (loop for i from start below end
          do (let ((width (width-of (string (char text i)))))
               (when (< x (+ at (/ width 2))) (return i))
               (incf at width))
          finally (return end))))

(defun editor-for (id text lines)
  "The editor of the field ID, which has the keyboard; made anew if another field
had it, or the program changed the text behind it."
  (let ((editor (ui-editor *ui*)))
    (unless (and editor (eql id (editor-id editor)))
      (setf editor (make-editor :id id :text (coerce text 'simple-string) :lines lines)
            (ui-editor *ui*) editor)
      (when (ui-keyboard-shown *ui*) (setf (editor-cursor editor) (length text))))
    (unless (string= text (editor-text editor))
      (setf (editor-text editor) (coerce text 'simple-string))
      (setf (editor-cursor editor) (min (editor-cursor editor) (length text))
            (editor-anchor editor) (min (editor-anchor editor) (length text))))
    editor))

(defun caret-shown-p (editor)
  (incf (editor-blink editor) (rl:frame-time))
  (rl:request-frame)
  (and (rl:window-focused-p) (< (mod (editor-blink editor) 1.0) 0.55)))

(defun select-with-mouse (editor held hovered position)
  "Let the mouse move the cursor of EDITOR to POSITION, and select."
  (cond ((and hovered (rl:double-clicked-p)) (move-cursor editor position) (select-word editor) (setf (ui-grabbed *ui*) :word))
        ((and hovered (rl:mouse-pressed-p)) (move-cursor editor position (rl:key-down-p :shift)))
        ((and held (not (eq (ui-grabbed *ui*) :word))) (move-cursor editor position t))))

(defun edit-line (id x y width height text &key hint password)
  "A field with one line of text. Returns true, as values, if the text changed,
the text, and true if Enter was pressed."
  (multiple-value-bind (clicked hovered held) (interact id x y width height :keys t :pull :x)
    (declare (ignore clicked))
    (when (or hovered held) (rl:set-cursor :text))
    (when (and hovered (rl:mouse-pressed-p)) (activate-keyboard id))
    (let* ((focused (eql id (ui-keyboard *ui*))) (editor (when focused (editor-for id text nil))) (changed nil) (entered nil)
           (inset (style :field-x)) (room (- width (* 2 inset))))
      (flet ((shown (string) (if password (make-string (length string) :initial-element #\•) string)))
        (when focused
          (setf (editor-secret editor) password)
          (let ((position (position-at (shown (editor-text editor)) (+ (- (rl:mouse-x) x inset) (editor-scroll-x editor)))))
            (select-with-mouse editor held hovered position))
          (setf changed (edit-with-keys editor (constantly 0)))
          (when (or (rl:key-pressed-p :return) (rl:key-pressed-p :keypad-enter)) (setf entered t))
          (when (rl:key-pressed-p :escape) (activate-keyboard nil))
          (setf text (editor-text editor)))
        (draw-button-ground x y width height hovered nil :field)
        (when focused
          (rl:expect-text x y width height (if password :password *typing*))
          (rl:draw-rectangle x y width height (ink :accent) :radius (style :radius) :outline 1.5))
        (let* ((string (shown text))
               (cursor-x (if focused
                             (rl:text-width string :end (editor-cursor editor) :size (style :font-size) :font (font))
                             0.0))
               (top (+ y (/ (- height (text-height)) 2))))
          (when focused
            ;; Keep the cursor in view.
            (setf (editor-scroll-x editor)
                  (max 0.0 (min cursor-x (max (editor-scroll-x editor) (- cursor-x room -2))))))
          (let ((left (- (+ x inset) (if focused (editor-scroll-x editor) 0.0))))
            (rl:with-clip ((+ x 3) y (- width 6) height)
              (when focused
                (multiple-value-bind (start end) (selection editor)
                  (when (< start end)
                    (let ((a (rl:text-width string :end start :size (style :font-size) :font (font)))
                          (b (rl:text-width string :end end :size (style :font-size) :font (font))))
                      (rl:draw-rectangle (+ left a) (- top 1) (- b a) (+ (text-height) 2) (ink :selection) :radius 2)))))
              (if (and (zerop (length string)) hint)
                  (put-text hint left top (ink :text-dim))
                  (put-text string left top (ink :text)))
              (when (and focused (caret-shown-p editor))
                (rl:draw-rectangle (fround (+ left cursor-x)) top 1.5 (text-height) (ink :text)))))))
      (setf (ui-item-entered *ui*) entered)
      (values changed text entered))))

(defun %text-field (label value hint password width)
  (let ((id (make-id label)) (width (resolve-width width)) (height (field-height)))
    (multiple-value-bind (x y) (place-item width height)
      (multiple-value-bind (changed text) (edit-line id x y width height value :hint hint :password password)
        (when changed (changed))
        (put-label label)
        (values changed text)))))

(define-place-widget text-field (place &key hint password width)
  "One line of text to edit; PLACE holds a string. HINT is shown while it is
empty, and PASSWORD hides what is typed. Returns true when the text changes; see
ITEM-ENTERED-P for when Enter is pressed."
  %text-field hint password width)

(defun line-starts (text)
  "Where each line of TEXT begins, as a vector."
  (let ((starts (make-array 16 :adjustable t :fill-pointer 0)))
    (vector-push-extend 0 starts)
    (loop for i = (position #\Newline text) then (position #\Newline text :start (1+ i))
          while i do (vector-push-extend (1+ i) starts))
    starts))

(defun line-of (starts position)
  "The number of the line that POSITION is on."
  (let ((low 0) (high (1- (length starts))))
    (loop while (< low high)
          do (let ((middle (ceiling (+ low high) 2)))
               (if (<= (aref starts middle) position) (setf low middle) (setf high (1- middle)))))
    low))

(defstruct (lines (:constructor make-lines (text x y &aux (starts (line-starts text)))) (:copier nil) (:predicate nil))
  "The text of a text area, on the screen: its first line is at X, Y."
  text starts x y)

(defun lines-count (lines) (length (lines-starts lines)))
(defun start-of (lines line) (aref (lines-starts lines) line))
(defun end-of (lines line)
  (if (< (1+ line) (lines-count lines)) (1- (start-of lines (1+ line))) (length (lines-text lines))))
(defun offset-of (lines position)
  "How far to the right POSITION is."
  (rl:text-width (lines-text lines) :start (start-of lines (line-of (lines-starts lines) position)) :end position
                                    :size (style :font-size) :font (font)))
(defun position-on (lines line x) (position-at (lines-text lines) x (start-of lines line) (end-of lines line)))

(defun edit-lines (lines editor hovered held)
  "Let the mouse and the keyboard change EDITOR, and say if they changed the text."
  (when (or hovered held)
    (let ((line (rl:clamp (floor (- (rl:mouse-y) (lines-y lines)) (text-height)) 0 (1- (lines-count lines)))))
      (select-with-mouse editor held hovered (position-on lines line (- (rl:mouse-x) (lines-x lines))))))
  (when (rl:key-pressed-p :escape) (activate-keyboard nil))
  (edit-with-keys editor
                  (lambda (count)       ; the place COUNT lines away, as far to the right
                    (unless (editor-goal editor) (setf (editor-goal editor) (offset-of lines (editor-cursor editor))))
                    (let ((line (+ count (line-of (lines-starts lines) (editor-cursor editor)))))
                      (cond ((minusp line) 0)
                            ((>= line (lines-count lines)) (length (lines-text lines)))
                            (t (position-on lines line (editor-goal editor))))))))

(defun draw-lines-in-view (lines from to)
  "Draw the lines that can be seen, with what is between FROM and TO marked, and
return how wide the widest is."
  (let* ((pane *pane*) (height (text-height)) (x (lines-x lines)) (y (lines-y lines)) (top (pane-inner-y pane)) (widest 0.0))
    (loop for line from (max 0 (floor (- top y) height))
            to (min (1- (lines-count lines)) (ceiling (- (+ top (pane-inner-height pane)) y) height))
          do (let ((start (start-of lines line)) (end (end-of lines line)) (at (+ y (* line height))))
               (when (and (< from to) (<= from end) (> to start))
                 (let ((left (offset-of lines (max from start))) (right (offset-of lines (min to end))))
                   (rl:draw-rectangle (+ x left) at (+ (- right left) (if (> to end) 6 0)) height (ink :selection))))
               (setf widest (max widest (- (put-text (lines-text lines) x at (ink :text) :start start :end end) x)))))
    widest))

(defun follow-cursor (x y)
  "Scroll the pane so that the cursor, at X, Y, can be seen."
  (let* ((pane *pane*) (height (text-height)) (room (- (pane-inner-height pane) height 8)) (above (- y (pane-inner-y pane)))
         (right (- x (- (+ (pane-inner-x pane) (pane-inner-width pane)) 12))) (left (- (pane-inner-x pane) x -4)))
    (cond ((< above 4) (setf (pane-scroll-goal pane) (max 0.0 (+ (pane-scroll-y pane) above -8))))
          ((> above room)
           (setf (pane-scroll-goal pane) (+ (pane-scroll-y pane) (- above room) 4))
           ;; The new line is not in the height known from the last frame.
           (incf (pane-content-height pane) height)))
    ;; There is no bar to scroll sideways, but the text follows the cursor.
    (cond ((plusp right) (incf (pane-scroll-x pane) right) (incf (pane-content-width pane) right))
          ((plusp left) (setf (pane-scroll-x pane) (max 0.0 (- (pane-scroll-x pane) left)))))))

(defun draw-caret (lines editor follow)
  (let* ((cursor (editor-cursor editor)) (x (+ (lines-x lines) (offset-of lines cursor)))
         (y (+ (lines-y lines) (* (text-height) (line-of (lines-starts lines) cursor)))))
    (when follow (follow-cursor x y))
    (rl:expect-text (pane-inner-x *pane*) (rl:clamp y (pane-inner-y *pane*) (+ (pane-inner-y *pane*) (pane-inner-height *pane*)))
                    (pane-inner-width *pane*) (text-height) :lines)
    (when (caret-shown-p editor) (rl:draw-rectangle (fround x) y 1.5 (text-height) (ink :text)))))

(defun text-area-body (id value)
  "What is in the pane of a text area. Returns whether the text changed, and the text."
  (let* ((pane *pane*) (lines (make-lines value (pane-cursor-x pane) (pane-cursor-y pane))) (changed nil))
    (multiple-value-bind (clicked hovered held)
        (interact id (pane-inner-x pane) (pane-inner-y pane) (pane-inner-width pane) (pane-inner-height pane) :keys t)
      (declare (ignore clicked))
      (when (or hovered held) (rl:set-cursor :text))
      (when (and hovered (rl:mouse-pressed-p)) (activate-keyboard id))
      (let* ((editor (when (eql id (ui-keyboard *ui*)) (editor-for id value t))) (before (when editor (editor-cursor editor))))
        (when (and editor (edit-lines lines editor hovered held))
          (setf changed t lines (make-lines (editor-text editor) (lines-x lines) (lines-y lines))))
        (multiple-value-bind (from to) (if editor (selection editor) (values 0 0))
          (place-item (draw-lines-in-view lines from to) (* (text-height) (lines-count lines))))
        (when editor (draw-caret lines editor (or changed (/= before (editor-cursor editor)))))))
    (values changed (lines-text lines))))

(defun %text-area (label value width height mono)
  (let ((id (make-id label)) (changed nil) (text value))
    (with-style (:font (if mono (mono-font) (style :font)))
      (child (label :width (or width :fill) :height (or height (* 8 (text-height))) :background :field)
        (setf (values changed text) (text-area-body id value))))
    (when changed (changed))
    (put-label label)
    (values changed text)))

(define-place-widget text-area (place &key width height mono)
  "Several lines of text to edit; PLACE holds a string. MONO uses the font in
which all characters are as wide. Returns true when the text changes."
  %text-area width height mono)

;;; Colours.

(defun %color-field (label value alpha)
  (let* ((id (make-id label)) (popup-id (make-id :popup id)) (size (field-height)) (width (* 1.6 size)) (new value))
    (multiple-value-bind (x y) (place-item width size)
      (multiple-value-bind (clicked hovered) (interact id x y width size)
        (draw-swatch x y width size value)
        (rl:draw-rectangle x y width size (ink (if hovered :text :border)) :radius (style :radius) :outline 1)
        (draw-keyboard-ring id x y width size)
        (when clicked (toggle-popup popup-id x (+ y size 3))))
      (call-with-popup (lambda ()
                         (let ((*id* popup-id))
                           (multiple-value-bind (changed color) (%color-picker '(:picker) value alpha)
                             (when changed (setf new color)))))
                       popup-id)
      (set-item-rectangle x y width size))
    (put-label label)
    (if (/= new value) (values (changed) new) (values nil value))))

(define-place-widget color-field (place &key alpha)
  "A patch of colour that opens a picker. PLACE holds a colour, #xRRGGBBAA. ALPHA
lets its alpha be changed too."
  %color-field alpha)

(defun draw-swatch (x y width height color)
  (when (< (rl:alpha color) 255)        ; a chequered ground shows through
    (rl:with-clip (x y width height)
      (dotimes (i (ceiling width 6))
        (dotimes (j (ceiling height 6))
          (rl:draw-rectangle (+ x (* 6 i)) (+ y (* 6 j)) 6 6 (if (evenp (+ i j)) #xBBBBBBFF #x888888FF))))))
  (rl:draw-rectangle x y width height color :radius (if (= 255 (rl:alpha color)) (style :radius) 0)))

(defun %color-picker (label value alpha)
  (let* ((id (make-id label)) (size 180.0) (bar 18.0) (new value) (memory (make-id :picked id)))
    ;; Grey has no hue and black no saturation, so what was picked is remembered.
    (destructuring-bind (color hue saturation brightness) (or (remembered memory) (list nil 0.0 0.0 0.0))
      (unless (eql color value)
        (multiple-value-setq (hue saturation brightness) (rl:color-hsv value)))
      (flet ((use (h s v) (setf hue h saturation s brightness v new (rl:hsv h s v (rl:alpha value)))))
        (group ()
          (multiple-value-bind (x y) (place-item size size)
            (multiple-value-bind (clicked hovered held) (interact id x y size size :tab nil :pull t)
              (declare (ignore clicked hovered))
              (when held
                (use hue (rl:clamp (/ (- (rl:mouse-x) x) size) 0.0 1.0) (- 1.0 (rl:clamp (/ (- (rl:mouse-y) y) size) 0.0 1.0)))))
            (let ((pure (rl:hsv hue 1 1)))
              (rl:draw-gradient x y size size rl:+white+ pure pure rl:+white+)
              (rl:draw-gradient x y size size #x00000000 #x00000000 #x000000FF #x000000FF))
            (let ((cx (+ x (* size saturation))) (cy (+ y (* size (- 1 brightness)))))
              (rl:draw-circle cx cy 6 rl:+white+ :outline 2)
              (rl:draw-circle cx cy 7 #x00000090 :outline 1)))
          (same-line)
          (multiple-value-bind (x y) (place-item bar size)
            (multiple-value-bind (clicked hovered held) (interact (make-id :hue id) x y bar size :tab nil :pull t)
              (declare (ignore clicked hovered))
              (when held (use (* 359.9 (rl:clamp (/ (- (rl:mouse-y) y) size) 0.0 1.0)) saturation brightness)))
            (dotimes (i 6)
              (let ((a (rl:hsv (* 60 i) 1 1)) (b (rl:hsv (* 60 (1+ i)) 1 1)) (step (/ size 6)))
                (rl:draw-gradient x (+ y (* i step)) bar step a a b b)))
            (rl:draw-rectangle (- x 2) (+ y (* size (/ hue 360.0)) -2) (+ bar 4) 4 rl:+white+ :radius 2))
          (when alpha
            (let ((a (rl:alpha new)))
              (when (slider nil a 0 255 :width (+ size bar 8) :format "Alpha ~D")
                (setf new (logior (logandc2 new 255) a)))))
          (draw-swatch-item new)
          (same-line)
          (let ((typed (edit-digits new alpha (- (+ size bar 8) (* 1.6 (field-height)) 8))))
            (when typed (setf new typed hue nil))))
        (setf (remembered memory) (if hue (list new hue saturation brightness) nil))))
    (put-label label)
    (if (/= new value) (values (changed) new) (values nil value))))

(defun edit-digits (color alpha width)
  "A field with COLOR in hexadecimal digits, eight of them if ALPHA and else six. Returns the colour that is typed,
once it has all its digits. Until then the field keeps what is typed, though that is no colour."
  (let* ((digits (if alpha 8 6)) (written (format nil "~V,'0X" digits (if alpha color (ash color -8))))
         (typing (eql (ui-keyboard *ui*) (make-id :digits))) (memory (make-id :typed))
         (kept (and typing (remembered memory)))
         (hex (if (and kept (eql color (second kept))) (first kept) written)))
    (unless typing (setf (remembered memory) nil))
    (when (text-field :digits hex :width width) ; a label that is no string is not shown
      (let* ((whole (and (= digits (length hex)) (every (lambda (c) (digit-char-p c 16)) hex)
                         (parse-integer hex :radix 16)))
             (new (cond ((null whole) color) (alpha whole) (t (logior (ash whole 8) (rl:alpha color))))))
        (setf (remembered memory) (list hex new))
        (and whole new)))))

(defun draw-swatch-item (color)
  (let ((size (field-height)))
    (multiple-value-bind (x y) (place-item (* 1.6 size) size)
      (draw-swatch x y (* 1.6 size) size color))))

(define-place-widget color-picker (place &key alpha)
  "A square and a bar to pick a colour from. PLACE holds a colour."
  %color-picker alpha)

;;; Trees.

(defun call-with-tree-node (function label &key id open leaf selected)
  (let* ((id (make-id (or id label))) (memory (make-id :open id)) (was-open (and (not leaf) (remembered memory open)))
         (height (line-height)) (width (f32 (if (measured-p) (+ 26 (width-of label)) (available-width))))
         (arrow (f32 (style :indent))) (max-x (pane-max-x *pane*)))
    (multiple-value-bind (x y) (place-item width height)
      ;; It is as wide as the pane, but needs no more than its label, and what came before needs what it needed.
      (setf (pane-max-x *pane*) (max max-x (+ x (max 26.0 (+ arrow (width-of label))))))
      (multiple-value-bind (toggled) (if leaf nil (interact (make-id :arrow id) x y arrow height :tab nil))
        (multiple-value-bind (clicked hovered)
            (interact id x y width height :keys (unless leaf '(:left :right)) :kind (when (eq selected t) :chosen))
          (when (or toggled (and clicked (not leaf) (null selected))
                    (and hovered (not leaf) (rl:double-clicked-p) selected))
            (setf was-open (not was-open) (remembered memory) was-open))
          (when (and (keyboard-on-p id) (not leaf))
            (when (rl:key-pressed-p :right) (setf was-open t (remembered memory) t))
            (when (rl:key-pressed-p :left) (setf was-open nil (remembered memory) nil)))
          (when (or hovered (eq selected t))
            (rl:draw-rectangle x y width height (ink (if (eq selected t) :selected :hot)) :radius (style :radius)))
          (draw-keyboard-ring id x y width height)
          (unless leaf (draw-arrow x (+ y (/ (- height 16) 2)) 16 (if was-open :down :right) (ink :text-dim)))
          (put-text label (+ x arrow) (+ y (/ (- height (text-height)) 2)) (ink :text))
          (when was-open
            ;; What is asked of the last item afterwards is about the node, not what is in it.
            (let ((ui *ui*) (over (ui-item-hovered *ui*)) (*id* id))
              (call-with-indent function (style :indent))
              (setf (ui-item-id ui) id (ui-item-hovered ui) over)))
          (set-item-rectangle x y width height)
          clicked)))))

(defmacro tree-node ((label &rest options &key id open leaf selected) &body body)
  "A line with an arrow that shows and hides the widgets in BODY, which is run only
while it is open. OPEN is true if it is open at first; the user decides from
there. LEAF leaves the arrow out. Returns true when the label is clicked. For
nodes that can be chosen, SELECTED is T for the chosen one and :NO for others; a
click then chooses, and the arrow opens."
  (declare (ignore id open leaf selected))
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-tree-node #'body ,label ,@options)))

(defun call-with-section (function label &key id open close)
  (let* ((id (make-id (or id label))) (memory (make-id :open id)) (was-open (remembered memory open))
         (height (field-height)) (width (available-width)) (max-x (pane-max-x *pane*)))
    (multiple-value-bind (x y) (place-item width height)
      (when (measured-p) (setf (pane-max-x *pane*) (max max-x (+ x 40.0 (width-of label)))))
      (when (and close (draw-close-button (make-id :close id) (- (+ x width) height) (+ y 3) (- height 6))) (funcall close))
      (multiple-value-bind (clicked hovered held) (interact id x y width height)
        (when clicked (setf was-open (not was-open) (remembered memory) was-open))
        (rl:draw-rectangle x y width height (ink (cond (held :button-active) (hovered :field-hot) (t :header)))
                           :radius (style :radius))
        (draw-keyboard-ring id x y width height)
        (draw-arrow (+ x 4) (+ y (/ (- height 16) 2)) 16 (if was-open :down :right) (ink :text-dim))
        (put-text label (+ x 26) (+ y (style :field-y)) (ink :text))
        (when was-open
          (let ((*id* id)) (funcall function))
          (spacing 2))
        was-open))))

(defmacro section ((label &rest options &key id open) &body body)
  "A heading across the pane that shows and hides the widgets in BODY. OPEN is
true if it is open at first."
  (declare (ignore id open))
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-section #'body ,label ,@options)))
