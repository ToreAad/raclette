(in-package #:raclette)

;;; What the keyboard, mouse and gamepads are doing. A window hands over what
;;; has happened as events, plain lists such as (:key-down :a) and
;;; (:mouse-move 10 20), and an INPUT keeps the state they add up to. Tests
;;; write the same lists by hand.

(defstruct (input (:copier nil))
  (keys-down '() :type list) (keys-pressed '() :type list)
  (keys-repeated '() :type list) (keys-released '() :type list)
  (buttons-down '() :type list) (buttons-pressed '() :type list) (buttons-released '() :type list)
  (clicks 1 :type fixnum)               ; 2 when the last press was a double click
  (text "" :type string)
  (mouse-x -1.0 :type f32) (mouse-y -1.0 :type f32)
  (mouse-dx 0.0 :type f32) (mouse-dy 0.0 :type f32)
  (wheel-x 0.0 :type f32) (wheel-y 0.0 :type f32)
  (files '() :type list)
  (pointer :mouse :type symbol)         ; what moves the mouse: :mouse, :pen or :touch
  (events '() :type list)               ; those of this frame, the last one first
  (gamepads '() :type list))            ; of GAMEPAD

(defstruct gamepad
  (id 0 :type integer)
  (down '() :type list) (pressed '() :type list) (released '() :type list)
  (axes '() :type list))                ; a plist

(defvar *input* (make-input) "The input of the window that is open.")
(declaim (type input *input*))

(defun begin-input (input)
  "Forget what was true only for the last frame."
  (setf (input-keys-pressed input) '() (input-keys-repeated input) '() (input-keys-released input) '()
        (input-buttons-pressed input) '() (input-buttons-released input) '()
        (input-text input) "" (input-files input) '() (input-events input) '()
        (input-mouse-dx input) 0.0 (input-mouse-dy input) 0.0
        (input-wheel-x input) 0.0 (input-wheel-y input) 0.0)
  (dolist (pad (input-gamepads input))
    (setf (gamepad-pressed pad) '() (gamepad-released pad) '())))

(defun apply-event (input event)
  "Change INPUT by EVENT. The events are:
(:key-down key [repeated character modifiers]) (:key-up key) (:text string)
(:mouse-move x y [dx dy pointer]) (:mouse-down button [clicks pointer]) (:mouse-up button)
(:wheel x y) (:focus-lost) (:drop-file path)
(:gamepad-added id) (:gamepad-removed id) (:gamepad-down id button)
(:gamepad-up id button) (:gamepad-axis id axis value)
POINTER is :MOUSE, :PEN or :TOUCH. CHARACTER is what is printed on the key, if that is a character, and
MODIFIERS a list of those of :SHIFT :CTRL :ALT :SUPER :ALTGR that are held; the desktop gives both."
  (push event (input-events input))
  (destructuring-bind (kind &optional a b c d e) event
    (flet ((pad () (or (find a (input-gamepads input) :key #'gamepad-id)
                       (first (push (make-gamepad :id a) (input-gamepads input))))))
      (case kind
        (:key-down (cond (b (pushnew a (input-keys-repeated input)))
                         (t (pushnew a (input-keys-down input))
                            (pushnew a (input-keys-pressed input)))))
        (:key-up (setf (input-keys-down input) (remove a (input-keys-down input)))
         (pushnew a (input-keys-released input)))
        (:text (setf (input-text input) (concatenate 'string (input-text input) a)))
        (:mouse-move
         ;; The first position is not a movement.
         (let ((known (>= (input-mouse-x input) 0)))
           (incf (input-mouse-dx input) (f32 (or c (if known (- a (input-mouse-x input)) 0))))
           (incf (input-mouse-dy input) (f32 (or d (if known (- b (input-mouse-y input)) 0)))))
         (setf (input-mouse-x input) (f32 a) (input-mouse-y input) (f32 b)
               (input-pointer input) (or e :mouse)))
        (:mouse-down (pushnew a (input-buttons-down input))
         (pushnew a (input-buttons-pressed input))
         (setf (input-clicks input) (or b 1)
               (input-pointer input) (or c :mouse)))
        (:mouse-up (setf (input-buttons-down input) (remove a (input-buttons-down input)))
         (pushnew a (input-buttons-released input)))
        (:wheel (incf (input-wheel-x input) (f32 a)) (incf (input-wheel-y input) (f32 b)))
        (:focus-lost                    ; what is released elsewhere is not heard of here
         (setf (input-keys-released input) (union (input-keys-down input) (input-keys-released input))
               (input-keys-down input) '()
               (input-buttons-released input) (union (input-buttons-down input) (input-buttons-released input))
               (input-buttons-down input) '()))
        (:drop-file (setf (input-files input) (append (input-files input) (list a))))
        (:gamepad-added (pad))
        (:gamepad-removed (setf (input-gamepads input) (remove a (input-gamepads input) :key #'gamepad-id)))
        (:gamepad-down (pushnew b (gamepad-down (pad))) (pushnew b (gamepad-pressed (pad))))
        (:gamepad-up (setf (gamepad-down (pad)) (remove b (gamepad-down (pad))))
         (pushnew b (gamepad-released (pad))))
        (:gamepad-axis (setf (getf (gamepad-axes (pad)) b) c))
        (t (error "~S is not an event. See APPLY-EVENT for those there are." event))))
    input))

;;; What programs ask.

(defun events ()
  "What happened since the last frame, in the order it happened: a list of lists such as (:key-down :a),
(:key-down :a t) when the key repeats, (:text \"a\") and (:mouse-down :left). An editor needs this, where a key
and the letters typed before and after it may come in one frame. docs/testing.md lists the events."
  (reverse (input-events *input*)))

(defun pointer-kind ()
  "What last moved or pressed the mouse: :MOUSE, :PEN or :TOUCH. A finger needs larger things to press, and
does not hover."
  (input-pointer *input*))

(defun key-in-p (key keys)
  "True if KEY is one of KEYS. :SHIFT, :CTRL, :ALT and :SUPER are either of two."
  (case key
    (:shift (or (member :left-shift keys) (member :right-shift keys)))
    (:ctrl (or (member :left-ctrl keys) (member :right-ctrl keys)))
    (:alt (or (member :left-alt keys) (member :right-alt keys)))
    (:super (or (member :left-super keys) (member :right-super keys)))
    (t (member key keys))))

(defun key-down-p (key)
  "True while KEY is held. A key is a keyword: :A, :Ø, :5, :SPACE, :LEFT, :F1, :SHIFT."
  (and (key-in-p key (input-keys-down *input*)) t))

(defun key-pressed-p (key &key repeat)
  "True in the frame in which KEY goes down, and with REPEAT, also each time it
repeats while held."
  (and (or (key-in-p key (input-keys-pressed *input*))
           (and repeat (key-in-p key (input-keys-repeated *input*))))
       t))

(defun keys-pressed ()
  "All the keys that went down in this frame."
  (input-keys-pressed *input*))

(defun key-released-p (key)
  "True in the frame in which KEY comes up."
  (and (key-in-p key (input-keys-released *input*)) t))

(defun typed-text ()
  "The text typed since the last frame, as the keyboard layout has it."
  (input-text *input*))

(defun mouse-x () "How far from the left of the window the mouse is." (input-mouse-x *input*))
(defun mouse-y () "How far from the top of the window the mouse is." (input-mouse-y *input*))
(defun mouse-dx () "How far to the right the mouse moved since the last frame." (input-mouse-dx *input*))
(defun mouse-dy () "How far down the mouse moved since the last frame." (input-mouse-dy *input*))

(defun mouse-wheel ()
  "How far the wheel turned since the last frame: away from the user and to the
right, as values."
  (values (input-wheel-y *input*) (input-wheel-x *input*)))

(defun mouse-down-p (&optional (button :left))
  "True while BUTTON is held: :LEFT, :RIGHT, :MIDDLE, :BACK or :FORWARD."
  (and (member button (input-buttons-down *input*)) t))

(defun mouse-pressed-p (&optional (button :left))
  "True in the frame in which BUTTON goes down."
  (and (member button (input-buttons-pressed *input*)) t))

(defun mouse-released-p (&optional (button :left))
  "True in the frame in which BUTTON comes up."
  (and (member button (input-buttons-released *input*)) t))

(defun double-clicked-p (&optional (button :left))
  "True in the frame in which BUTTON goes down for the second time in a double click."
  (and (mouse-pressed-p button) (evenp (input-clicks *input*))))

(defun dropped-files ()
  "The paths of files dropped on the window since the last frame."
  (input-files *input*))

(defun gamepads ()
  "The numbers of the gamepads that are connected."
  (mapcar #'gamepad-id (input-gamepads *input*)))

(defun find-gamepad (id)
  (if id (find id (input-gamepads *input*) :key #'gamepad-id) (first (input-gamepads *input*))))

(defun gamepad-down-p (button &optional id)
  "True while BUTTON is held on the gamepad ID, or on the first one. Buttons are
:SOUTH :EAST :WEST :NORTH :BACK :GUIDE :START :LEFT-STICK :RIGHT-STICK
:LEFT-SHOULDER :RIGHT-SHOULDER :UP :DOWN :LEFT :RIGHT."
  (let ((pad (find-gamepad id))) (and pad (member button (gamepad-down pad)) t)))

(defun gamepad-pressed-p (button &optional id)
  "True in the frame in which BUTTON goes down on the gamepad ID, or the first one."
  (let ((pad (find-gamepad id))) (and pad (member button (gamepad-pressed pad)) t)))

(defun gamepad-axis (axis &optional id)
  "Where AXIS is, -1 to 1, on the gamepad ID, or the first one; 0 without one.
Axes are :LEFT-X :LEFT-Y :RIGHT-X :RIGHT-Y :LEFT-TRIGGER :RIGHT-TRIGGER."
  (let ((pad (find-gamepad id))) (if pad (getf (gamepad-axes pad) axis 0.0) 0.0)))
