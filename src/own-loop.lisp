(in-package #:raclette)

;;; For a program that has a loop of its own. RUN decides when a frame is
;;; drawn; OPEN-WINDOW only opens a window, and leaves it to the program to ask
;;; for events, to draw, now and then or a little at a time, and to show what
;;; it drew. Such a program may also make its sound itself, in a thread. None of
;;; this is in a web page, which has its own loop.

#+(and android ecl) (ffi:clines "#include \"android/raclette.h\"")

(defun open-window (&key (title "raclette") (width 800) (height 450) (resizable t) (vsync t) (samples 4)
                      in-pixels software)
  "Open a window and return it, for a program that has its own loop: see WINDOW-EVENTS, BEGIN-DRAWING,
WITH-DRAWING and SHOW-WINDOW, and CLOSE-WINDOW at the end. RUN is simpler, when it will do.

The options are those of RUN, and two more. IN-PIXELS makes a unit of the window a pixel of the screen,
however small they are. SOFTWARE draws without the graphics card, slowly, as is also done on a machine
without OpenGL 3.3."
  (when *open* (error "A window is open already. Close it first."))
  (flet ((open-software ()
           (open-software-desktop title width height :resizable resizable :vsync vsync :in-pixels in-pixels)))
    (let* ((backend (if software
                        (open-software)
                        (handler-case (open-desktop title width height :resizable resizable :vsync vsync
                                                                       :samples samples :in-pixels in-pixels)
                          (no-opengl () (open-software)))))
           (window (make-window :title title :backend backend :own-loop t :next-cursor :default)))
      (setf *open* window)
      (take-events window (list (list* :resize (with-foreign-floats () (multiple-value-list (window-metrics backend))))))
      (begin-drawing window)
      window)))

(defun window-events (window &optional (seconds 0))
  "What happened to WINDOW since the last call, in the order it happened, as EVENTS has it. With SECONDS,
wait that long for something. Besides those of EVENTS there are (:close), when the user wants the window
closed, (:resize width height density), (:focus), (:exposed), when it should be shown again, and
(:sound-device-added)."
  (let* ((events (new-events window seconds)) (time (now)) (dt (min 1d0 (- time (shiftf (win-stepped window) time)))))
    (take-events window events)
    ;; Time passes here, as it does at the beginning of a frame of RUN.
    (follow-finger (win-input window) (f32 dt))
    (setf (win-dt window) (f32 dt))
    (incf (win-time window) dt)
    (call-with-drawing (lambda () (when (eq window *open*) (do-jobs)) (pump-sound window)) window)
    events))

(defmacro with-drawing ((window) &body body)
  "Draw BODY in WINDOW, which is from OPEN-WINDOW or MAKE-OFFSCREEN-WINDOW, on top of what has been drawn there
since BEGIN-DRAWING. It is seen when SHOW-WINDOW is called."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-drawing #'body ,window)))

(defun call-with-drawing (function window)
  (let ((*window* window) (*input* (win-input window)) (*draw-list* (win-draw-list window))
        (*atlas* (win-atlas window)))
    (call-with-kept function window)))

(defun show-window (window)
  "Show what has been drawn in WINDOW since BEGIN-DRAWING. More can be drawn on top of it, and shown again."
  (finish-drawing window)
  (take-screenshots window)
  (backend-show (win-backend window))
  (let ((time (now)))
    (setf (aref (win-dts window) (mod (win-frames window) 60)) (f32 (min 1d0 (- time (shiftf (win-shown window) time))))))
  (incf (win-frames window))
  nil)

(defun window-image (window)
  "An image of what has been drawn in WINDOW since BEGIN-DRAWING, whether it has been shown or not. That of a
window in memory is the one it always draws on, so copy it to keep it."
  (finish-drawing window)
  (let ((backend (win-backend window)))
    (if (offscreen-p backend) (offscreen-image backend) (backend-read backend nil))))

;;; A window without OpenGL. The software renderer makes the picture, and SDL
;;; puts it on the screen by whatever way the system has.

(define-sdl
  (sdl-get-current-video-driver "SDL_GetCurrentVideoDriver" :string)
  (sdl-get-current-audio-driver "SDL_GetCurrentAudioDriver" :string)
  (sdl-create-renderer "SDL_CreateRenderer" :pointer (window :pointer) (name :pointer))
  (sdl-destroy-renderer "SDL_DestroyRenderer" :void (renderer :pointer))
  (sdl-set-render-vsync "SDL_SetRenderVSync" :uint32 (renderer :pointer) (interval :int))
  (sdl-create-texture "SDL_CreateTexture" :pointer
                      (renderer :pointer) (format :uint32) (access :int) (width :int) (height :int))
  (sdl-destroy-texture "SDL_DestroyTexture" :void (texture :pointer))
  (sdl-set-texture-blend-mode "SDL_SetTextureBlendMode" :uint32 (texture :pointer) (mode :uint32))
  (sdl-update-texture "SDL_UpdateTexture" :uint32
                      (texture :pointer) (rectangle :pointer) (pixels :pointer) (pitch :int))
  (sdl-render-texture "SDL_RenderTexture" :uint32
                      (renderer :pointer) (texture :pointer) (source :pointer) (target :pointer))
  (sdl-render-present "SDL_RenderPresent" :uint32 (renderer :pointer))
  (sdl-clear-audio-stream "SDL_ClearAudioStream" :uint32 (stream :pointer)))

;; The numbers are from SDL_pixels.h, SDL_render.h and SDL_audio.h.
(define-constants
  +sdl-pixelformat-rgba8888+ #x16462004 ; a pixel as raclette has it: #xRRGGBBAA
  +sdl-textureaccess-streaming+ 1
  +sdl-blendmode-none+ 0
  +sdl-audio-s16+ #+big-endian #x9010 #-big-endian #x8010)

(defstruct (software-desktop (:include desktop) (:copier nil))
  "The backend of a window on the desktop that the software renderer draws in."
  (renderer nil) (texture nil)
  (image (make-image 0 0) :type image))

(defun open-software-desktop (title width height &key resizable vsync in-pixels)
  (with-foreign-floats ()
    (start-sdl)
    ;; As large as asked on a screen where a unit is more than a pixel, as OPEN-NATIVE-WINDOW has it.
    (let* ((scale (if in-pixels 1.0 (sdl-get-display-content-scale (sdl-get-primary-display))))
           (scale (if (plusp scale) scale 1.0))
           (window (sdl-create-window title (round (* scale width)) (round (* scale height))
                                      (logior +sdl-window-hidden+ +sdl-window-high-pixel-density+
                                              (if resizable +sdl-window-resizable+ 0))))
           (renderer (if (cffi:null-pointer-p window) window (sdl-create-renderer window (cffi:null-pointer)))))
      (when (cffi:null-pointer-p renderer)
        (let ((reason (sdl-get-error)))
          (quit-sdl)
          (error "No window could be opened: ~A" reason)))
      (sdl-set-render-vsync renderer (if vsync 1 0))
      (let ((desktop (prepare-desktop (make-software-desktop :window window :renderer renderer) in-pixels)))
        (show-native-window desktop)
        desktop))))

(defun fit-picture (desktop)
  "Give DESKTOP an image and a texture as large as the window is now."
  (let ((width (max 1 (desktop-pixel-width desktop))) (height (max 1 (desktop-pixel-height desktop)))
        (image (software-desktop-image desktop)))
    (unless (and (= width (image-width image)) (= height (image-height image)))
      (when (software-desktop-texture desktop) (sdl-destroy-texture (software-desktop-texture desktop)))
      (setf (software-desktop-image desktop) (make-image width height :color +black+)
            (software-desktop-texture desktop)
            (sdl-create-texture (software-desktop-renderer desktop) +sdl-pixelformat-rgba8888+
                                +sdl-textureaccess-streaming+ width height))
      (sdl-set-texture-blend-mode (software-desktop-texture desktop) +sdl-blendmode-none+))))

(defmethod backend-draw ((desktop software-desktop) list width height)
  (declare (ignore width height))
  (with-foreign-floats () (fit-picture desktop))
  (render-software list (software-desktop-image desktop)))

(defmethod backend-show ((desktop software-desktop))
  (with-foreign-floats ()
    (let ((image (software-desktop-image desktop)) (texture (software-desktop-texture desktop))
          (renderer (software-desktop-renderer desktop)) (null (cffi:null-pointer)))
      (cffi:with-pointer-to-vector-data (pixels (image-pixels image))
        (sdl-update-texture texture null pixels (* 4 (image-width image))))
      (sdl-render-texture renderer texture null null)
      (sdl-render-present renderer))))

(defmethod backend-read ((desktop software-desktop) canvas)
  (copy-image (or canvas (software-desktop-image desktop))))

(defmethod backend-close ((desktop software-desktop))
  (with-foreign-floats ()
    ;; It takes its texture with it.
    (sdl-destroy-renderer (software-desktop-renderer desktop))
    (close-native-window desktop)))

(define-gl (gl-get-string "glGetString" :string (what :uint32)))
(define-constants +gl-renderer+ #x1F01)

(defun window-information (window)
  "What WINDOW, from OPEN-WINDOW, is made with: a plist of :VIDEO, what SDL calls the desktop, such as \"wayland\",
:RENDERER, the name of what draws, and :SOFTWARE, true if that is raclette itself."
  (let* ((backend (win-backend window)) (software (software-desktop-p backend)))
    (with-foreign-floats ()
      (list :video (sdl-get-current-video-driver)
            :renderer (if software "software" (gl-get-string +gl-renderer+))
            :software software))))

;;; Sound that a program makes itself. PLAY-SOUND is mixed between frames, and
;;; stops when a frame takes long; what is given here comes from any thread.

(defstruct (sound-output (:constructor make-sound-output (stream channels rate)) (:copier nil))
  "A way out for samples: see OPEN-SOUND-OUTPUT."
  (stream nil) (channels 1 :type (integer 1 8)) (rate 0 :type fixnum))

(document sound-output-rate "How many samples of each channel are played a second.")

(defun open-sound-output (&key (rate +sample-rate+) (channels 2))
  "A way to play samples as they are made, RATE a second for each of CHANNELS; or nil if there is no sound
device, and then there may be one after the event (:sound-device-added). Give it samples with QUEUE-SAMPLES, from
any thread, and often enough that some always wait. It follows the user from the loudspeakers to the
headphones by itself. Open it after the window, and close it before."
  (with-foreign-floats ()
    (open-sdl)
    (let ((stream (open-playback +sdl-audio-s16+ channels rate)))
      (when stream (make-sound-output stream channels rate)))))

(defun queue-samples (output samples &optional (end (length samples)))
  "Play SAMPLES, a (simple-array (signed-byte 16) (*)), or those before END, on OUTPUT after those that wait. With
several channels, a sample of each comes in turn."
  (declare (type (simple-array (signed-byte 16) (*)) samples))
  (with-foreign-floats ()
    (cffi:with-pointer-to-vector-data (data samples)
      (sdl-put-audio-stream-data (sound-output-stream output) data (* 2 (min end (length samples))))))
  nil)

(defun queued-samples (output)
  "How many samples of each channel wait to be heard on OUTPUT."
  (with-foreign-floats ()
    (floor (max 0 (sdl-get-audio-stream-queued (sound-output-stream output))) (* 2 (sound-output-channels output)))))

(defun clear-samples (output)
  "Forget the samples that wait on OUTPUT."
  (with-foreign-floats () (sdl-clear-audio-stream (sound-output-stream output)))
  nil)

(defun sound-output-device (output)
  "What SDL calls the sound system that OUTPUT plays on, such as \"pipewire\"."
  (declare (ignore output))
  (with-foreign-floats () (sdl-get-current-audio-driver)))

(defun close-sound-output (output)
  "Stop OUTPUT at once."
  (let ((stream (shiftf (sound-output-stream output) nil)))
    (when stream (with-foreign-floats () (sdl-destroy-audio-stream stream))))
  nil)
