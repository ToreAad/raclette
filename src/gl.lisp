(in-package #:raclette)

;;; OpenGL 3.3 draws the window that sdl.lisp opens, or in a web page, WebGL 2,
;;; its near twin, the canvas that web/window.lisp finds, or on Android, OpenGL ES 3.0,
;;; which WebGL 2 is made after. Draw lists do the thinking;
;;; what is left is to hand over three arrays and draw each command.

#+emscripten (ffi:clines "#include \"web/raclette.h\"")
#+(and android ecl) (ffi:clines "#include \"android/raclette.h\"")

(defmacro define-gl (&body functions)
  `(progn
     ,@(loop for (name foreign-name result . arguments) in functions
             collect `(define-foreign (,name ,foreign-name find-gl-function) ,result ,@arguments))))

(define-gl
  (gl-viewport "glViewport" :void (x :int) (y :int) (width :int) (height :int))
  (gl-scissor "glScissor" :void (x :int) (y :int) (width :int) (height :int))
  (gl-clear-color "glClearColor" :void (r :float) (g :float) (b :float) (a :float))
  (gl-clear "glClear" :void (mask :uint32))
  (gl-enable "glEnable" :void (what :uint32))
  (gl-disable "glDisable" :void (what :uint32))
  (gl-depth-func "glDepthFunc" :void (function :uint32))
  (gl-blend-func-separate "glBlendFuncSeparate" :void
                          (source :uint32) (target :uint32) (source-alpha :uint32) (target-alpha :uint32))
  (gl-gen-textures "glGenTextures" :void (n :int) (names :pointer))
  (gl-delete-textures "glDeleteTextures" :void (n :int) (names :pointer))
  (gl-bind-texture "glBindTexture" :void (target :uint32) (name :uint32))
  (gl-tex-parameter-i "glTexParameteri" :void (target :uint32) (parameter :uint32) (value :int))
  (gl-tex-image-2d "glTexImage2D" :void (target :uint32) (level :int) (internal-format :int) (width :int)
                   (height :int) (border :int) (format :uint32) (type :uint32) (pixels :pointer))
  (gl-create-shader "glCreateShader" :uint32 (type :uint32))
  (gl-shader-source "glShaderSource" :void (shader :uint32) (n :int) (strings :pointer) (lengths :pointer))
  (gl-compile-shader "glCompileShader" :void (shader :uint32))
  (gl-get-shader-iv "glGetShaderiv" :void (shader :uint32) (what :uint32) (value :pointer))
  (gl-get-shader-info-log "glGetShaderInfoLog" :void
                          (shader :uint32) (size :int) (length :pointer) (log :pointer))
  (gl-delete-shader "glDeleteShader" :void (shader :uint32))
  (gl-create-program "glCreateProgram" :uint32)
  (gl-attach-shader "glAttachShader" :void (program :uint32) (shader :uint32))
  (gl-bind-attrib-location "glBindAttribLocation" :void (program :uint32) (index :uint32) (name :string))
  (gl-link-program "glLinkProgram" :void (program :uint32))
  (gl-get-program-iv "glGetProgramiv" :void (program :uint32) (what :uint32) (value :pointer))
  (gl-use-program "glUseProgram" :void (program :uint32))
  (gl-delete-program "glDeleteProgram" :void (program :uint32))
  (gl-get-uniform-location "glGetUniformLocation" :int (program :uint32) (name :string))
  (gl-get-uniform-fv "glGetUniformfv" :void (program :uint32) (location :int) (values :pointer))
  (gl-uniform-1i "glUniform1i" :void (location :int) (value :int))
  (gl-uniform-1f "glUniform1f" :void (location :int) (x :float))
  (gl-uniform-2f "glUniform2f" :void (location :int) (x :float) (y :float))
  (gl-uniform-3f "glUniform3f" :void (location :int) (x :float) (y :float) (z :float))
  (gl-uniform-4f "glUniform4f" :void (location :int) (x :float) (y :float) (z :float) (w :float))
  (gl-uniform-matrix-4fv "glUniformMatrix4fv" :void
                         (location :int) (n :int) (transpose :uint8) (matrix :pointer))
  (gl-gen-vertex-arrays "glGenVertexArrays" :void (n :int) (names :pointer))
  (gl-bind-vertex-array "glBindVertexArray" :void (name :uint32))
  (gl-gen-buffers "glGenBuffers" :void (n :int) (names :pointer))
  (gl-bind-buffer "glBindBuffer" :void (target :uint32) (name :uint32))
  (gl-buffer-data "glBufferData" :void
                  ;; A size is as wide as a pointer, which a long is not on Windows.
                  (target :uint32) (size #+windows :int64 #-windows :long) (data :pointer) (usage :uint32))
  (gl-enable-vertex-attrib-array "glEnableVertexAttribArray" :void (index :uint32))
  (gl-vertex-attrib-pointer "glVertexAttribPointer" :void (index :uint32) (size :int) (type :uint32)
                            (normalized :uint8) (stride :int) (offset :pointer))
  (gl-vertex-attrib-i-pointer "glVertexAttribIPointer" :void
                              (index :uint32) (size :int) (type :uint32) (stride :int) (offset :pointer))
  (gl-draw-elements "glDrawElements" :void (mode :uint32) (count :int) (type :uint32) (offset :pointer))
  (gl-gen-framebuffers "glGenFramebuffers" :void (n :int) (names :pointer))
  (gl-delete-framebuffers "glDeleteFramebuffers" :void (n :int) (names :pointer))
  (gl-bind-framebuffer "glBindFramebuffer" :void (target :uint32) (name :uint32))
  (gl-framebuffer-texture-2d "glFramebufferTexture2D" :void (target :uint32) (attachment :uint32)
                             (texture-target :uint32) (texture :uint32) (level :int))
  (gl-gen-renderbuffers "glGenRenderbuffers" :void (n :int) (names :pointer))
  (gl-delete-renderbuffers "glDeleteRenderbuffers" :void (n :int) (names :pointer))
  (gl-bind-renderbuffer "glBindRenderbuffer" :void (target :uint32) (name :uint32))
  (gl-renderbuffer-storage "glRenderbufferStorage" :void
                           (target :uint32) (format :uint32) (width :int) (height :int))
  (gl-framebuffer-renderbuffer "glFramebufferRenderbuffer" :void
                               (target :uint32) (attachment :uint32) (renderbuffer-target :uint32) (name :uint32))
  (gl-pixel-store-i "glPixelStorei" :void (parameter :uint32) (value :int))
  (gl-read-pixels "glReadPixels" :void (x :int) (y :int) (width :int) (height :int)
                  (format :uint32) (type :uint32) (pixels :pointer)))

;; The numbers of OpenGL, named as in its headers.
(define-constants
  +gl-zero+ 0
  +gl-one+ 1
  +gl-lines+ 1
  +gl-triangles+ 4
  +gl-depth-buffer-bit+ #x100
  +gl-color-buffer-bit+ #x4000
  +gl-lequal+ #x0203
  +gl-src-alpha+ #x0302
  +gl-one-minus-src-alpha+ #x0303
  +gl-dst-color+ #x0306
  +gl-depth-test+ #x0B71
  +gl-blend+ #x0BE2
  +gl-scissor-test+ #x0C11
  +gl-unpack-alignment+ #x0CF5
  +gl-texture-2d+ #x0DE1
  +gl-unsigned-int+ #x1405
  +gl-float+ #x1406
  +gl-rgba+ #x1908
  +gl-nearest+ #x2600
  +gl-linear+ #x2601
  +gl-texture-mag-filter+ #x2800
  +gl-texture-min-filter+ #x2801
  +gl-texture-wrap-s+ #x2802
  +gl-texture-wrap-t+ #x2803
  +gl-unsigned-int-8-8-8-8+ #x8035      ; a pixel as raclette has it: #xRRGGBBAA
  +gl-rgba8+ #x8058
  +gl-clamp-to-edge+ #x812F
  +gl-depth-component24+ #x81A6
  +gl-stream-draw+ #x88E0
  +gl-array-buffer+ #x8892
  +gl-element-array-buffer+ #x8893
  +gl-fragment-shader+ #x8B30
  +gl-vertex-shader+ #x8B31
  +gl-compile-status+ #x8B81
  +gl-link-status+ #x8B82
  +gl-color-attachment0+ #x8CE0
  +gl-depth-attachment+ #x8D00
  +gl-framebuffer+ #x8D40
  +gl-renderbuffer+ #x8D41)

(defun gl-name (generator)
  "A new name from GENERATOR, one of the glGen functions."
  (cffi:with-foreign-object (name :uint32)
    (funcall generator 1 name)
    (cffi:mem-ref name :uint32)))

(defun gl-delete (deleter name)
  (cffi:with-foreign-object (names :uint32)
    (setf (cffi:mem-ref names :uint32) name)
    (funcall deleter 1 names)))

;;; Shaders. What a program draws with is in draw-list.lisp; here it is compiled.

(defstruct program
  "A shader as a graphics card has it. GARBAGE is the box of the desktop, which also tells one card from another."
  (name 0) (garbage nil) (source "") (locations (make-hash-table :test #'equal))
  (initial (make-hash-table :test #'equal))) ; what the uniforms that WITH-SHADER has given were before

(defvar *plain-shader*
  (make-shader "vec4 effect(vec4 color, sampler2D image, vec2 uv, vec2 position) {
  return color * texture(image, uv);
}
"))

(defvar *vertex-source* (concatenate 'string *glsl-version* "
in vec3 vertex_position; in vec2 vertex_texel; in uint vertex_color;
uniform mat4 matrix; uniform vec2 image_size;
out vec4 tint; out vec2 place; out vec2 where;
void main() {
  tint = vec4((vertex_color >> 24) & 255u, (vertex_color >> 16) & 255u,
              (vertex_color >> 8) & 255u, vertex_color & 255u) / 255.0;
  place = vertex_texel / image_size;
  where = vertex_position.xy;
  gl_Position = matrix * vec4(vertex_position, 1.0);
}
"))

(defvar *fragment-frame* (concatenate 'string *glsl-version* "
in vec4 tint; in vec2 place; in vec2 where; out vec4 result;
uniform sampler2D raclette_image; uniform float time; uniform vec2 resolution; uniform float raclette_multiply;
#line 1
~A
void main() {
  result = effect(tint, raclette_image, place, where);
  result.rgb *= mix(1.0, result.a, raclette_multiply);
}
"))

(defun compile-shader-part (type source shown)
  (let ((shader (gl-create-shader type)))
    (cffi:with-foreign-string (text source)
      (cffi:with-foreign-object (texts :pointer)
        (setf (cffi:mem-ref texts :pointer) text)
        (gl-shader-source shader 1 texts (cffi:null-pointer))))
    (gl-compile-shader shader)
    (cffi:with-foreign-objects ((status :int) (log :char 2048))
      (gl-get-shader-iv shader +gl-compile-status+ status)
      (when (zerop (cffi:mem-ref status :int))
        (gl-get-shader-info-log shader 2048 (cffi:null-pointer) log)
        (gl-delete-shader shader)
        (error 'shader-error :log (cffi:foreign-string-to-lisp log) :source shown)))
    shader))

(defun compile-program (desktop source)
  (let ((vertex (compile-shader-part +gl-vertex-shader+ *vertex-source* *vertex-source*)) (fragment nil))
    ;; A shader with a mistake in it is tried again in each frame, so nothing of it may be left on the card.
    (unwind-protect
         (let ((program (gl-create-program)))
           (setf fragment (compile-shader-part +gl-fragment-shader+ (format nil *fragment-frame* source) source))
           (gl-attach-shader program vertex)
           (gl-attach-shader program fragment)
           (loop for name in '("vertex_position" "vertex_texel" "vertex_color") for i from 0
                 do (gl-bind-attrib-location program i name))
           (gl-link-program program)
           (cffi:with-foreign-object (status :int)
             (gl-get-program-iv program +gl-link-status+ status)
             (when (zerop (cffi:mem-ref status :int))
               (gl-delete-program program)
               (error 'shader-error :log "Its parts do not fit together." :source source)))
           (make-program :name program :garbage (desktop-garbage desktop) :source source))
      (gl-delete-shader vertex)
      (when fragment (gl-delete-shader fragment)))))

(defun shader-program-for (desktop shader)
  "SHADER compiled for DESKTOP; again, if its source has changed."
  (let ((program (shader-program shader)))
    (if (and program (eq (desktop-garbage desktop) (program-garbage program)) (eq (program-source program) (shader-source shader)))
        program
        (let ((new (compile-program desktop (shader-source shader))) (box (desktop-garbage desktop)))
          (when (and program (eq box (program-garbage program)))
            (gl-delete-program (program-name program))
            (setf (program-name program) 0)) ; so that it is not deleted again when the shader is garbage
          ;; As for a texture: the finalizer only puts the program where the window's thread finds it.
          (tg:finalize shader (lambda ()
                                #+sbcl (sb-ext:atomic-push new (car box))
                                #-sbcl (push new (car box))))
          (setf (shader-program shader) new)))))

(defun uniform-location (program name)
  (let ((locations (program-locations program)))
    (or (gethash name locations)
        (setf (gethash name locations)
              (gl-get-uniform-location (program-name program)
                                       (if (stringp name) name (substitute #\_ #\- (string-downcase name))))))))

(defun read-uniform (program name like)
  "The value that the uniform NAME of PROGRAM has, as a value of the kind that LIKE is."
  (let ((location (uniform-location program name)))
    (cffi:with-foreign-object (floats :float 16)
      (dotimes (i 16) (setf (cffi:mem-aref floats :float i) 0.0))
      (unless (minusp location) (gl-get-uniform-fv (program-name program) location floats))
      (flet ((numbers (count) (loop for i below count collect (cffi:mem-aref floats :float i))))
        (etypecase like
          (real (first (numbers 1)))
          (vec3 (apply #'vec3 (numbers 3)))
          (mat4 (make-array 16 :element-type 'single-float :initial-contents (numbers 16)))
          (list (numbers (length like))))))))

(defun set-uniforms (program uniforms)
  "Give PROGRAM the UNIFORMS of a WITH-SHADER, names and values in turn. A uniform that an earlier one gave,
and this one does not, is again what it was at first: a value lasts as long as its WITH-SHADER."
  (let ((initial (program-initial program)))
    (loop for (name value) on uniforms by #'cddr
          do (unless (nth-value 1 (gethash name initial))
               (setf (gethash name initial) (read-uniform program name value)))
             (set-uniform program name value))
    (maphash (lambda (name value)
               (unless (loop for (given) on uniforms by #'cddr thereis (equal given name))
                 (set-uniform program name value)))
             initial)))

(defun set-uniform (program name value)
  "Give the uniform NAME, a string or a keyword, of PROGRAM the VALUE."
  (let ((location (uniform-location program name)))
    (etypecase value
      (real (gl-uniform-1f location (f32 value)))
      (vec3 (gl-uniform-3f location (vec3-x value) (vec3-y value) (vec3-z value)))
      (mat4 (cffi:with-pointer-to-vector-data (data value)
              (gl-uniform-matrix-4fv location 1 0 data)))
      (list (let ((numbers (mapcar #'f32 value)))
              (ecase (length numbers)
                (2 (apply #'gl-uniform-2f location numbers))
                (3 (apply #'gl-uniform-3f location numbers))
                (4 (apply #'gl-uniform-4f location numbers))))))))

;;; The window.

(defun prepare-card (desktop)
  "Tell the graphics card what vertices are like."
  (setf (desktop-vertex-array desktop) (gl-name #'gl-gen-vertex-arrays)
        (desktop-buffers desktop) (loop repeat 3 collect (gl-name #'gl-gen-buffers)))
  (gl-bind-vertex-array (desktop-vertex-array desktop))
  ;; A vertex is five floats, x y z u v, of four octets each, and a colour beside them.
  (destructuring-bind (floats colors indices) (desktop-buffers desktop)
    (gl-bind-buffer +gl-array-buffer+ floats)
    (gl-enable-vertex-attrib-array 0)
    (gl-vertex-attrib-pointer 0 3 +gl-float+ 0 20 (cffi:make-pointer 0))
    (gl-enable-vertex-attrib-array 1)
    (gl-vertex-attrib-pointer 1 2 +gl-float+ 0 20 (cffi:make-pointer 12))
    (gl-bind-buffer +gl-array-buffer+ colors)
    (gl-enable-vertex-attrib-array 2)
    (gl-vertex-attrib-i-pointer 2 1 +gl-unsigned-int+ 0 (cffi:make-pointer 0))
    (gl-bind-buffer +gl-element-array-buffer+ indices))
  (gl-pixel-store-i +gl-unpack-alignment+ 4)
  (gl-depth-func +gl-lequal+))

(defun renew-card (desktop)
  "Begin anew after the system took all there was on the graphics card, as Android may while another program has
the screen. With a new box for garbage, no texture is of this card, so all are uploaded again. What was
drawn on canvases since the window opened is lost."
  (setf (desktop-garbage desktop) (list nil) (desktop-canvases desktop) '())
  (prepare-card desktop))

(defun open-desktop (title width height &rest options)
  "Open a window on the desktop; return its backend. OPTIONS are those of OPEN-NATIVE-WINDOW."
  (with-foreign-floats ()
    (let ((desktop (apply #'open-native-window title width height options)))
      (prepare-card desktop)
      (show-native-window desktop)
      desktop)))

;;; Images on the graphics card.

(defstruct texture
  "The copy of an image on a graphics card. GARBAGE is the box of the desktop, which also tells one card from another."
  (name 0) (garbage nil) (version -1 :type fixnum) (filter nil)
  (framebuffer nil) (depth nil))        ; when it is drawn on

(defun free-texture (texture)
  (gl-delete #'gl-delete-textures (texture-name texture))
  (when (texture-framebuffer texture)
    (gl-delete #'gl-delete-framebuffers (texture-framebuffer texture))
    (gl-delete #'gl-delete-renderbuffers (texture-depth texture))))

(defun free-garbage (desktop)
  "Free the textures of images, and the programs of shaders, that have been garbage collected."
  (let ((box (desktop-garbage desktop)))
    (loop while (car box)
          do (let ((thing #+sbcl (sb-ext:atomic-pop (car box)) #-sbcl (pop (car box))))
               (etypecase thing
                 (null)
                 (texture (free-texture thing))
                 (program (gl-delete-program (program-name thing))))))))

(defun image-on-card (desktop image)
  "The texture of IMAGE in DESKTOP, made or brought up to date first if need be."
  (let ((texture (image-texture image)))
    (unless (and texture (eq (desktop-garbage desktop) (texture-garbage texture)))
      (setf texture (make-texture :name (gl-name #'gl-gen-textures) :garbage (desktop-garbage desktop))
            (image-texture image) texture)
      ;; The finalizer runs in any thread, so it only puts the texture where
      ;; the window's thread will find it. It must not refer to IMAGE.
      (let ((box (desktop-garbage desktop)))
        (tg:finalize image (lambda ()
                             #+sbcl (sb-ext:atomic-push texture (car box))
                             #-sbcl (push texture (car box))))))
    (gl-bind-texture +gl-texture-2d+ (texture-name texture))
    ;; The filter of an image may be set at any time, with no change to its pixels.
    (unless (eq (texture-filter texture) (image-filter image))
      (let ((filter (if (eq (image-filter image) :nearest) +gl-nearest+ +gl-linear+)))
        (gl-tex-parameter-i +gl-texture-2d+ +gl-texture-min-filter+ filter)
        (gl-tex-parameter-i +gl-texture-2d+ +gl-texture-mag-filter+ filter))
      (setf (texture-filter texture) (image-filter image)))
    (unless (= (texture-version texture) (image-version image))
      (gl-tex-parameter-i +gl-texture-2d+ +gl-texture-wrap-s+ +gl-clamp-to-edge+)
      (gl-tex-parameter-i +gl-texture-2d+ +gl-texture-wrap-t+ +gl-clamp-to-edge+)
      (cffi:with-pointer-to-vector-data (pixels (image-pixels image))
        (gl-tex-image-2d +gl-texture-2d+ 0 +gl-rgba8+ (image-width image) (image-height image) 0
                         +gl-rgba+ +gl-unsigned-int-8-8-8-8+ pixels))
      (setf (texture-version texture) (image-version image)))
    texture))

(defun framebuffer (desktop canvas)
  "What to bind to draw on CANVAS, or if it is nil, on the window."
  (if (null canvas)
      0
      (let ((texture (image-on-card desktop canvas)))
        (or (texture-framebuffer texture)
            (let ((framebuffer (gl-name #'gl-gen-framebuffers)) (depth (gl-name #'gl-gen-renderbuffers)))
              (gl-bind-renderbuffer +gl-renderbuffer+ depth)
              (gl-renderbuffer-storage +gl-renderbuffer+ +gl-depth-component24+
                                       (image-width canvas) (image-height canvas))
              (gl-bind-framebuffer +gl-framebuffer+ framebuffer)
              (gl-framebuffer-texture-2d +gl-framebuffer+ +gl-color-attachment0+ +gl-texture-2d+
                                         (texture-name texture) 0)
              (gl-framebuffer-renderbuffer +gl-framebuffer+ +gl-depth-attachment+ +gl-renderbuffer+ depth)
              (push (tg:make-weak-pointer canvas) (desktop-canvases desktop))
              (setf (texture-depth texture) depth
                    (texture-framebuffer texture) framebuffer))))))

;;; Drawing.

(defun upload (target buffer vector count)
  "Hand the first COUNT elements of VECTOR, of 4 octets each, to BUFFER."
  (gl-bind-buffer target buffer)
  (cffi:with-pointer-to-vector-data (data vector)
    (gl-buffer-data target (* 4 count) data +gl-stream-draw+)))

(defun set-blend (mode)
  (ecase mode
    (:alpha (gl-blend-func-separate +gl-src-alpha+ +gl-one-minus-src-alpha+ +gl-one+ +gl-one-minus-src-alpha+))
    (:add (gl-blend-func-separate +gl-src-alpha+ +gl-one+ +gl-one+ +gl-one+))
    ;; With the colour multiplied by its alpha, which the shader does, a clear source changes nothing.
    (:multiply (gl-blend-func-separate +gl-dst-color+ +gl-one-minus-src-alpha+ +gl-zero+ +gl-one+))
    (:replace (gl-blend-func-separate +gl-one+ +gl-zero+ +gl-one+ +gl-zero+))))

(defvar *blank-image* (make-image 1 1 :color +white+))

(defun draw-command (desktop command width height density)
  "Draw COMMAND. WIDTH and HEIGHT are of the window, in its own units."
  (let* ((state (command-state command)) (canvas (state-canvas state)) (matrix (state-projection state))
         (pixel-width (if canvas (image-width canvas) (desktop-pixel-width desktop)))
         (pixel-height (if canvas (image-height canvas) (desktop-pixel-height desktop)))
         (width (if canvas pixel-width width)) (height (if canvas pixel-height height))
         (density (if canvas 1.0 density))
         (left (if canvas 0 (desktop-left desktop))) (bottom (if canvas 0 (desktop-bottom desktop))))
    (gl-bind-framebuffer +gl-framebuffer+ (framebuffer desktop canvas))
    (gl-viewport left bottom pixel-width pixel-height)
    (cond ((state-clip state)
           (destructuring-bind (x0 y0 x1 y1)
               (loop for x in (state-clip state) for limit in (list pixel-width pixel-height pixel-width pixel-height)
                     collect (clamp (round (* density x)) 0 limit))
             (gl-enable +gl-scissor-test+)
             ;; A canvas is kept with its top row first, as images are.
             (gl-scissor (+ left x0) (+ bottom (if canvas y0 (- pixel-height y1))) (- x1 x0) (- y1 y0))))
          (t (gl-disable +gl-scissor-test+)))
    (cond ((state-clear state)
           (let ((color (state-clear state)))
             (unless canvas (setf (desktop-ground desktop) color))
             (gl-clear-color (/ (red color) 255.0) (/ (green color) 255.0) (/ (blue color) 255.0) (/ (alpha color) 255.0))
             (gl-clear (logior +gl-color-buffer-bit+ +gl-depth-buffer-bit+))))
          ((plusp (command-count command))
           (let* ((image (or (state-image state) *blank-image*))
                  (program (shader-program-for desktop (or (state-shader state) *plain-shader*))))
             (image-on-card desktop image)
             (if matrix (gl-enable +gl-depth-test+) (gl-disable +gl-depth-test+))
             (set-blend (state-blend state))
             (gl-use-program (program-name program))
             (let ((matrix (or matrix (mat4-orthographic 0 width height 0 -1 1))))
               (set-uniform program "matrix" (if canvas (mat4* (mat4-scale 1 -1 1) matrix) matrix)))
             (set-uniform program "image_size" (list (image-width image) (image-height image)))
             (set-uniform program "raclette_multiply" (if (eq (state-blend state) :multiply) 1 0))
             (when (state-shader state)
               (set-uniform program "time" (- (now) (desktop-opened desktop)))
               (set-uniform program "resolution" (list width height))
               (set-uniforms program (state-uniforms state)))
             (gl-draw-elements (if (state-lines state) +gl-lines+ +gl-triangles+) (command-count command)
                               +gl-unsigned-int+ (cffi:make-pointer (* 4 (command-start command)))))))
    ;; The card now has a newer picture than the image has, and keeps it:
    ;; CANVAS-IMAGE reads it, and the image gets it when the window closes.
    (when canvas (setf (texture-version (image-texture canvas)) (image-version canvas)))))

(defmethod backend-draw ((desktop desktop) list width height)
  (with-foreign-floats ()
    (free-garbage desktop)
    (gl-enable +gl-blend+)
    (gl-bind-vertex-array (desktop-vertex-array desktop))
    (destructuring-bind (floats colors indices) (desktop-buffers desktop)
      (upload +gl-array-buffer+ floats (draw-list-floats list) (* 5 (draw-list-vertex-count list)))
      (upload +gl-array-buffer+ colors (draw-list-colors list) (draw-list-vertex-count list))
      (upload +gl-element-array-buffer+ indices (draw-list-indices list) (draw-list-index-count list)))
    (loop for command across (draw-list-commands list)
          do (draw-command desktop command width height (draw-list-density list)))))

(defmethod backend-show ((desktop desktop))
  (with-foreign-floats ()
    (gl-bind-framebuffer +gl-framebuffer+ 0)
    (swap-native-window desktop)))

(defmethod backend-read ((desktop desktop) canvas)
  (with-foreign-floats ()
    (let* ((width (if canvas (image-width canvas) (desktop-pixel-width desktop)))
           (height (if canvas (image-height canvas) (desktop-pixel-height desktop)))
           (image (make-image width height)))
      (gl-bind-framebuffer +gl-framebuffer+ (framebuffer desktop canvas))
      (cffi:with-pointer-to-vector-data (pixels (image-pixels image))
        (gl-read-pixels (if canvas 0 (desktop-left desktop)) (if canvas 0 (desktop-bottom desktop)) width height +gl-rgba+ +gl-unsigned-int-8-8-8-8+ pixels))
      (if canvas
          image
          ;; A window has its bottom row first, and need not be opaque.
          (map-image (lambda (color) (logior color 255)) (flip-image image :vertical t))))))

(defun keep-canvases (desktop)
  "Bring back what is on the canvases from the graphics card, before it is gone."
  (dolist (pointer (desktop-canvases desktop))
    (let ((canvas (tg:weak-pointer-value pointer)))
      (when canvas (replace (image-pixels canvas) (image-pixels (backend-read desktop canvas)))))))

(defmethod backend-close ((desktop desktop))
  (with-foreign-floats ()
    (keep-canvases desktop)
    (close-native-window desktop)))
