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
  (fingers '() :type list)              ; of (id x y), the first that came down first
  (keyboard-hidden nil)                 ; the user put the keyboard on the screen away
  ;; What the one finger that is also the mouse does: see FOLLOW-FINGER.
  (press-x 0.0 :type f32) (press-y 0.0 :type f32)
  (held 0.0 :type f32)                  ; for how long it has been down without moving away
  (dragging nil)                        ; it has moved away: :BEGUN in the frame it did
  (pan-x 0.0 :type f32) (pan-y 0.0 :type f32) ; how far it pulls what is under it in this frame
  (speed-x 0.0 :type f32) (speed-y 0.0 :type f32)
  (gamepads '() :type list))            ; of GAMEPAD

(defstruct gamepad
  (id 0 :type integer)
  (down '() :type list) (pressed '() :type list) (released '() :type list)
  (axes '() :type list))                ; a plist

(defvar *input* (make-input) "The input of the window that is open.")
(declaim (type input *input*))

(defun begin-input (input)
  "Forget what was true only for the last frame."
  ;; A finger that has been lifted is nowhere, and points at nothing.
  (when (and (eq (input-pointer input) :touch) (member :left (input-buttons-released input)) (null (input-buttons-down input)))
    (setf (input-mouse-x input) -1.0 (input-mouse-y input) -1.0))
  (setf (input-keys-pressed input) '() (input-keys-repeated input) '() (input-keys-released input) '()
        (input-buttons-pressed input) '() (input-buttons-released input) '()
        (input-text input) "" (input-files input) '() (input-events input) '() (input-keyboard-hidden input) nil
        (input-mouse-dx input) 0.0 (input-mouse-dy input) 0.0
        (input-wheel-x input) 0.0 (input-wheel-y input) 0.0)
  (dolist (pad (input-gamepads input))
    (setf (gamepad-pressed pad) '() (gamepad-released pad) '())))

(defun move-finger (input kind id x y)
  "Change where the finger ID is, by an event of KIND."
  (let ((finger (assoc id (input-fingers input))) (others (remove id (input-fingers input) :key #'first)))
    (ecase kind
      (:finger-down (setf (input-fingers input) (append others (list (list id (f32 x) (f32 y))))))
      (:finger-move (when finger (setf (rest finger) (list (f32 x) (f32 y)))))
      (:finger-up (setf (input-fingers input) others)))))

(defun change-gamepad (input kind id what value)
  "Change the gamepad ID by an event of KIND, about WHAT, a button or an axis."
  (let ((pad (or (find id (input-gamepads input) :key #'gamepad-id)
                 (first (push (make-gamepad :id id) (input-gamepads input))))))
    (ecase kind
      (:gamepad-added)
      (:gamepad-removed (setf (input-gamepads input) (remove pad (input-gamepads input))))
      (:gamepad-down (pushnew what (gamepad-down pad)) (pushnew what (gamepad-pressed pad)))
      (:gamepad-up (setf (gamepad-down pad) (remove what (gamepad-down pad)))
       (pushnew what (gamepad-released pad)))
      (:gamepad-axis (setf (getf (gamepad-axes pad) what) value)))))

(defun apply-event (input event)
  "Change INPUT by EVENT. The events are:
(:key-down key [repeated character modifiers]) (:key-up key) (:text string)
(:mouse-move x y [dx dy pointer]) (:mouse-down button [clicks pointer x y]) (:mouse-up button)
(:wheel x y) (:focus-lost) (:drop-file path)
(:gamepad-added id) (:gamepad-removed id) (:gamepad-down id button)
(:gamepad-up id button) (:gamepad-axis id axis value)
(:finger-down id x y) (:finger-move id x y) (:finger-up id) (:keyboard-hidden) (:background) (:foreground)
The first finger is the mouse too, and has the events of both. (:background) comes on a telephone when another
program gets the screen: save what is not to be lost, since there may be no other chance.
POINTER is :MOUSE, :PEN or :TOUCH. CHARACTER is what is printed on the key, if that is a character, and
MODIFIERS a list of those of :SHIFT :CTRL :ALT :SUPER :ALTGR that are held; the desktop gives both."
  (push event (input-events input))
  (destructuring-bind (kind &optional a b c d e) event
    (case kind
      (:key-down (cond (b (pushnew a (input-keys-repeated input)))
                       (t (pushnew a (input-keys-down input))
                          (pushnew a (input-keys-pressed input)))))
      (:key-up (setf (input-keys-down input) (remove a (input-keys-down input)))
       (pushnew a (input-keys-released input)))
      (:text (setf (input-text input) (concatenate 'string (input-text input) a)))
      (:mouse-move
       ;; The first position is not a movement, nor that of a finger that comes down elsewhere: one that was lifted is at -1, -1.
       (let ((known (not (and (= -1.0 (input-mouse-x input)) (= -1.0 (input-mouse-y input))))))
         (unless (and (eq e :touch) (not known))
           (incf (input-mouse-dx input) (f32 (or c (if known (- a (input-mouse-x input)) 0))))
           (incf (input-mouse-dy input) (f32 (or d (if known (- b (input-mouse-y input)) 0))))))
       (setf (input-mouse-x input) (f32 a) (input-mouse-y input) (f32 b)
             (input-pointer input) (or e :mouse)))
      (:mouse-down (pushnew a (input-buttons-down input))
       (pushnew a (input-buttons-pressed input))
       (setf (input-clicks input) (or b 1)
             (input-pointer input) (or c :mouse))
       ;; A finger that comes down where the last one was does not move there first.
       (when (and (eq c :touch) d e) (setf (input-mouse-x input) (f32 d) (input-mouse-y input) (f32 e))))
      (:mouse-up (setf (input-buttons-down input) (remove a (input-buttons-down input)))
       (pushnew a (input-buttons-released input)))
      (:wheel (incf (input-wheel-x input) (f32 a)) (incf (input-wheel-y input) (f32 b)))
      ((:finger-down :finger-move :finger-up) (move-finger input kind a b c))
      (:keyboard-hidden (setf (input-keyboard-hidden input) t))
      ((:background :foreground) (setf (input-fingers input) '()))
      (:focus-lost                    ; what is released elsewhere is not heard of here
       (setf (input-keys-released input) (union (input-keys-down input) (input-keys-released input))
             (input-keys-down input) '()
             (input-buttons-released input) (union (input-buttons-down input) (input-buttons-released input))
             (input-buttons-down input) '()))
      (:drop-file (setf (input-files input) (append (input-files input) (list a))))
      ((:gamepad-added :gamepad-removed :gamepad-down :gamepad-up :gamepad-axis) (change-gamepad input kind a b c))
      (t (error "~S is not an event. See APPLY-EVENT for those there are." event)))
    input))

;;; A finger that is moved pulls what is under it along, and gives it speed when it
;;; is lifted. What it pulls is for the libraries above to say.

(defconstant +slop+ 8.0 "How far a finger moves, in units of the window, before it is taken to mean it.")

(defun follow-finger (input dt)
  "Work out what the finger that is the mouse does, after the events of a frame that took DT seconds."
  (let ((down (member :left (input-buttons-down input))) (dt (max 0.001 dt)))
    ;; Time passes for a finger that does nothing, and for what it set in motion.
    (when (and (eq (input-pointer input) :touch) (or down (/= 0 (input-speed-x input)) (/= 0 (input-speed-y input))))
      (request-frame))
    (setf (input-pan-x input) 0.0 (input-pan-y input) 0.0)
    (when (eq (input-dragging input) :begun) (setf (input-dragging input) t))
    (cond ((not (eq (input-pointer input) :touch))
           (setf (input-dragging input) nil (input-speed-x input) 0.0 (input-speed-y input) 0.0))
          ((member :left (input-buttons-pressed input))
           (setf (input-press-x input) (input-mouse-x input) (input-press-y input) (input-mouse-y input)
                 (input-held input) 0.0 (input-dragging input) nil
                 (input-speed-x input) 0.0 (input-speed-y input) 0.0))
          (down
           (unless (input-dragging input)
             (if (> (max (abs (- (input-mouse-x input) (input-press-x input)))
                         (abs (- (input-mouse-y input) (input-press-y input))))
                    +slop+)
                 (setf (input-dragging input) :begun)
                 (incf (input-held input) dt)))
           (when (input-dragging input)
             (setf (input-pan-x input) (input-mouse-dx input) (input-pan-y input) (input-mouse-dy input)
                   ;; On average over the last few frames, since single ones are uneven.
                   (input-speed-x input) (lerp (input-speed-x input) (/ (input-mouse-dx input) dt) 0.35)
                   (input-speed-y input) (lerp (input-speed-y input) (/ (input-mouse-dy input) dt) 0.35))))
          (t
           (setf (input-dragging input) nil)
           ;; How far it gets while it slows down, so that a long frame takes it no farther than many short ones.
           (let* ((slower (exp (* -3.0 dt))) (far (/ (- 1.0 slower) 3.0))
                  (speed (max (abs (input-speed-x input)) (abs (input-speed-y input)))))
             (cond ((< speed 25.0) (setf (input-speed-x input) 0.0 (input-speed-y input) 0.0))
                   (t (setf (input-pan-x input) (* far (input-speed-x input)) (input-pan-y input) (* far (input-speed-y input))
                            (input-speed-x input) (* slower (input-speed-x input))
                            (input-speed-y input) (* slower (input-speed-y input))))))))))

(defun finger-pan ()
  "How far a finger pulls what is under it to the right and down in this frame, also for a while after it was
lifted; true if it is still down; and in the frame in which it begins, :X or :Y, the way it goes most. As values."
  (let ((input *input*))
    (values (input-pan-x input) (input-pan-y input) (and (input-dragging input) t)
            (when (eq (input-dragging input) :begun)
              (if (> (abs (- (input-mouse-x input) (input-press-x input))) (abs (- (input-mouse-y input) (input-press-y input))))
                  :x :y)))))

(defun finger-held ()
  "For how many seconds a finger has been down in the same place, or was before it moved away; nil for a mouse."
  (when (and (eq (input-pointer *input*) :touch) (input-buttons-down *input*)) (input-held *input*)))

(defun keyboard-hidden-p () (input-keyboard-hidden *input*))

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

(defun fingers ()
  "The fingers on the screen, the one that came down first first: a list of (id x y). The id is a finger's as long
as it is down. For a game with buttons on the screen, of which two can be held at once; what needs only one finger can
use the mouse, which the first finger is too."
  (input-fingers *input*))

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
