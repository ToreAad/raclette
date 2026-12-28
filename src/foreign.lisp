(in-package #:raclette)

;;; How C is called. SDL is opened when the first window is, not when raclette is
;;; loaded, and its functions are looked up by name at their first call, so
;;; nothing here can keep raclette from loading, or an executable from starting.
;;; Where ECL compiles raclette, C is linked in instead, and ecl/foreign.lisp takes
;;; the place of this file. With SBCL on Android the library is that of the app,
;;; which Java has opened: SDL and OpenGL ES are found through it.

(define-condition no-sdl (error)
  ((names :initarg :names :reader no-sdl-names))
  (:documentation "The SDL3 library was not found.")
  (:report (lambda (condition stream)
             (format stream "The SDL3 library was not found. Looked for:~{~%  ~A~}~%~
Install SDL3 (the package is called libsdl3-0, SDL3 or sdl3), or put the path of ~
the library in the environment variable RACLETTE_SDL3. Drawing on images with ~
WITH-IMAGE works without it."
                     (no-sdl-names condition)))))

(defvar *sdl* nil "The SDL library while it is open.")

#+android
(defun sdl-names () '("libmain.so"))

#-android
(defun sdl-names ()
  "Where SDL may be, the likeliest first."
  (let* ((names #+darwin '("libSDL3.0.dylib" "libSDL3.dylib") #+windows '("SDL3.dll")
                #-(or darwin windows) '("libSDL3.so.0" "libSDL3.so"))
         (chosen (uiop:getenvp "RACLETTE_SDL3")) (program (first (uiop:raw-command-line-arguments)))
         (here (and program (uiop:pathname-directory-pathname (merge-pathnames program (uiop:getcwd)))))
         (source (ignore-errors (asdf:system-source-directory "raclette"))))
    (append (when chosen (list chosen))
            ;; Beside the program, for one that is given to others, and beside raclette.asd, where
            ;; "windows setup" puts it, since Windows has no place of its own for libraries.
            (loop for directory in (remove nil (list here source))
                  append (loop for name in names
                               for path = (probe-file (merge-pathnames name directory))
                               when path collect (uiop:native-namestring path)))
            names
            #+darwin '("/opt/homebrew/lib/libSDL3.0.dylib" "/usr/local/lib/libSDL3.0.dylib"))))

(defun open-sdl ()
  (unless *sdl*
    (let ((names (sdl-names)))
      (setf *sdl* (or (loop for name in names
                              thereis (ignore-errors (cffi:load-foreign-library name)))
                      (error 'no-sdl :names names))))))

;;; Foreign functions. Each remembers its address once it is found.

(defstruct (entry (:constructor %make-entry (name finder)))
  (name "" :type string)
  (finder nil :type symbol)
  (address nil))

(defvar *entries* '())

(defun make-entry (name finder)
  (let ((entry (%make-entry name finder)))
    (push entry *entries*)
    entry))

(defun forget-entries ()
  "Forget the addresses, which hold only while the library is open."
  (dolist (entry *entries*) (setf (entry-address entry) nil)))

(defun find-entry (entry)
  (let ((address (funcall (entry-finder entry) (entry-name entry))))
    (when (or (null address) (cffi:null-pointer-p address))
      (error "The function ~A was not found." (entry-name entry)))
    (setf (entry-address entry) address)))

(defmacro define-foreign ((name foreign-name finder) result &rest arguments)
  "Define NAME to call the C function FOREIGN-NAME, whose address FINDER finds."
  `(defun ,name ,(mapcar #'first arguments)
     (let ((entry (load-time-value (make-entry ,foreign-name ',finder))))
       (cffi:foreign-funcall-pointer (or (entry-address entry) (find-entry entry)) ()
                                     ,@(loop for (name type) in arguments append (list type name))
                                     ,result))))

(defun find-sdl-function (name)
  (cffi:foreign-symbol-pointer name))

(defun find-gl-function (name)
  #-android (sdl-gl-get-proc-address name)
  ;; OpenGL ES has no pixels of 32 bits, so for these two there is ecl/pixels.c.
  #+android (find-sdl-function (if (member name '("glTexImage2D" "glReadPixels") :test #'string=)
                                   (concatenate 'string "raclette_" name)
                                   name)))

(defmacro with-foreign-floats (() &body body)
  "Run BODY, which calls C, with floating point as C has it: overflow and
division by zero are numbers there, not errors."
  #+sbcl `(sb-int:with-float-traps-masked (:overflow :invalid :divide-by-zero :inexact) ,@body)
  #-sbcl `(progn ,@body))

;;; Executables.

(defun forget-sdl ()
  "Before an executable is saved: it opens SDL for itself, where it runs."
  (when *sdl*
    (ignore-errors (cffi:close-foreign-library *sdl*))
    (setf *sdl* nil))
  (forget-entries))

(uiop:register-image-dump-hook 'forget-sdl)
