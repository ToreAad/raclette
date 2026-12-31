(in-package #:raclette)

;;; SDL3: the window, input, the clipboard and sound on Linux, macOS, Windows and
;;; Android. This and the OpenGL functions in gl.lisp, which draws in the
;;; window, are all the foreign code there is; foreign.lisp says how it is called.
;;; No function here takes or returns a structure, and none calls back into Lisp.

#+(and android ecl) (ffi:clines "#include \"android/raclette.h\"")

(define-condition no-opengl (error)
  ((reason :initarg :reason :reader no-opengl-reason))
  (:documentation "This machine has no OpenGL 3.3, which RUN needs. OPEN-WINDOW can do without.")
  (:report (lambda (condition stream)
             (format stream "No window with OpenGL 3.3 could be opened: ~A" (no-opengl-reason condition)))))

(defvar *glsl-version* #-android "#version 330 core" #+android "#version 300 es
precision highp float; precision highp int;" "How a shader for this OpenGL begins.")

(defmacro define-sdl (&body functions)
  `(progn
     ,@(loop for (name foreign-name result . arguments) in functions
             collect `(define-foreign (,name ,foreign-name find-sdl-function) ,result ,@arguments))))

;; C's bool comes back in the low octet of a register; TRUEP reads it.
(define-sdl
  (sdl-init "SDL_Init" :uint32 (flags :uint32))
  (sdl-init-subsystem "SDL_InitSubSystem" :uint32 (flags :uint32))
  (sdl-quit "SDL_Quit" :void)
  (sdl-get-error "SDL_GetError" :string)
  (sdl-gl-set-attribute "SDL_GL_SetAttribute" :uint32 (attribute :int) (value :int))
  (sdl-create-window "SDL_CreateWindow" :pointer (title :string) (width :int) (height :int) (flags :uint64))
  (sdl-destroy-window "SDL_DestroyWindow" :void (window :pointer))
  (sdl-set-window-size "SDL_SetWindowSize" :uint32 (window :pointer) (width :int) (height :int))
  (sdl-show-window "SDL_ShowWindow" :uint32 (window :pointer))
  (sdl-gl-create-context "SDL_GL_CreateContext" :pointer (window :pointer))
  (sdl-gl-destroy-context "SDL_GL_DestroyContext" :uint32 (context :pointer))
  (sdl-gl-set-swap-interval "SDL_GL_SetSwapInterval" :uint32 (interval :int))
  (sdl-gl-swap-window "SDL_GL_SwapWindow" :uint32 (window :pointer))
  (sdl-gl-get-proc-address "SDL_GL_GetProcAddress" :pointer (name :string))
  (sdl-get-window-size "SDL_GetWindowSize" :uint32 (window :pointer) (width :pointer) (height :pointer))
  (sdl-get-window-size-in-pixels "SDL_GetWindowSizeInPixels" :uint32
                                 (window :pointer) (width :pointer) (height :pointer))
  (sdl-get-window-display-scale "SDL_GetWindowDisplayScale" :float (window :pointer))
  (sdl-get-primary-display "SDL_GetPrimaryDisplay" :uint32)
  (sdl-get-display-content-scale "SDL_GetDisplayContentScale" :float (display :uint32))
  (sdl-set-window-title "SDL_SetWindowTitle" :uint32 (window :pointer) (title :string))
  (sdl-set-window-fullscreen "SDL_SetWindowFullscreen" :uint32 (window :pointer) (fullscreen :int))
  (sdl-set-window-relative-mouse-mode "SDL_SetWindowRelativeMouseMode" :uint32 (window :pointer) (on :int))
  (sdl-capture-mouse "SDL_CaptureMouse" :uint32 (on :int))
  (sdl-set-hint "SDL_SetHint" :uint32 (name :string) (value :string))
  (sdl-get-window-safe-area "SDL_GetWindowSafeArea" :uint32 (window :pointer) (rectangle :pointer))
  (sdl-start-text-input "SDL_StartTextInput" :uint32 (window :pointer))
  (sdl-start-text-input-with-properties "SDL_StartTextInputWithProperties" :uint32 (window :pointer) (properties :uint32))
  (sdl-stop-text-input "SDL_StopTextInput" :uint32 (window :pointer))
  (sdl-set-text-input-area "SDL_SetTextInputArea" :uint32 (window :pointer) (rectangle :pointer) (cursor :int))
  (sdl-create-properties "SDL_CreateProperties" :uint32)
  (sdl-destroy-properties "SDL_DestroyProperties" :void (properties :uint32))
  (sdl-set-number-property "SDL_SetNumberProperty" :uint32 (properties :uint32) (name :string) (value :int64))
  (sdl-poll-event "SDL_PollEvent" :uint32 (event :pointer))
  (sdl-wait-event-timeout "SDL_WaitEventTimeout" :uint32 (event :pointer) (milliseconds :int32))
  (sdl-create-system-cursor "SDL_CreateSystemCursor" :pointer (cursor :int))
  (sdl-set-cursor "SDL_SetCursor" :uint32 (cursor :pointer))
  (sdl-show-cursor "SDL_ShowCursor" :uint32)
  (sdl-hide-cursor "SDL_HideCursor" :uint32)
  (sdl-get-clipboard-text "SDL_GetClipboardText" :pointer)
  (sdl-set-clipboard-text "SDL_SetClipboardText" :uint32 (text :string))
  (sdl-free "SDL_free" :void (memory :pointer))
  (sdl-open-gamepad "SDL_OpenGamepad" :pointer (id :uint32))
  (sdl-get-gamepad-from-id "SDL_GetGamepadFromID" :pointer (id :uint32))
  (sdl-close-gamepad "SDL_CloseGamepad" :void (gamepad :pointer))
  (sdl-open-audio-device-stream "SDL_OpenAudioDeviceStream" :pointer
                                (device :uint32) (spec :pointer) (callback :pointer) (data :pointer))
  (sdl-resume-audio-stream-device "SDL_ResumeAudioStreamDevice" :uint32 (stream :pointer))
  (sdl-pause-audio-stream-device "SDL_PauseAudioStreamDevice" :uint32 (stream :pointer))
  (sdl-put-audio-stream-data "SDL_PutAudioStreamData" :uint32 (stream :pointer) (data :pointer) (size :int))
  (sdl-get-audio-stream-queued "SDL_GetAudioStreamQueued" :int (stream :pointer))
  (sdl-destroy-audio-stream "SDL_DestroyAudioStream" :void (stream :pointer)))

;; The numbers are from SDL_init.h, SDL_video.h and SDL_audio.h.
(define-constants
  +sdl-init-audio+ #x10
  +sdl-init-video+ #x20
  +sdl-init-gamepad+ #x2000
  +sdl-window-opengl+ #x2
  +sdl-window-hidden+ #x8
  +sdl-window-resizable+ #x20
  +sdl-window-high-pixel-density+ #x2000
  +sdl-gl-doublebuffer+ 5
  +sdl-gl-depth-size+ 6
  +sdl-gl-multisamplebuffers+ 13
  +sdl-gl-multisamplesamples+ 14
  +sdl-gl-context-major-version+ 17
  +sdl-gl-context-minor-version+ 18
  +sdl-gl-context-profile-mask+ 20
  +sdl-gl-context-profile-core+ 1
  +sdl-gl-context-profile-es+ 4
  +sdl-scancode-ac-back+ 282
  +sdl-audio-f32+ #+big-endian #x9120 #-big-endian #x8120 ; 32-bit floats in the order of the machine
  +sdl-audio-device-default-playback+ #xFFFFFFFF)

(declaim (inline truep))
(defun truep (bool) (logtest #xFF bool))

;;; Keys.

(defvar *punctuation*
  '(#\Space :space #\- :minus #\= :equals #\[ :left-bracket #\] :right-bracket #\\ :backslash
    #\; :semicolon #\' :apostrophe #\` :grave #\, :comma #\. :period #\/ :slash))

(defvar *scancodes*
  (let ((table (make-array 512 :initial-element nil)))
    (loop for char across "abcdefghijklmnopqrstuvwxyz1234567890"
          for code from 4
          do (setf (aref table code) (intern (string (char-upcase char)) :keyword)))
    (loop for (first . keys)
            in '((40 :return :escape :backspace :tab :space :minus :equals :left-bracket :right-bracket
                  :backslash :backslash :semicolon :apostrophe :grave :comma :period :slash :caps-lock
                  :f1 :f2 :f3 :f4 :f5 :f6 :f7 :f8 :f9 :f10 :f11 :f12
                  :print-screen :scroll-lock :pause :insert :home :page-up :delete :end :page-down
                  :right :left :down :up :num-lock
                  :keypad-divide :keypad-multiply :keypad-minus :keypad-plus :keypad-enter
                  :keypad-1 :keypad-2 :keypad-3 :keypad-4 :keypad-5
                  :keypad-6 :keypad-7 :keypad-8 :keypad-9 :keypad-0 :keypad-period :less :menu)
                 (224 :left-ctrl :left-shift :left-alt :left-super
                  :right-ctrl :right-shift :right-alt :right-super))
          do (loop for key in keys for code from first do (setf (aref table code) key)))
    table)
  "The names of keys by where they are on the keyboard.")

(defun key-name (scancode keycode)
  "The keyword for a key. A letter, digit or sign goes by what is printed on the
key in the user's layout, so that Ctrl+Z is where they expect it; other keys go
by where they are. Those are also the keys of a layout without Latin letters, and
the row of digits, which some layouts have letters on."
  (let ((char (and (< 32 keycode #x250) (code-char keycode))))
    (cond ((and char (if (< keycode 127) (alphanumericp char) (and (alpha-char-p char) (not (<= 30 scancode 39)))))
           (intern (string (char-upcase char)) :keyword))
          ((and char (getf *punctuation* char)))
          ((< scancode 512) (aref *scancodes* scancode)))))

(defun key-character (keycode)
  "The character printed on the key, or nil if there is another name on it."
  ;; Keys without a character have one of the two high bits.
  (let ((char (and (< 32 keycode char-code-limit) (code-char keycode))))
    (when (and char (graphic-char-p char)) char)))

(defun modifiers (bits)
  "The names of the modifiers in BITS, as SDL_keycode.h numbers them. AltGr is one of its own where the
system says so, and else the right Alt."
  (loop for (name mask) in '((:shift #x3) (:ctrl #xC0) (:alt #x300) (:super #xC00) (:altgr #x4000))
        when (logtest mask bits) collect name))

;;; Events.

(defvar *gamepad-buttons*
  #(:south :east :west :north :back :guide :start :left-stick :right-stick
    :left-shoulder :right-shoulder :up :down :left :right))
(defvar *gamepad-axes* #(:left-x :left-y :right-x :right-y :left-trigger :right-trigger))

(defvar *sdl-events*
  '((#x100 . :quit) (#x8001 . :entered-background) (#x8002 . :entered-foreground)
    (#x215 . :window-safe-area-changed) (#x204 . :window-exposed) (#x206 . :window-resized) (#x207 . :window-pixel-size-changed)
    (#x20E . :window-focus-gained) (#x20F . :window-focus-lost) (#x210 . :window-close-requested)
    (#x214 . :window-display-scale-changed) (#x300 . :key-down) (#x301 . :key-up) (#x303 . :text-input)
    (#x309 . :screen-keyboard-hidden)
    (#x400 . :mouse-motion) (#x401 . :mouse-button-down) (#x402 . :mouse-button-up) (#x403 . :mouse-wheel)
    (#x650 . :gamepad-axis-motion) (#x651 . :gamepad-button-down) (#x652 . :gamepad-button-up)
    (#x653 . :gamepad-added) (#x654 . :gamepad-removed)
    (#x700 . :finger-down) (#x701 . :finger-up) (#x702 . :finger-motion) (#x703 . :finger-canceled) (#x711 . :pinch-update)
    (#x1000 . :drop-file) (#x1100 . :audio-device-added) (#x2001 . :render-device-reset) (#x8000 . :user))
  "The events of SDL_events.h that are read here: their numbers, and their names without SDL_EVENT_.")

(defun plain-event (kind)
  "The event that raclette makes of one of SDL's that says nothing more than its KIND, or nil."
  (case kind
    ((:quit :window-close-requested) '(:close))
    ;; The window reads its size anew: see BACKEND-EVENTS.
    ((:window-resized :window-pixel-size-changed :window-display-scale-changed :window-safe-area-changed) '(:resized))
    (:entered-background '(:background))   ; these two are of android/raclette.c
    (:entered-foreground '(:foreground))
    (:render-device-reset '(:card-lost))
    (:screen-keyboard-hidden '(:keyboard-hidden))
    (:window-exposed '(:exposed))
    (:window-focus-gained '(:focus))
    (:window-focus-lost '(:focus-lost))))

(defun close-gamepad (id)
  "Close the gamepad ID, which was opened when it was added."
  (let ((gamepad (sdl-get-gamepad-from-id id)))
    (unless (cffi:null-pointer-p gamepad) (sdl-close-gamepad gamepad))))

(defun read-event (event mouse-scale &key (left 0.0) (top 0.0) (width 1.0) (height 1.0))
  "The raclette event for the SDL_Event at EVENT, or nil. MOUSE-SCALE turns SDL's
coordinates into the window's, which begins at LEFT, TOP; WIDTH and HEIGHT are those of
the whole screen, for fingers. The numbers are the places of the fields in the
structures of SDL_events.h, which SDL promises not to move."
  (flet ((finger (kind)
           (list kind (cffi:mem-ref event :uint64 24)
                 (- (* width (cffi:mem-ref event :float 32)) left) (- (* height (cffi:mem-ref event :float 36)) top)))
         (u32 (at) (cffi:mem-ref event :uint32 at))
         (u8 (at) (cffi:mem-ref event :uint8 at))
         (f32 (at) (cffi:mem-ref event :float at))
         (text (at) (cffi:foreign-string-to-lisp (cffi:mem-ref event :pointer at) :encoding :utf-8))
         (pointer (which) (case which (#xFFFFFFFF :touch) (#xFFFFFFFE :pen) (t :mouse)))
         (button (n) (case n (1 :left) (2 :middle) (3 :right) (4 :back) (5 :forward))))
    (let ((kind (cdr (assoc (u32 0) *sdl-events*))))
      (case kind
        (:key-down (let ((key (key-name (u32 24) (u32 28))))
                     (if (= (u32 24) +sdl-scancode-ac-back+)
                         '(:back)
                         (when key
                           (list :key-down key (truep (u8 37)) (key-character (u32 28))
                                 (modifiers (cffi:mem-ref event :uint16 32)))))))
        (:key-up (let ((key (key-name (u32 24) (u32 28)))) (when key (list :key-up key))))
        (:text-input (list :text (text 24)))
        (:mouse-motion (list :mouse-move (- (* mouse-scale (f32 28)) left) (- (* mouse-scale (f32 32)) top)
                             (* mouse-scale (f32 36)) (* mouse-scale (f32 40)) (pointer (u32 20))))
        ((:mouse-button-down :mouse-button-up)
         (let ((button (button (u8 24))) (x (- (* mouse-scale (f32 28)) left)) (y (- (* mouse-scale (f32 32)) top)))
           (cond ((null button) nil)
                 ((eq kind :mouse-button-up) (list :mouse-up button))
                 (t (list :mouse-down button (u8 26) (pointer (u32 20)) x y)))))
        (:mouse-wheel (list :wheel (f32 24) (f32 28)))
        ((:finger-down :finger-motion) (finger (if (eq kind :finger-down) :finger-down :finger-move)))
        ((:finger-up :finger-canceled) (list :finger-up (cffi:mem-ref event :uint64 24)))
        ;; As far as the wheel would have to turn: 1.15 is what a notch of it zooms in many programs.
        (:pinch-update (list :wheel 0.0 (/ (log (max 0.01 (f32 16))) (log 1.15))))
        #+android (:user (run-text (cffi:mem-ref event :pointer 24)) nil)
        (:gamepad-axis-motion
         (when (< (u8 20) (length *gamepad-axes*))
           (list :gamepad-axis (u32 16) (aref *gamepad-axes* (u8 20))
                 (max -1.0 (/ (cffi:mem-ref event :int16 24) 32767.0)))))
        ((:gamepad-button-down :gamepad-button-up)
         (when (< (u8 20) (length *gamepad-buttons*))
           (list (if (eq kind :gamepad-button-down) :gamepad-down :gamepad-up)
                 (u32 16) (aref *gamepad-buttons* (u8 20)))))
        (:gamepad-added (sdl-open-gamepad (u32 16)) (list :gamepad-added (u32 16)))
        (:gamepad-removed (close-gamepad (u32 16)) (list :gamepad-removed (u32 16)))
        (:audio-device-added (unless (truep (u8 20)) '(:sound-device-added))) ; not a microphone
        (:drop-file (list :drop-file (text 40)))
        (t (plain-event kind))))))

(defvar *cursors*
  '(:default 0 :text 1 :wait 2 :crosshair 3 :resize-nwse 5 :resize-nesw 6 :resize-x 7 :resize-y 8
    :move 9 :not-allowed 10 :pointer 11))

;;; The window. OpenGL draws in it, so gl.lisp opens and closes it, with the
;;; functions here; the rest of what a backend does is SDL's alone.

(defstruct (desktop (:copier nil))
  "The backend of a window on the desktop."
  (window nil) (context nil)
  (vsync nil)                           ; frames wait for the screen
  (in-pixels nil)                       ; a unit of the window is a pixel, however near they are
  (event nil)                           ; memory for one SDL_Event
  (mouse-scale 1.0 :type f32)
  (pixel-width 0 :type fixnum) (pixel-height 0 :type fixnum)
  ;; Where the window is on a screen it does not fill: see PLACE-ON-SCREEN.
  (left 0 :type fixnum) (top 0 :type fixnum) (bottom 0 :type fixnum)
  (screen-width 0 :type fixnum) (screen-height 0 :type fixnum)
  (wanted nil)                          ; the width and height it is to keep, if it is not resizable
  (paused nil)                          ; another program has the screen; :DRAWING in the frame that hears of it
  (ground 0) (light :unknown)           ; what the screen was cleared to, and whether Android was told it is light
  (later '())                           ; events for the next frame
  (sound nil) (opened (now))
  (cursors '())
  ;; What gl.lisp keeps.
  (vertex-array 0) (buffers '())
  (garbage (list nil))                  ; a box of textures whose images are gone
  (canvases '()))                       ; weak pointers to what was drawn on

;;; When the system asks the program to stop, with SIGTERM, SBCL leaves
;;; whatever is running, there and then. That may be SDL in the middle of
;;; something, and closing the window would then wait for it for ever. So
;;; while a window is open the signal only leaves a note, which the window
;;; reads with its events as a request to close. SDL would do as much if nobody
;;; had the signal, but with the other signals let through meanwhile, and SBCL
;;; gives up when one of its own comes on top: that of a child that ended, say.

#-ecl                                   ; which links C in, and looks nothing up
(defun find-gl-function (name)
  #-android (sdl-gl-get-proc-address name)
  ;; OpenGL ES has no pixels of 32 bits, so for these two there is ecl/pixels.c.
  #+android (find-sdl-function (if (member name '("glTexImage2D" "glReadPixels") :test #'string=)
                                   (concatenate 'string "raclette_" name)
                                   name)))

(defvar *told-to-stop* nil "True from when the system asks the program to stop until a window hears of it.")

#+(and sbcl unix)
(defun note-stop (signal information context)
  (declare (ignore signal information context))
  (setf *told-to-stop* t))

(defun quit-sdl ()
  (sdl-quit)
  #+(and sbcl unix) (sb-sys:enable-interrupt sb-unix:sigterm #'sb-unix::sigterm-handler))

#+android
(define-foreign (raclette-watch "raclette_watch" find-sdl-function) :void)

(defun start-sdl ()
  (open-sdl)
  #+windows (cffi:load-foreign-library "dwmapi.dll") ; a part of Windows: see SWAP-NATIVE-WINDOW
  ;; Else SDL waits by itself while another program has the screen, and tells only
  ;; afterwards that it did, when it is too late to save anything.
  #+android (progn (sdl-set-hint "SDL_ANDROID_BLOCK_ON_PAUSE" "0")
                   (sdl-set-hint "SDL_ANDROID_TRAP_BACK_BUTTON" "1"))
  (setf *told-to-stop* nil)
  #+(and sbcl unix) (sb-sys:enable-interrupt sb-unix:sigterm #'note-stop)
  (unless (truep (sdl-init (logior +sdl-init-video+ +sdl-init-gamepad+)))
    (let ((reason (sdl-get-error)))
      ;; Otherwise it keeps what it has read of the environment, and would fail again.
      (quit-sdl)
      (error "SDL did not start: ~A" reason)))
  #+android (raclette-watch))

(defun prepare-desktop (desktop in-pixels)
  "Give DESKTOP, newly made, what every one has."
  (setf (desktop-event desktop) (cffi:foreign-alloc :uint8 :count 128)
        (desktop-in-pixels desktop) in-pixels)
  desktop)

(defun open-native-window (title width height &key resizable vsync samples in-pixels)
  "Open a window with OpenGL 3.3 and a depth buffer, and return its desktop.
The window is not seen until SHOW-NATIVE-WINDOW."
  (start-sdl)
  (loop for (attribute value) on (list +sdl-gl-context-major-version+ 3 +sdl-gl-context-minor-version+ #-android 3 #+android 0
                                       +sdl-gl-context-profile-mask+
                                       #-android +sdl-gl-context-profile-core+ #+android +sdl-gl-context-profile-es+
                                       +sdl-gl-doublebuffer+ 1 +sdl-gl-depth-size+ 24) by #'cddr
        do (sdl-gl-set-attribute attribute value))
  (let* ((scale (if in-pixels 1.0 (sdl-get-display-content-scale (sdl-get-primary-display))))
         (scale (if (plusp scale) scale 1.0))
         (flags (logior +sdl-window-opengl+ +sdl-window-hidden+ +sdl-window-high-pixel-density+
                        (if resizable +sdl-window-resizable+ 0))))
    (flet ((attempt (samples)
             (sdl-gl-set-attribute +sdl-gl-multisamplebuffers+ (if (plusp samples) 1 0))
             (sdl-gl-set-attribute +sdl-gl-multisamplesamples+ samples)
             (let ((window (sdl-create-window title (round (* scale width)) (round (* scale height)) flags)))
               (unless (cffi:null-pointer-p window)
                 (let ((context (sdl-gl-create-context window)))
                   (cond ((cffi:null-pointer-p context) (sdl-destroy-window window) nil)
                         (t (make-desktop :window window :context context :vsync vsync))))))))
      ;; Not every graphics card smooths edges.
      (let ((desktop (or (attempt samples) (and (plusp samples) (attempt 0)))))
        (unless desktop
          (let ((reason (sdl-get-error)))
            (quit-sdl)
            (error 'no-opengl :reason reason)))
        (sdl-gl-set-swap-interval (if vsync 1 0))
        #+android (unless resizable (setf (desktop-wanted desktop) (list width height)))
        (prepare-desktop desktop in-pixels)))))

(defun show-native-window (desktop)
  ;; On Android this would open the keyboard on the screen: see EXPECT-TEXT.
  #-android (sdl-start-text-input (desktop-window desktop))
  (sdl-show-window (desktop-window desktop)))

;;; On Windows some drivers, Intel's for one, wait for the screen by asking again and again, which
;;; keeps a whole processor busy. The compositor, which puts all windows on the screen, can be waited
;;; for in peace. After that the driver has nothing left to wait for.

#+windows
(define-foreign (dwm-flush "DwmFlush" find-sdl-function) :int32)

(defun swap-native-window (desktop)
  (sdl-gl-swap-window (desktop-window desktop))
  #+windows (when (desktop-vsync desktop) (dwm-flush)))

(defun close-native-window (desktop)
  (unless (member (desktop-sound desktop) '(nil :none))
    (sdl-destroy-audio-stream (desktop-sound desktop)))
  ;; The context takes its textures, buffers and programs with it.
  (when (desktop-context desktop) (sdl-gl-destroy-context (desktop-context desktop)))
  (sdl-destroy-window (desktop-window desktop))
  (cffi:foreign-free (desktop-event desktop))
  (quit-sdl)
  (forget-entries))

(defun place-on-screen (height density left top safe-width safe-height wanted)
  "Where a window goes on a screen that is HEIGHT pixels high, of which the part at LEFT, TOP is clear of
cameras and system bars. It takes all of that, or if WANTED, a width and height, as much as has that shape, and
its units are then as large as they need to be. Returns its width, height and density, and in pixels its left, top,
width, height and how far it is from the bottom."
  (if wanted
      (destructuring-bind (w h) wanted
        (let* ((density (f32 (max 0.01 (min (/ safe-width w) (/ safe-height h)))))
               (pixel-width (min safe-width (round (* density w)))) (pixel-height (min safe-height (round (* density h))))
               (left (+ left (floor (- safe-width pixel-width) 2))) (top (+ top (floor (- safe-height pixel-height) 2))))
          (values w h density left top pixel-width pixel-height (- height top pixel-height))))
      (values (/ safe-width density) (/ safe-height density) density left top safe-width safe-height
              (- height top safe-height))))

#+android
(defun window-metrics (desktop)
  "The size of the window in its own units, and pixels to the unit, as values."
  (cffi:with-foreign-objects ((width :int) (height :int) (safe :int 4))
    (let ((window (desktop-window desktop)))
      (sdl-get-window-size-in-pixels window width height)
      (sdl-get-window-safe-area window safe)
      (let ((screen-width (cffi:mem-ref width :int)) (screen-height (cffi:mem-ref height :int))
            (scale (if (desktop-in-pixels desktop) 1.0 (sdl-get-window-display-scale window))))
        (multiple-value-bind (w h density left top pixel-width pixel-height bottom)
            (place-on-screen screen-height (if (plusp scale) scale 1.0)
                             (cffi:mem-aref safe :int 0) (cffi:mem-aref safe :int 1)
                             (max 1 (cffi:mem-aref safe :int 2)) (max 1 (cffi:mem-aref safe :int 3))
                             (desktop-wanted desktop))
          (setf (desktop-screen-width desktop) screen-width (desktop-screen-height desktop) screen-height
                (desktop-left desktop) left (desktop-top desktop) top (desktop-bottom desktop) bottom
                (desktop-pixel-width desktop) pixel-width (desktop-pixel-height desktop) pixel-height
                (desktop-mouse-scale desktop) (/ density))
          (values w h density))))))

#-android
(defun window-metrics (desktop)
  "The size of the window in its own units, and pixels to the unit, as values."
  (cffi:with-foreign-objects ((width :int) (height :int) (pixel-width :int) (pixel-height :int))
    (let ((window (desktop-window desktop)))
      (sdl-get-window-size window width height)
      (sdl-get-window-size-in-pixels window pixel-width pixel-height)
      (let* ((w (cffi:mem-ref pixel-width :int)) (h (cffi:mem-ref pixel-height :int))
             (scale (if (desktop-in-pixels desktop) 1.0 (sdl-get-window-display-scale window)))
             (density (if (plusp scale) scale 1.0)))
        (setf (desktop-pixel-width desktop) w
              (desktop-pixel-height desktop) h
              (desktop-mouse-scale desktop)
              (/ (/ (f32 w) (max 1 (cffi:mem-ref width :int))) density))
        (flet ((whole (x) (if (= x (fround x)) (round x) x)))
          (values (whole (/ w density)) (whole (/ h density)) density))))))

(defun split-events (events)
  "Those of EVENTS that one frame can take, and those that have to wait for the next, as values. A
frame knows that a key went down, but not how often, and reads the keys before the text. The keyboard on a
screen corrects a word with many backspaces and new letters at once, and a finger can tap twice."
  (let ((keys '()) (text nil) (released nil))
    (loop for rest on events
          for (kind what repeated) = (first rest)
          when (case kind
                 (:key-down (or text (and (not repeated) (member what keys))))
                 ((:mouse-move :mouse-down) released))
            return (values (ldiff events rest) rest)
          do (case kind
               (:key-down (push what keys))
               (:text (setf text t))
               (:mouse-up (setf released t)))
          finally (return (values events '())))))

#+android
(defmethod backend-events :around ((desktop desktop) seconds)
  "As the method for all systems, with what only a telephone does."
  (cond ((desktop-paused desktop)
         ;; SDL gives the context back itself, and expects to find it where it put it.
         (when (eq (shiftf (desktop-paused desktop) t) :drawing)
           (with-foreign-floats () (raclette-keep-context 0)))
         ;; Nothing can be drawn and nobody would see it, so wait here until the screen is ours again.
         (let ((events (loop for events = (call-next-method desktop 1.0)
                             until (or (find :foreground events :key #'first) (find :close events :key #'first))
                             append events into all
                             finally (return (append all events)))))
           (setf (desktop-paused desktop) nil)
           (when (not (member (desktop-sound desktop) '(nil :none)))
             (with-foreign-floats () (sdl-resume-audio-stream-device (desktop-sound desktop))))
           (when (find :card-lost events :key #'first) (with-foreign-floats () (renew-card desktop)))
           (remove :card-lost events :key #'first)))
        (t
         (let* ((waiting (shiftf (desktop-later desktop) '()))
                (events (remove :card-lost (append waiting (call-next-method desktop (if waiting 0.0 seconds))) :key #'first)))
           (cond ((find :background events :key #'first)
                  (lose-screen desktop)
                  events)               ; all of them: the frame after this one may never come
                 (t (multiple-value-bind (now later) (split-events events)
                      (setf (desktop-later desktop) later)
                      now)))))))

#+android
(define-foreign (raclette-keep-context "raclette_keep_context" find-sdl-function) :int (keep :int))
#+android
(defun lose-screen (desktop)
  "Another program has the screen. SDL put the OpenGL context away before it said so, and Android took the
surface of the window. The frame that hears of it, in which a program saves what it would not lose, gets the
context back without the window: PAUSED is then :DRAWING, and the frame reads its canvases and draws on them."
  (with-foreign-floats ()
    (unless (member (desktop-sound desktop) '(nil :none))
      (sdl-pause-audio-stream-device (desktop-sound desktop)))
    (setf (desktop-paused desktop) (if (plusp (raclette-keep-context 1)) :drawing t))))

#+android
(defmethod backend-draw :around ((desktop desktop) list width height)
  (declare (ignore list width height))
  (unless (eq (desktop-paused desktop) t) (call-next-method)))
#+android
(define-foreign (raclette-ground-is-light "raclette_ground_is_light" find-sdl-function) :void (light :int))
#+android
(define-foreign (raclette-share-file "raclette_share_file" find-sdl-function) :void
  (path :string) (type :string) (title :string))
#+android
(define-foreign (raclette-choose-file "raclette_choose_file" find-sdl-function) :void)
#+android
(defmethod backend-share-file ((desktop desktop) path type title)
  ;; Java does not know the directory that Lisp takes a name without one from.
  (let ((path (truename path)))
    (with-foreign-floats ()
      (raclette-share-file (#+ecl namestring #-ecl uiop:native-namestring path) type title)))
  t)
#+android
(defmethod backend-choose-file ((desktop desktop))
  (with-foreign-floats () (raclette-choose-file))
  t)

#+android
(defmethod backend-show :around ((desktop desktop))
  (unless (desktop-paused desktop)
    ;; The clock and the battery are on our ground, so they have to be dark on a light one.
    (let* ((ground (desktop-ground desktop))
           (light (> (+ (* 0.3 (red ground)) (* 0.6 (green ground)) (* 0.1 (blue ground))) 150)))
      (unless (eq light (desktop-light desktop))
        (setf (desktop-light desktop) light)
        (raclette-ground-is-light (if light 1 0))))
    (setf (desktop-ground desktop) 0)
    (call-next-method)))

(defun wait-for-event (event seconds)
  "Wait for up to SECONDS until SDL has something, which is then in EVENT, or the program is told to stop.
True if SDL had something."
  ;; In pieces: the signal may come to another thread, or while SDL sleeps and does not listen.
  (loop with end = (+ (now) seconds)
        for left = (- end (now))
        thereis (truep (sdl-wait-event-timeout event (max 0 (round (* 1000 (min left 0.25))))))
        until (or *told-to-stop* (<= left 0.25))))

(defmethod backend-events ((desktop desktop) seconds)
  (with-foreign-floats ()
    (let ((event (desktop-event desktop)) (events '()) (resized (zerop (desktop-pixel-width desktop))))
      (flet ((take ()
               (let* ((scale (desktop-mouse-scale desktop))
                      (read (read-event event scale :left (* scale (desktop-left desktop)) :top (* scale (desktop-top desktop))
                                                    :width (* scale (desktop-screen-width desktop))
                                                    :height (* scale (desktop-screen-height desktop)))))
                 ;; A window that found nothing to play sound on looks again when there is something new.
                 (when (and (eq (first read) :sound-device-added) (eq (desktop-sound desktop) :none))
                   (setf (desktop-sound desktop) nil))
                 (cond ((eq (first read) :resized) (setf resized t))
                       (read (push read events))))))
        (when (and (plusp seconds) (wait-for-event event seconds))
          (take))
        (loop while (truep (sdl-poll-event event)) do (take))
        (when (shiftf *told-to-stop* nil) (push '(:close) events)))
      (when resized
        (push (list* :resize (multiple-value-list (window-metrics desktop))) events))
      ;; The size first, since the frame is laid out by it.
      (let ((events (nreverse events)))
        (stable-sort events (lambda (a b) (and (eq (first a) :resize) (not (eq (first b) :resize)))))))))

(defun expect-native-text (desktop place)
  "Show the keyboard on the screen for text at PLACE, as EXPECT-TEXT has it, or if that is nil, hide it.
A desktop has a keyboard already, which is always listened to."
  #-android (declare (ignore desktop place))
  #+android
  (let ((window (desktop-window desktop)))
    (if (null place)
        (sdl-stop-text-input window)
        (destructuring-bind (x y width height kind) place
          (let ((scale (/ (desktop-mouse-scale desktop))) (properties (sdl-create-properties)))
            ;; Android moves the whole picture up, if need be, so that this can be seen above the keyboard.
            (cffi:with-foreign-object (area :int 4)
              (loop for value in (list (+ (* scale x) (desktop-left desktop)) (+ (* scale y) (desktop-top desktop))
                                       (* scale width) (* scale height))
                    for i from 0
                    do (setf (cffi:mem-aref area :int i) (round value)))
              (sdl-set-text-input-area window area 0))
            ;; The numbers are of android.text.InputType.
            (sdl-set-number-property properties "SDL.textinput.android.inputtype"
                                     (ecase kind (:text #x8001) (:lines #x28001) (:number #x3002) (:password #x81)))
            (sdl-start-text-input-with-properties window properties)
            (sdl-destroy-properties properties)))))) ; SDL has a copy of them

(defmethod backend-set ((desktop desktop) what value)
  (with-foreign-floats ()
    (let ((window (desktop-window desktop)))
      (ecase what
        (:title (sdl-set-window-title window value))
        (:size (destructuring-bind (width height) value
                 (let ((scale (desktop-mouse-scale desktop)))
                   (sdl-set-window-size window (round width scale) (round height scale)))))
        (:fullscreen (sdl-set-window-fullscreen window (if value 1 0)))
        (:mouse-captured (sdl-set-window-relative-mouse-mode window (if value 1 0)))
        (:text (expect-native-text desktop value))
        (:clipboard (sdl-set-clipboard-text value))
        (:cursor
         (cond ((eq value :none) (sdl-hide-cursor))
               (t (sdl-show-cursor)
                  (sdl-set-cursor (or (getf (desktop-cursors desktop) value)
                                      (setf (getf (desktop-cursors desktop) value)
                                            (sdl-create-system-cursor (getf *cursors* value 0))))))))))))

(defmethod backend-clipboard ((desktop desktop))
  (with-foreign-floats ()
    (let ((text (sdl-get-clipboard-text)))
      (if (cffi:null-pointer-p text)
          ""
          (unwind-protect (cffi:foreign-string-to-lisp text :encoding :utf-8)
            (sdl-free text))))))

;;; Sound.

(defun open-playback (format channels rate)
  "An open SDL_AudioStream that plays on the default device, whichever that comes to be; or nil."
  (when (truep (sdl-init-subsystem +sdl-init-audio+))
    (cffi:with-foreign-object (spec :int 3) ; an SDL_AudioSpec
      (setf (cffi:mem-aref spec :int 0) format
            (cffi:mem-aref spec :int 1) channels
            (cffi:mem-aref spec :int 2) rate)
      (let ((stream (sdl-open-audio-device-stream +sdl-audio-device-default-playback+ spec
                                                  (cffi:null-pointer) (cffi:null-pointer))))
        (unless (cffi:null-pointer-p stream)
          (sdl-resume-audio-stream-device stream)
          stream)))))

(defun open-sound (desktop)
  "Open the sound device the first time something is played."
  (setf (desktop-sound desktop) (or (open-playback +sdl-audio-f32+ 2 +sample-rate+) :none)))

(defmethod backend-sound-queued ((desktop desktop))
  (with-foreign-floats ()
    (let ((stream (or (desktop-sound desktop) (open-sound desktop))))
      (unless (eq stream :none)
        (floor (sdl-get-audio-stream-queued stream) 8)))))

(defmethod backend-queue-sound ((desktop desktop) samples)
  (with-foreign-floats ()
    (cffi:with-pointer-to-vector-data (data samples)
      (sdl-put-audio-stream-data (desktop-sound desktop) data (* 4 (length samples))))))
