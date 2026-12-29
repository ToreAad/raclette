(in-package #:raclette)

;;; Everything drawn becomes triangles in a draw list: a few growing arrays
;;; of numbers, and commands that each say how a run of them is to be drawn.
;;; A renderer turns a draw list into pixels: the graphics card (gl.lisp) or
;;; Lisp alone (software.lisp). Nothing else in raclette knows which.

(defstruct (shader (:constructor make-shader (source)) (:copier nil))
  "What each pixel is coloured by: SOURCE is GLSL with a function

  vec4 effect(vec4 color, sampler2D image, vec2 uv, vec2 position)

where color is the colour drawn with, image and uv say where in the image drawn
this is, and position is the place in the window. The uniforms time (seconds)
and resolution (the size of the window) are there to use; others are declared in
SOURCE and given values by WITH-SHADER. Set SHADER-SOURCE to change it."
  (source "" :type string)
  (program nil))                        ; what the graphics card made of it, see gl.lisp

(document make-shader "A shader from its source: see the type SHADER."
          shader-source "The GLSL of the shader. When it is set, the shader is compiled anew before it is next used.")

(define-condition shader-error (error)
  ((log :initarg :log :reader shader-error-log)
   (source :initarg :source :reader shader-error-source))
  (:documentation "The graphics card did not accept the source of a shader.")
  (:report (lambda (condition stream)
             (format stream "This shader does not compile:~%~A~%~A"
                     (shader-error-log condition) (shader-error-source condition)))))

(defstruct state
  "How triangles are drawn. A state never changes; a new one is made instead,
so two commands with the same state can be told by EQ."
  (image nil :type (or null image))
  (clip nil :type list)                 ; (x0 y0 x1 y1) in window coordinates, or nil
  (projection nil :type (or null mat4)) ; from space to the screen, or nil for the plane
  (canvas nil :type (or null image))    ; what is drawn on, or nil for the window
  (shader nil :type (or null shader))
  (uniforms '() :type list)
  (blend :alpha :type (member :alpha :add :multiply :replace))
  (lines nil :type boolean)             ; pairs of points, not triangles
  (clear nil :type (or null color)))    ; the command clears to this instead

(defstruct (command (:constructor make-command (state start)))
  (state nil :type state)
  (start 0 :type fixnum)                ; the first index
  (count 0 :type fixnum))               ; how many indices

(defstruct (draw-list (:copier nil))
  "Triangles to draw, and how."
  ;; Five numbers for each vertex: x, y, z, and the place in the image, in
  ;; pixels, not in fractions of its size, so that an image can grow.
  (floats (make-f32-vector 4096) :type f32-vector)
  (colors (make-u32-vector 1024) :type u32-vector)
  (indices (make-u32-vector 4096) :type u32-vector)
  (vertex-count 0 :type fixnum)
  (index-count 0 :type fixnum)
  (commands (make-array 16 :adjustable t :fill-pointer 0) :type vector)
  (state (make-state) :type state)      ; for what is drawn next
  (transform (mat4-identity) :type mat4) ; what moves the points drawn next
  (transformed nil :type boolean)       ; false while TRANSFORM moves nothing
  (scale 1.0 :type f32)                 ; how much TRANSFORM enlarges
  (density 1.0 :type f32)               ; pixels to a unit of the window
  (path (make-f32-vector 256) :type f32-vector) ; see shapes.lisp
  (path-count 0 :type fixnum)
  (normals (make-f32-vector 256) :type f32-vector)) ; of the lines of the path, while it is drawn

(defvar *draw-list* (make-draw-list)
  "The draw list that the drawing functions add to.")
(declaim (type draw-list *draw-list*))

(defun reset-draw-list (list &optional (density 1.0))
  "Empty LIST and forget its state."
  (setf (draw-list-vertex-count list) 0
        (draw-list-index-count list) 0
        (fill-pointer (draw-list-commands list)) 0
        (draw-list-state list) (make-state)
        (draw-list-transform list) (mat4-identity)
        (draw-list-transformed list) nil
        (draw-list-scale list) 1.0
        (draw-list-density list) (f32 density)
        (draw-list-path-count list) 0)
  list)

(defun current-command (list)
  "The command that what is drawn next in LIST belongs to."
  (let* ((commands (draw-list-commands list)) (n (fill-pointer commands)) (state (draw-list-state list)))
    (if (and (plusp n) (eq state (command-state (aref commands (1- n)))))
        (aref commands (1- n))
        (let ((command (make-command state (draw-list-index-count list))))
          (vector-push-extend command commands)
          command))))

(defun use-image (list image)
  "Let the triangles drawn next in LIST take their colours from IMAGE."
  (unless (eq image (state-image (draw-list-state list)))
    (let ((state (copy-state (draw-list-state list))))
      (setf (state-image state) image
            (draw-list-state list) state))))

#+ecl
(defmacro with-inline-functions (functions &body body)
  "FLET for ECL, which would make an object of every number it gives to a local function."
  `(macrolet ,(loop for (name parameters . body) in functions
                    collect `(,name (&rest arguments)
                              (list* 'let (mapcar #'list ',parameters arguments) ',body)))
     ,@body))

(defmacro with-geometry ((vertices indices) &body body)
  "Add VERTICES vertices and INDICES indices to *DRAW-LIST*. In BODY,
(vertex x y z u v color) adds a vertex, and (corners i ...) adds indices that
count from the first vertex added here. BODY must add as many as it said."
  (let ((list (gensym "LIST")) (at (gensym "AT")) (end (gensym "END")) (base (gensym "BASE"))
        (floats (gensym "FLOATS")) (colors (gensym "COLORS")) (index-vector (gensym "INDICES"))
        (m (gensym "M")) (transformed (gensym "TRANSFORMED")) (command (gensym "COMMAND"))
        (nv (gensym "NV")) (ni (gensym "NI")))
    `(let* ((,list *draw-list*) (,nv ,vertices) (,ni ,indices)
            (,base (draw-list-vertex-count ,list)) (,at ,base) (,end (draw-list-index-count ,list))
            (,command (current-command ,list))
            (,floats (setf (draw-list-floats ,list)
                           (grown (draw-list-floats ,list) (* 5 (+ ,base ,nv)))))
            (,colors (setf (draw-list-colors ,list) (grown (draw-list-colors ,list) (+ ,base ,nv))))
            (,index-vector (setf (draw-list-indices ,list) (grown (draw-list-indices ,list) (+ ,end ,ni))))
            (,m (draw-list-transform ,list)) (,transformed (draw-list-transformed ,list)))
       (declare (type index ,at ,end ,base ,nv ,ni)
                (type f32-vector ,floats) (type u32-vector ,colors ,index-vector) (type mat4 ,m))
       (#+ecl with-inline-functions #-ecl flet
              ((vertex (x y z u v color)
                (declare (type single-float x y z u v) (type color color))
                (let ((at (* 5 ,at)))
                  (if ,transformed
                      (multiple-value-bind (x y z) (%transform ,m x y z)
                        (setf (aref ,floats at) x (aref ,floats (+ at 1)) y (aref ,floats (+ at 2)) z))
                      (setf (aref ,floats at) x (aref ,floats (+ at 1)) y (aref ,floats (+ at 2)) z))
                  (setf (aref ,floats (+ at 3)) u (aref ,floats (+ at 4)) v
                        (aref ,colors ,at) color)
                  (incf ,at)))
              (corner (i)
                (declare (type index i))
                (setf (aref ,index-vector ,end) (+ ,base i))
                (incf ,end)))
         #-ecl (declare (ignorable #'vertex #'corner) (inline corner))
         (macrolet ((corners (&rest indices)
                      `(progn ,@(loop for i in indices collect `(corner ,i)))))
           ,@body))
       (setf (draw-list-vertex-count ,list) ,at
             (command-count ,command) (+ (command-count ,command) (- ,end (draw-list-index-count ,list)))
             (draw-list-index-count ,list) ,end)
       nil)))

(defun append-draw-list (list other)
  "Add everything in the draw list OTHER to the end of LIST."
  (let* ((base (draw-list-vertex-count list)) (start (draw-list-index-count list))
         (nv (draw-list-vertex-count other)) (ni (draw-list-index-count other))
         (from (draw-list-indices other)))
    (declare (type index base start nv ni) (type u32-vector from))
    (setf (draw-list-floats list) (grown (draw-list-floats list) (* 5 (+ base nv)))
          (draw-list-colors list) (grown (draw-list-colors list) (+ base nv))
          (draw-list-indices list) (grown (draw-list-indices list) (+ start ni)))
    (replace (draw-list-floats list) (draw-list-floats other) :start1 (* 5 base) :end2 (* 5 nv))
    (replace (draw-list-colors list) (draw-list-colors other) :start1 base :end2 nv)
    (let ((to (draw-list-indices list)))
      (declare (type u32-vector to))
      (dotimes (i ni)
        (setf (aref to (+ start i)) (+ base (the index (aref from i))))))
    (loop for command across (draw-list-commands other)
          do (let ((copy (make-command (command-state command) (+ start (command-start command)))))
               (setf (command-count copy) (command-count command))
               (vector-push-extend copy (draw-list-commands list))))
    (setf (draw-list-vertex-count list) (+ base nv)
          (draw-list-index-count list) (+ start ni))
    list))

;;; Moving what has been drawn. A user interface often learns where a thing
;;; goes only from what it draws after it.

(defun vertex-count ()
  "How many vertices have been drawn: a mark for MOVE-VERTICES."
  (draw-list-vertex-count *draw-list*))

(defun move-vertices (start dx dy)
  "Move everything drawn since the mark START by DX, DY."
  (let ((floats (draw-list-floats *draw-list*)) (dx (f32 dx)) (dy (f32 dy)))
    (declare (type f32-vector floats) (type single-float dx dy) (type index start))
    (loop for i of-type fixnum from (* 5 start) below (* 5 (vertex-count)) by 5
          do (incf (aref floats i) dx)
             (incf (aref floats (1+ i)) dy))))

;;; Changing how things are drawn, for the extent of a body of code.

(defun call-with-state (function changes)
  "Call FUNCTION with the plist CHANGES made to the state of *DRAW-LIST*."
  (let* ((list *draw-list*) (before (draw-list-state list)) (state (copy-state before)))
    (loop for (name value) on changes by #'cddr
          do (ecase name
               (:clip (setf (state-clip state) value))
               (:projection (setf (state-projection state) value))
               (:canvas (setf (state-canvas state) value))
               (:shader (setf (state-shader state) value))
               (:uniforms (setf (state-uniforms state) value))
               (:blend (setf (state-blend state) value))
               (:lines (setf (state-lines state) value))))
    (setf (draw-list-state list) state)
    (unwind-protect (funcall function)
      (setf (draw-list-state list) before))))

(defmacro with-state ((&rest changes) &body body)
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-state #'body (list ,@changes))))

(defmacro with-blend ((mode) &body body)
  "Draw BODY mixed with what is there by MODE: :ALPHA (over it, the usual way),
:ADD (as light), :MULTIPLY (as a filter, which lets through all where it is clear) or :REPLACE,
which puts what is drawn there instead, also where that is clear."
  `(with-state (:blend ,mode) ,@body))

(defmacro with-shader ((shader &rest uniforms) &body body)
  "Colour what BODY draws by SHADER. UNIFORMS are names and values, as in
(with-shader (glow :strength 0.5 :center '(10 20)) ...): numbers, lists of two to
four numbers, vec3s and matrices; they last as long as BODY. Offscreen windows draw as if without it."
  `(with-state (:shader ,shader :uniforms (list ,@uniforms)) ,@body))

(defun current-clip ()
  "What is drawn next is seen only inside this: a list (x0 y0 x1 y1), or nil for
everywhere."
  (state-clip (draw-list-state *draw-list*)))

(defun intersect-clips (a b)
  "The clip that is inside both A and B, lists (x0 y0 x1 y1) or nil for everywhere."
  (cond ((null a) b)
        ((null b) a)
        (t (destructuring-bind (ax0 ay0 ax1 ay1) a
             (destructuring-bind (bx0 by0 bx1 by1) b
               (let ((x0 (max ax0 bx0)) (y0 (max ay0 by0)))
                 (list x0 y0 (max x0 (min ax1 bx1)) (max y0 (min ay1 by1)))))))))

(defun clip-to (x y width height)
  "The present clip of *DRAW-LIST*, narrowed to the rectangle given. A clip is upright: of a rectangle
that is turned, it is the upright one around it."
  (with-f32 (x y width height)
    (let ((m (draw-list-transform *draw-list*)) (x0 1e30) (y0 1e30) (x1 -1e30) (y1 -1e30))
      (loop for (cx cy) in (list (list x y) (list (+ x width) y) (list x (+ y height)) (list (+ x width) (+ y height)))
            do (multiple-value-bind (px py) (%transform m cx cy 0.0)
                 (setf x0 (min x0 px) y0 (min y0 py) x1 (max x1 px) y1 (max y1 py))))
      (intersect-clips (current-clip) (list x0 y0 x1 y1)))))

(defmacro with-clip ((x y width height) &body body)
  "Draw BODY only inside the rectangle, and inside any WITH-CLIP around this one. Under a rotation it
is the upright rectangle around the one given."
  `(with-state (:clip (clip-to ,x ,y ,width ,height)) ,@body))

(defun call-with-transform (function matrix)
  (let* ((list *draw-list*) (before (draw-list-transform list))
         (transformed (draw-list-transformed list)) (scale (draw-list-scale list))
         (m (if transformed (mat4* before matrix) matrix)))
    (setf (draw-list-transform list) m
          (draw-list-transformed list) t
          (draw-list-scale list)
          (sqrt (abs (- (* (aref m 0) (aref m 5)) (* (aref m 1) (aref m 4))))))
    (unwind-protect (funcall function)
      (setf (draw-list-transform list) before
            (draw-list-transformed list) transformed
            (draw-list-scale list) scale))))

(defmacro with-matrix ((matrix) &body body)
  "Draw BODY with every point moved by MATRIX first. These nest: the inner
matrix acts before the outer one."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-transform #'body ,matrix)))

(defun transform-matrix (x y rotation scale)
  (let ((m (mat4-translate x y 0)))
    (unless (zerop rotation) (setf m (mat4* m (mat4-rotate rotation (vec3 0 0 1)))))
    (unless (eql scale 1) (setf m (mat4* m (mat4-scale scale scale 1))))
    m))

(defmacro with-transform ((&key (x 0) (y 0) (rotation 0) (scale 1)) &body body)
  "Draw BODY scaled by SCALE, then turned clockwise by ROTATION degrees, then
moved by X, Y."
  `(with-matrix ((transform-matrix ,x ,y ,rotation ,scale)) ,@body))

;;; Clearing, and drawing on canvases.

(defun clear (color)
  "Fill the window, or the canvas being drawn on, with COLOR."
  (let* ((list *draw-list*) (before (draw-list-state list)))
    (setf (draw-list-state list)
          (make-state :canvas (state-canvas before) :clear color :clip (state-clip before)))
    (current-command list)
    (setf (draw-list-state list) before)))

(defstruct (canvas (:include image) (:constructor %make-canvas (width height pixels filter)))
  "An image to draw on: see MAKE-CANVAS.")

(defun make-canvas (width height &key (filter :linear))
  "A canvas: an image that WITH-CANVAS draws on, and that is itself drawn with
DRAW-IMAGE. It keeps what is on it from one frame to the next.

While a window is open on the desktop, what is drawn on a canvas is on the
graphics card, and the canvas's own pixels are not kept in step: read it with
CANVAS-IMAGE, not PIXEL, and do not set its pixels, since TOUCH would put those
in place of what was drawn. When the window closes, the pixels are brought up
to date."
  (%make-canvas width height (make-u32-vector (* width height)) filter))

(defmacro with-canvas ((canvas) &body body)
  "Draw BODY on CANVAS instead of the window. The canvas has its own
coordinates, with 0, 0 in its top left corner."
  `(flet ((body () ,@body))
     (declare (dynamic-extent #'body))
     (call-with-canvas #'body ,canvas)))

(defun call-with-canvas (function canvas)
  (let* ((list *draw-list*) (transform (draw-list-transform list))
         (transformed (draw-list-transformed list)) (scale (draw-list-scale list))
         (density (draw-list-density list)))
    (setf (draw-list-transform list) (mat4-identity)
          (draw-list-transformed list) nil
          (draw-list-scale list) 1.0
          (draw-list-density list) 1.0)
    (unwind-protect (with-state (:canvas canvas :clip nil :projection nil) (funcall function))
      (setf (draw-list-transform list) transform
            (draw-list-transformed list) transformed
            (draw-list-scale list) scale
            (draw-list-density list) density))))
