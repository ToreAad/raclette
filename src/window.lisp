(in-package #:raclette)

;;; A window, and the loop that draws it. Where the window is, on a desktop or
;;; only in memory, is up to its backend.

(defgeneric backend-events (backend seconds)
  (:documentation "The events since the last call, waiting up to SECONDS for the first."))
(defgeneric backend-draw (backend draw-list width height)
  (:documentation "Draw DRAW-LIST where BACKEND-SHOW will show it from."))
(defgeneric backend-show (backend)
  (:documentation "Show what was drawn."))
(defgeneric backend-read (backend canvas)
  (:documentation "An image of what is on CANVAS, or if nil, in the window."))
(defgeneric backend-set (backend what value)
  (:documentation "Change WHAT: :TITLE, :CURSOR, :FULLSCREEN, :CLIPBOARD, :MOUSE-CAPTURED, or :TEXT, as
EXPECT-TEXT has it."))
(defgeneric backend-clipboard (backend)
  (:documentation "The text on the clipboard."))
(defgeneric backend-share-file (backend path type title)
  (:documentation "As SHARE-FILE has it. True if BACKEND can.")
  (:method (backend path type title) (declare (ignore backend path type title)) nil))
(defgeneric backend-choose-file (backend)
  (:documentation "As CHOOSE-FILE has it. True if BACKEND can.")
  (:method (backend) (declare (ignore backend)) nil))
(defgeneric backend-sound-queued (backend)
  (:documentation "How many pairs of samples wait to be heard, or nil if there is no sound device."))
(defgeneric backend-queue-sound (backend samples)
  (:documentation "Play SAMPLES after those that wait."))
(defgeneric backend-rest (backend seconds)
  (:documentation "Let SECONDS pass before the next frame. True, or nil if BACKEND cannot wait and
has to be asked again later.")
  (:method (backend seconds) (sleep seconds) t))
(defgeneric backend-loop (backend step finish)
  (:documentation "Call STEP, which draws a frame, again and again until it returns nil, and then
FINISH. A backend that is itself called for each frame, as a web page is, keeps the two for later
and returns at once.")
  (:method (backend step finish)
    (unwind-protect (loop while (funcall step))
      (funcall finish))))
(defgeneric backend-close (backend)
  (:documentation "Let go of everything the backend holds."))

(defstruct (window (:conc-name win-) (:copier nil))
  (backend nil)
  (title "" :type string)
  (width 0 :type real) (height 0 :type real) (density 1.0 :type f32)
  (input (make-input) :type input)
  (draw-list (make-draw-list) :type draw-list)
  (atlas (make-atlas) :type atlas)
  (kept '() :type list)                 ; its values of the variables in *KEPT*
  (closing nil) (focused t)
  (cursor :default) (next-cursor :default)
  (text nil) (next-text nil)            ; where text is typed: see EXPECT-TEXT
  (back nil)                            ; EXPECT-BACK was called in this frame, or the last
  (fullscreen nil) (mouse-captured nil)
  (frames 0 :type fixnum)
  (time 0d0 :type double-float)         ; seconds since it opened
  (dt 0.0 :type f32)
  (dts (make-f32-vector 60) :type f32-vector)
  (screenshots '() :type list)
  (wanted 0 :type fixnum)               ; frames still to draw though nothing happens
  (unchanged nil)                       ; KEEP-PICTURE was called in this frame
  (posted '() :type list)               ; events from POST-EVENT, the last one first
  (own-loop nil)                        ; opened by OPEN-WINDOW, not RUN
  (fps nil) (idle nil)                  ; as given to RUN
  (stepped (now) :type double-float)    ; when the last frame began
  (shown (now) :type double-float))     ; when it was last shown, if it is from OPEN-WINDOW

(defvar *window* nil "The window that is open, or nil.")
(defvar *drawing* nil "The window that a frame is being drawn of, or nil.")

(defvar *open* nil "The window that is open on the desktop, or nil; there can be one at a time.")

(defun the-window ()
  (or *window* (error "There is no window. This works only in a frame: see RACLETTE:RUN.")))

(defun window-width (&optional (window (the-window))) "The width of the window." (win-width window))
(defun window-height (&optional (window (the-window))) "The height of the window." (win-height window))
(defun window-density (&optional (window (the-window)))
  "How many pixels of the screen there are to a unit of the window: 2 on many laptops."
  (win-density window))
(defun window-focused-p () "True while the keyboard goes to the window." (win-focused (the-window)))

(defun window-title (&optional (window (the-window))) "The title of the window. Setf-able." (win-title window))
(defun (setf window-title) (title &optional (window (the-window)))
  (unless (string= title (win-title window))
    (backend-set (win-backend window) :title title))
  (setf (win-title window) title))

(defun fullscreen-p (&optional (window (the-window)))
  "True while the window fills the screen. Setf-able."
  (win-fullscreen window))
(defun (setf fullscreen-p) (value &optional (window (the-window)))
  (backend-set (win-backend window) :fullscreen value)
  (setf (win-fullscreen window) value))

(defun resize-window (width height &optional (window (the-window)))
  "Ask for the window to be WIDTH by HEIGHT. Its size changes when the desktop has done so."
  (backend-set (win-backend window) :size (list width height))
  nil)

(defun mouse-captured-p ()
  "True while the mouse is hidden and kept in the window, so that MOUSE-DX and
MOUSE-DY go on without end, as for looking around in a game. Setf-able."
  (win-mouse-captured (the-window)))
(defun (setf mouse-captured-p) (value)
  (unless (eq value (mouse-captured-p))
    (backend-set (win-backend (the-window)) :mouse-captured value))
  (setf (win-mouse-captured (the-window)) value))

(defun set-cursor (cursor &optional (window (the-window)))
  "Show the mouse as CURSOR for this frame: :DEFAULT :TEXT :WAIT :CROSSHAIR
:POINTER :MOVE :NOT-ALLOWED :RESIZE-X :RESIZE-Y :RESIZE-NWSE :RESIZE-NESW or :NONE.
In a window from OPEN-WINDOW, it stays so until this is called again."
  (setf (win-next-cursor window) cursor))

(defun expect-text (x y width height &optional (kind :text))
  "Say that in this frame text can be typed, and shown in the rectangle. On a telephone the keyboard is on the
screen as long as this is called in each frame, and what is in the rectangle is kept in view above it; a desktop
has a keyboard already. KIND is :TEXT, :LINES for more than one line, :NUMBER or :PASSWORD. The fields of raclette.ui
do this themselves."
  (setf (win-next-text (the-window)) (list (round x) (round y) (round width) (round height) kind))
  nil)

(defun expect-back ()
  "Say that Escape has something to do in this frame, such as to close a menu. The back button of a telephone is
then Escape in the next frame. Otherwise it closes the window. raclette.ui does this itself."
  (setf (win-back (the-window)) t)
  nil)

(defun share-file (path &key (type "application/octet-stream") (title "") (window (the-window)))
  "Let the user send a copy of the file at PATH to another program, such as one for mail or for files kept on the
net, with TITLE over the choice of them. TYPE is what the file holds, as a MIME type. True on Android; elsewhere nothing
happens, and it returns nil."
  (backend-share-file (win-backend window) path type title))

(defun choose-file (&optional (window (the-window)))
  "Let the user choose a file from what Android has, which may be on the net. A copy of it with the same name comes
as if it was dropped on the window, in DROPPED-FILES and as an event, when it has been fetched. There is no file at that
path if it could not be read, and it is gone when the next one is chosen. True on Android; elsewhere nothing
happens, and it returns nil."
  (backend-choose-file (win-backend window)))

(defun clipboard (&optional (window (the-window)))
  "The text on the clipboard. Setf-able."
  (backend-clipboard (win-backend window)))
(defun (setf clipboard) (text &optional (window (the-window)))
  (backend-set (win-backend window) :clipboard text)
  text)

(defun elapsed-time () "Seconds since the window opened, a double float." (win-time (the-window)))
(defun frame-time () "Seconds since the last frame." (win-dt (the-window)))
(defun frame-count () "How many frames were drawn before this one." (win-frames (the-window)))

(defun fps ()
  "Frames drawn a second, on average over the last 60."
  ;; Each frame that was drawn has left how long it took.
  (let* ((times (win-dts (the-window))) (sum (reduce #'+ times)))
    (if (plusp sum) (round (count-if #'plusp times) sum) 0)))

(defun close-window (&optional (window (the-window)))
  "Close the window after this frame; or at once, if it is from OPEN-WINDOW."
  (setf (win-closing window) t)
  (when (shiftf (win-own-loop window) nil)
    (unwind-protect (backend-close (win-backend window))
      (forget-open-window)))
  nil)

(defun keep-picture ()
  "Show the last picture for one frame more: what this frame draws is not seen. For a program that finds
that it has nothing new to show, which spares the graphics card, and in a web page most of the work."
  (setf (win-unchanged (the-window)) t)
  nil)

(defun request-frame (&optional (count 1))
  "Draw COUNT more frames though nothing happens: for a window run with :IDLE. Another thread,
which has something new to show, asks the window on the desktop."
  (let ((window (or *window* *open*)))
    (when window (setf (win-wanted window) (max count (win-wanted window)))))
  nil)

(defconstant +wheel-step+ 60.0 "How far a notch of the mouse wheel scrolls.")

(defun glide (at goal)
  "Where something at AT is in this frame on its way to GOAL: it sets out
quickly and slows down as it nears, and is at GOAL itself once it is close.
Until then another frame is asked for."
  (let ((next (+ at (* (- goal at) (min 1.0 (* 22.0 (frame-time)))))))
    (cond ((< (abs (- goal next)) 0.7) goal)
          (t (request-frame) next))))

(defun save-screenshot (path)
  "Write what the window shows after this frame to the PNG file PATH."
  (push path (win-screenshots (the-window)))
  nil)

(defun canvas-image (canvas)
  "A new image of what was on CANVAS when the last frame was shown. This is how to
read a canvas while a window is open: see MAKE-CANVAS."
  (backend-read (win-backend (the-window)) canvas))

;;; What is kept from one frame to the next belongs to a window. Its input,
;;; draw list and atlas are in the window itself. The libraries above keep
;;; more, as raclette.ui keeps where its panes are, in variables of their own,
;;; which they name with KEEP-BY-WINDOW. A window in memory has its own values
;;; of those, so a test neither sees what another left behind nor disturbs a
;;; window that is open. The one window on the desktop uses the values the
;;; variables have everywhere, so that a program can get things ready before
;;; it opens the window, and a REPL can look at them while it is open.

(defvar *kept* '()
  "The variables that a window in memory has values of its own of, each with the function that makes one.")

(defun keep-by-window (variable make)
  "Give each window in memory its own value of VARIABLE, a symbol, made by the function MAKE of no arguments."
  (setf *kept* (acons variable make (remove variable *kept* :key #'car)))
  variable)

(defun call-with-kept (function window)
  "Call FUNCTION with the variables of *KEPT* as WINDOW has them."
  (if (or (eq window *open*) (eq window *drawing*)) ; a frame inside a frame has them already
      (funcall function)
      (let ((variables (mapcar #'car *kept*)))
        (progv variables (loop for (variable . make) in *kept*
                               for kept = (assoc variable (win-kept window))
                               collect (if kept (cdr kept) (funcall make)))
          ;; The frame may have put a new value in a variable.
          (unwind-protect (funcall function)
            (setf (win-kept window) (loop for variable in variables
                                          collect (cons variable (symbol-value variable)))))))))

;;; Work handed over from other threads, such as a REPL, to the window on the
;;; desktop.

(defvar *jobs* '())
(defvar *jobs-lock* (bt:make-lock "raclette jobs"))

(defun call-in-window (function)
  "Have FUNCTION called in the thread of the window on the desktop, at the beginning
of its next frame. Use it from a REPL to change what the frames also change. An error
in FUNCTION can be put right as one in a frame can."
  (bt:with-lock-held (*jobs-lock*)
    (setf *jobs* (append *jobs* (list function))))
  nil)

(defun do-jobs ()
  "Do the work that other threads handed over, a piece at a time, so that an error in one loses none of the rest."
  (loop for job = (and *jobs* (bt:with-lock-held (*jobs-lock*) (pop *jobs*)))
        while job do (funcall job)))

(defun forget-open-window ()
  "No window is open on the desktop any more: nothing plays, and no work waits for it."
  (bt:with-lock-held (*voices-lock*) (setf *voices* '()))
  (bt:with-lock-held (*jobs-lock*) (setf *jobs* '()))
  (setf *open* nil))

;;; A window in memory plays its sounds to nobody, and no other window hears them.
(keep-by-window '*voices* (constantly '()))

(defun window-voices (window)
  "The voices that play in WINDOW, for one who is not in a frame of it."
  (if (eq window *open*) *voices* (cdr (assoc '*voices* (win-kept window)))))

;;; One frame.

(defun take-events (window events)
  (begin-input (win-input window))
  (dolist (event events)
    (case (first event)
      (:close (setf (win-closing window) t))
      (:back (cond ((win-back window)
                    (apply-event (win-input window) '(:key-down :escape))
                    (apply-event (win-input window) '(:key-up :escape)))
                   (t (setf (win-closing window) t))))
      (:resize (destructuring-bind (width height density) (rest event)
                 (setf (win-width window) width (win-height window) height
                       (win-density window) (f32 density))))
      (:focus (setf (win-focused window) t))
      ;; The one has only to be drawn again, as it will be; the other is for who plays sound himself.
      ((:exposed :sound-device-added))
      (t (when (eq (first event) :focus-lost) (setf (win-focused window) nil))
         (apply-event (win-input window) event)))))

(defun pump-sound (window)
  "Keep a little sound waiting to be heard."
  (when *voices*
    (let ((queued (backend-sound-queued (win-backend window))))
      (if queued
          (let ((missing (- (round (* +sample-rate+ (max *sound-ahead* (* 2 (min 0.1 (win-dt window)))))) queued)))
            (when (plusp missing)
              (backend-queue-sound (win-backend window) (mix-sound missing))))
          ;; Nobody hears it, but it still ends.
          (mix-sound (round (* +sample-rate+ (min 0.5 (win-dt window)))))))))

(defun begin-drawing (window)
  "Forget what has been drawn in WINDOW, a window from OPEN-WINDOW or MAKE-OFFSCREEN-WINDOW, to draw it anew.
Begin with CLEAR: what was there before may be gone, or not."
  (let ((atlas (win-atlas window)))
    (when (atlas-full atlas) (empty-atlas atlas) (touch (atlas-image atlas))))
  (reset-draw-list (win-draw-list window) (win-density window))
  nil)

(defun finish-drawing (window)
  "Have the backend of WINDOW draw what is in its draw list."
  (unless (eq (win-cursor window) (win-next-cursor window))
    (backend-set (win-backend window) :cursor (win-next-cursor window))
    (setf (win-cursor window) (win-next-cursor window)))
  (unless (equal (win-text window) (win-next-text window))
    (backend-set (win-backend window) :text (win-next-text window))
    (setf (win-text window) (win-next-text window)))
  (backend-draw (win-backend window) (win-draw-list window) (win-width window) (win-height window)))

(defun draw-frame (window function)
  "Call FUNCTION and draw what it asks for. The work of other threads is done first, here, where an error
in it can be put right as one in FUNCTION can."
  (begin-drawing window)
  (setf (win-next-cursor window) :default (win-next-text window) nil (win-back window) nil (win-unchanged window) nil)
  (when (eq window *open*) (do-jobs))
  (funcall function)
  (unless (win-unchanged window) (finish-drawing window)))

(defun draw-frame-or-not (window function)
  "Draw a frame of WINDOW with FUNCTION; true if it was drawn. An error in
FUNCTION can be put right while the window waits."
  (loop
    (restart-case (return (progn (draw-frame window function) t))
      ;; The time it took to put right is not time that the next frame is to make up for.
      (retry-frame ()
        :report "Draw the frame again, with the definitions there are now."
        (setf (win-stepped window) (now)))
      (skip-frame ()
        :report "Give up on this frame and go on with the next."
        (setf (win-stepped window) (now))
        (return nil))
      (close-window ()
        :report "Close the window."
        (setf (win-closing window) t)
        (return nil)))))

(defun take-screenshots (window)
  "Write the pictures that SAVE-SCREENSHOT asked for. This is before the picture is shown: afterwards it may be gone."
  (loop for path = (pop (win-screenshots window))
        while path
        do (with-simple-restart (continue "Go on without the picture ~A." path)
             (save-image (backend-read (win-backend window) nil) path))))

(defun new-events (window seconds)
  "What happened to WINDOW since the last call, waiting up to SECONDS for something."
  (let ((posted (reverse (bt:with-lock-held (*jobs-lock*) (shiftf (win-posted window) '())))))
    (append posted (backend-events (win-backend window) (if posted 0.0 seconds)))))

(defun post-event (window event)
  "Have EVENT happen to WINDOW, as if the user did it. An event is a list such as (:key-down :a) or
(:close): docs/testing.md lists them. For tests and demonstrations."
  (bt:with-lock-held (*jobs-lock*) (push event (win-posted window))) ; a REPL may do this while the window takes them
  nil)

(defun step-window (window function events dt &optional (passed dt))
  "Take EVENTS, let DT seconds pass, and draw one frame of WINDOW with FUNCTION.
An error in FUNCTION can be put right while the window waits: the restarts are
RETRY-FRAME, SKIP-FRAME and CLOSE-WINDOW. PASSED is how much later it is, if that is not DT."
  (let ((*window* window) (*input* (win-input window)) (*draw-list* (win-draw-list window))
        (*atlas* (win-atlas window)))
    (flet ((draw ()
             (take-events window events)
             (follow-finger (win-input window) (f32 dt))
             (setf (win-dt window) (f32 dt)
                   (aref (win-dts window) (mod (win-frames window) 60)) (f32 dt))
             (incf (win-time window) passed)
             (when (let ((*drawing* window)) (draw-frame-or-not window function))
               (cond ((win-unchanged window)
                      ;; Showing a picture is what waits for the screen, and now there is none to show.
                      (backend-rest (win-backend window) 0.008))
                     (t (take-screenshots window)
                        (backend-show (win-backend window)))))
             (pump-sound window)
             (incf (win-frames window))))
      (call-with-kept #'draw window))
    window))

;;; Windows on the desktop.

(defun now ()
  (/ (float (get-internal-real-time) 1d0) internal-time-units-per-second))

(defun frame-stepper (window function fps idle)
  "A function that draws the next frame of WINDOW with FUNCTION, if it is time for one, and returns
true until the window closes. FPS and IDLE are as for RUN."
  (setf (win-fps window) fps (win-idle window) idle (win-stepped window) (now))
  (let ((settling 3))                   ; frames drawn after something happened
    (lambda ()
      (let ((missing (if fps (- (/ 1d0 fps) (- (now) (win-stepped window))) 0)))
        (when (or (<= missing 0) (backend-rest (win-backend window) missing))
          (let* ((quiet (and idle (<= settling 0) (<= (win-wanted window) 0) (null *jobs*)
                             (every #'voice-paused (window-voices window))))
                 (events (new-events window (if quiet 0.1 0.0))))
            (when events (setf settling 3))
            (when (or (not quiet) events (plusp (win-wanted window)) *jobs*)
              ;; While another program had the screen, no time went by for this one. After a wait a frame is
              ;; no longer than others, so that nothing jumps, but the clock shows how long the wait was.
              (let* ((time (now)) (dt (- time (shiftf (win-stepped window) time))) (away (find :foreground events :key #'first)))
                ;; A frame that was asked for is this one, and what this one asks for is the next.
                (when (plusp (win-wanted window)) (decf (win-wanted window)))
                (step-window window function events (if (or quiet away) (/ 60d0) dt) (if away (/ 60d0) dt)))
              (decf settling)))))
      (not (win-closing window)))))

(defun run (function &key (title "raclette") (width 800) (height 450) (resizable t) fps (vsync t) idle
                       (samples 4))
  "Open a window and call FUNCTION, of no arguments, for each frame, until the
window is closed. FUNCTION draws the whole window every time. Give the name of a
function, as in (run 'frame), and it can be redefined while the window is open.

TITLE, WIDTH, HEIGHT and RESIZABLE are about the window. FPS limits the frames
drawn a second; with VSYNC the screen does. IDLE, for tools more than for games,
draws only when something happens or REQUEST-FRAME was called. SAMPLES smooths
edges in space.

RUN returns when the window closes, as it also does when the system asks the
program to stop; in a web page it returns at once, and the
page draws the frames. On macOS it must be called in the first
thread of the process; START calls it in a new one."
  (when *open* (error "A window is open already. Close it first, or redefine the function it calls."))
  (let* ((window (make-window :title title))
         (*window* window))
    (setf *open* window)
    (unwind-protect
         (setf (win-backend window)
               (open-desktop title width height :resizable resizable :vsync vsync :samples samples))
      (unless (win-backend window) (setf *open* nil)))
    (backend-loop (win-backend window) (frame-stepper window function fps idle)
                  (lambda ()
                    (unwind-protect (backend-close (win-backend window))
                      (forget-open-window)))))
  nil)

(defun frames-until (function)
  "Draw frames with FUNCTION until it returns true, and return that; or nil if the window closes first.
This is for waiting inside a frame, as for the answer to a question or in a debugger: the frame that
calls it stops there, the window lives on, and then the frame goes on with what it had drawn. Call it
outside WITH-UI if FUNCTION uses that. It does not work in a web page, where a frame has to end before
anything can happen."
  (let ((window (or *drawing* (error "FRAMES-UNTIL works only in a frame."))) (result nil))
    #+emscripten (error "A web page cannot wait inside a frame of ~S." window)
    ;; The frame around this has drawn with places in its atlas, which a frame inside would empty when it is
    ;; full. So the frames inside have an atlas of their own too, and what the frame around asked for waits.
    (let ((list (win-draw-list window)) (atlas (win-atlas window))
          (cursor (win-next-cursor window)) (text (win-next-text window)) (back (win-back window))
          (unchanged (win-unchanged window)) (screenshots (shiftf (win-screenshots window) '()))
          (step (frame-stepper window (lambda () (setf result (funcall function))) (win-fps window) (win-idle window))))
      (setf (win-draw-list window) (make-draw-list) (win-atlas window) (make-atlas))
      (unwind-protect (loop while (and (funcall step) (not result)))
        (setf (win-draw-list window) list (win-atlas window) atlas
              (win-next-cursor window) cursor (win-next-text window) text (win-back window) back
              (win-unchanged window) unchanged (win-screenshots window) (append screenshots (win-screenshots window)))
        ;; The key that ended the waiting is not for the frame around it.
        (begin-input (win-input window)))
      result)))

(defmacro with-window ((&rest options &key &allow-other-keys) &body body)
  "Open a window and run BODY for each frame. OPTIONS are those of RUN. Good for
trying something out; RUN with the name of a function lets it be redefined."
  `(run (lambda () ,@body) ,@options))

(defun start (function &rest options)
  "Call RUN in a new thread, so that the REPL stays free, and return the thread."
  #+darwin
  (error "macOS lets only the first thread of a process open windows. Use dev.lisp, or call RUN there.")
  (when *open* (error "A window is open already."))
  (bt:make-thread (lambda () (apply #'run function options)) :name "raclette window"))

;;; Windows in memory.

(defstruct (offscreen (:copier nil))
  "The backend of a window that is only an image."
  (image nil :type image)
  (clipboard "" :type string)
  (settings '() :type list))            ; what BACKEND-SET was told

(defmethod backend-events ((backend offscreen) seconds) (declare (ignore seconds)) '())
(defmethod backend-draw ((backend offscreen) draw-list width height)
  (declare (ignore width height))
  (render-software draw-list (offscreen-image backend)))
(defmethod backend-show ((backend offscreen)) nil)
(defmethod backend-read ((backend offscreen) canvas) (copy-image (or canvas (offscreen-image backend))))
(defmethod backend-set ((backend offscreen) what value)
  (when (eq what :clipboard) (setf (offscreen-clipboard backend) value))
  (setf (getf (offscreen-settings backend) what) value))
(defmethod backend-clipboard ((backend offscreen)) (offscreen-clipboard backend))
(defmethod backend-sound-queued ((backend offscreen)) nil)
(defmethod backend-queue-sound ((backend offscreen) samples) (declare (ignore samples)) nil)
(defmethod backend-close ((backend offscreen)) nil)

(defun make-offscreen-window (width height &key (density 1))
  "A window that is only an image in memory, drawn without a graphics card. Use
FRAME to draw in it. What raclette.ui and raclette.layout remember, they
remember for each such window apart."
  (make-window :width width :height height :density (f32 density) :title "offscreen"
               :backend (make-offscreen :image (make-image (round (* width density)) (round (* height density))
                                                           :color +black+))))

(defun frame (window function &rest events)
  "Draw a frame of the offscreen WINDOW with FUNCTION, after EVENTS, and return
its image, which the next frame draws over. An event is a list such as
(:mouse-move 10 20), (:mouse-down :left) or (:key-down :a): see APPLY-EVENT.
A sixtieth of a second passes each time."
  (step-window window function events (/ 60d0))
  (offscreen-image (win-backend window)))

(defmacro with-image ((width height &key (density 1)) &body body)
  "Draw BODY on a new image of WIDTH by HEIGHT and return the image. This needs
no window, display or library, so it works in tests and scripts."
  `(frame (make-offscreen-window ,width ,height :density ,density) (lambda () ,@body)))
