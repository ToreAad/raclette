(in-package #:raclette)

;;; A web page: the window, input, the clipboard and sound in a browser, in the
;;; place of sdl.lisp when raclette is compiled to WebAssembly with ECL. The
;;; page, web/raclette.js, calls Lisp for each frame through web/raclette.c, and
;;; events come from it as text, written as APPLY-EVENT wants them. The
;;; functions of WebGL 2 have the names they have in OpenGL, so gl.lisp draws here too.

(ffi:clines "#include \"web/raclette.h\"")

(defvar *glsl-version* "#version 300 es
precision highp float; precision highp int;" "How a shader for this OpenGL begins.")

(defstruct (desktop (:copier nil))
  "The backend of a window that is a canvas in a page."
  (pixel-width 0 :type fixnum) (pixel-height 0 :type fixnum)
  (left 0 :type fixnum) (bottom 0 :type fixnum) ; the window is all of the canvas
  (ground 0)
  (opened (now))
  (events '()) (clipboard "" :type string)
  ;; What gl.lisp keeps.
  (vertex-array 0) (buffers '())
  (garbage (list nil))
  (canvases '()))

(defun full-string (string)
  "STRING with 32 bits to a character, as the page reads it."
  (coerce (string string) '(simple-array character (*))))

(defvar *web-events* '() "What the page told since the last frame.")
(defvar *web-step* nil "The function that draws the next frame, while a window is open.")
(defvar *web-finish* nil)

(defun open-native-window (title width height &key resizable vsync samples)
  (declare (ignore vsync))
  (let ((title (full-string title)))
    (unless (plusp (the fixnum (ffi:c-inline (title (length title) width height (if resizable 1 0) samples)
                                             (:object :int :int :int :int :int) :int
                                             "page_open((#0)->string.self, #1, #2, #3, #4, #5)" :one-liner t)))
      (error "This browser has no WebGL 2, which raclette draws with.")))
  (make-desktop))

(defun show-native-window (desktop) desktop)
(defun swap-native-window (desktop) desktop) ; the page shows the frame when it is done
(defun close-native-window (desktop)
  (declare (ignore desktop))
  (ffi:c-inline () () :void "page_close()" :one-liner t))

(defmethod backend-events ((desktop desktop) seconds)
  (declare (ignore seconds))
  (loop for event in (shiftf *web-events* '())
        if (eq (first event) :canvas)   ; the size of the canvas in pixels
          do (setf (desktop-pixel-width desktop) (second event) (desktop-pixel-height desktop) (third event))
        else if (eq (first event) :card-lost) ; the browser took the graphics card away, and has given it back
               do (renew-card desktop)
        else if (eq (first event) :clipboard)
               do (setf (desktop-clipboard desktop) (second event))
        else collect event))

(defmethod backend-set ((desktop desktop) (what (eql :text)) value)
  "A page has no keyboard on the screen yet: see backlog/026."
  (declare (ignore value)))
(defmethod backend-set ((desktop desktop) what value)
  (when (eq what :clipboard) (setf (desktop-clipboard desktop) value))
  (when (eq what :size) (error "A web page decides itself how large its canvas is, not ~S." 'resize-window))
  (let ((what (full-string (string-downcase what)))
        (value (full-string (cond ((stringp value) value) (value (string-downcase value)) (t "")))))
    (ffi:c-inline (what (length what) value (length value)) (:object :int :object :int) :void
                  "page_set((#0)->string.self, #1, (#2)->string.self, #3)" :one-liner t)))

(defmethod backend-clipboard ((desktop desktop)) (desktop-clipboard desktop))

(defmethod backend-sound-queued ((desktop desktop))
  (let ((queued (ffi:c-inline () () :int "page_sound_queued()" :one-liner t)))
    (unless (minusp queued) queued)))

(defmethod backend-queue-sound ((desktop desktop) samples)
  (ffi:c-inline (samples (length samples)) (:object :int) :void
                "page_queue_sound((#0)->vector.self.sf, #1)" :one-liner t))

;; The page asks again at the next frame of the screen. A frame that is a
;; little early goes ahead: 60 a second on a screen of 60 would else be 30.
(defmethod backend-rest ((desktop desktop) seconds) (< seconds 0.004))

(defmethod backend-loop ((desktop desktop) step finish)
  (setf *web-step* step *web-finish* finish))

;;; What web/raclette.c calls. Nobody can answer ECL's debugger in a page, so
;;; an error ends the program and is shown there.

(defun web-say (what text)
  (let ((what (full-string what)) (text (full-string text)))
    (ffi:c-inline (what (length what) text (length text)) (:object :int :object :int) :void
                  "page_set((#0)->string.self, #1, (#2)->string.self, #3)" :one-liner t)))

(defun condition-text (condition)
  "What CONDITION says, or if it cannot say it, what it is."
  (or (ignore-errors (princ-to-string condition)) (string (type-of condition))))

(defmacro web-safely (&body body)
  `(handler-case (progn ,@body)
     (serious-condition (condition)     ; to run out of memory or stack is not an ERROR
       (setf *web-step* nil)
       (web-say "error" (condition-text condition))
       nil)))

(defun read-web-forms (text)
  (let ((*read-eval* nil) (*package* (find-package "KEYWORD")))
    (with-input-from-string (in text)
      (loop for form = (read in nil in) until (eq form in) collect form))))

(defun web-start (name)
  "Call the function NAME, written as in PACKAGE:MAIN, which should call RUN."
  (web-safely
    (let ((colon (position #\: name)))
      (funcall (or (find-symbol (string-upcase (subseq name (1+ (position #\: name :from-end t))))
                                (string-upcase (subseq name 0 colon)))
                   (error "There is no ~A." name))))
    t))

(defun web-step (text)
  "Take the events in TEXT and draw a frame. Nil when the window has closed."
  (web-safely
    (when *web-step*
      (setf *web-events* (append *web-events* (read-web-forms text)))
      (cond ((funcall *web-step*) t)
            (t (setf *web-step* nil)
               (funcall *web-finish*)
               nil)))))

(defun web-evaluate (text)
  "Evaluate TEXT and tell the page what came out: for trying things and for tests."
  (web-say "result"
           (handler-case (let ((*package* (find-package "RACLETTE"))) (prin1-to-string (eval (read-from-string text))))
             (serious-condition (condition) (format nil "error: ~A" (condition-text condition)))))
  t)
