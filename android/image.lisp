;;;; Load raclette, and a program that uses it, into the SBCL of this machine, and save the core
;;;; that android/raclette.c starts on a telephone, for nix/android.nix. That SBCL is made for
;;;; Linux on the processor of the telephone, and runs here in an emulator if ours is another.
;;;;
;;;;   sbcl --script android/image.lisp -- CORE ASD SYSTEM [ASD SYSTEM]...
;;;;
;;;; Run it twice, first with - as the CORE, which only compiles. What the compiler leaves behind
;;;; would make the core, and the memory it takes on the telephone, several times as large.

(require :asdf)

;; SBCL 2.6.9 has a mistake on ARM, where C leaves anything at all in the upper half of a register that it
;; returns 32 bits in: SBCL takes it for a part of the number. It clears that half only if it believes that the
;; whole register is the result, which this tells it, as SBCL itself does on other processors.
#+arm64
(let* ((class (sb-alien::alien-type-class (sb-alien-internals:parse-alien-type 'sb-alien:int nil)))
       (usual (sb-alien::alien-type-class-alien-rep class)))
  (setf (sb-alien::alien-type-class-alien-rep class)
        (lambda (type context)
          (if (eq context :result)
              (list (if (sb-alien::alien-integer-type-signed type) 'signed-byte 'unsigned-byte) 64)
              (funcall usual type context)))))

;; Garbage is collected often, so that little is spread over the memory that is saved.
(setf (sb-ext:bytes-consed-between-gcs) (* 4 1024 1024))

(destructuring-bind (core &rest systems) (rest (member "--" sb-ext:*posix-argv* :test #'string=))
  (loop for (asd) on systems by #'cddr do (asdf:load-asd (truename asd)))
  (asdf:initialize-source-registry)
  ;; Other libraries have not heard of :ANDROID, or mean another Lisp by it, so it comes after them.
  (dolist (name (asdf:system-depends-on (asdf:find-system "raclette"))) (asdf:load-system name))
  (pushnew :android *features*)
  (asdf:load-system "raclette")
  (load (compile-file "android/program.lisp"))
  (loop for (nil system) on systems by #'cddr do (asdf:load-system system))
  (when (equal core "-") (sb-ext:exit))

  ;; On the telephone the program begins in the directory that its files are in, so they are
  ;; found from there; and ASDF must not look for the systems again.
  (let ((here (uiop:getcwd)))
    (dolist (name (asdf:already-loaded-systems))
      (let* ((system (asdf:find-system name)) (source (asdf:system-source-file system)))
        (when (and source (uiop:subpathp source here))
          (setf (slot-value system 'asdf/component:source-file) (uiop:enough-pathname source here)))
        (asdf:register-immutable-system system))))
  ;; SBCL 2.6.9 has a mistake in what processors without AVX2 use, such as that of the emulator: it
  ;; writes a string of 16 characters or more to a stream for ever. This leaves such strings to the
  ;; slow way. SBCL puts its fast functions in when it starts, and takes them out when it is saved.
  #+x86-64
  (flet ((leave-it (start end string buffer) (declare (ignore end string buffer)) (values start -1)))
    (let ((kept (assoc 'sb-vm::character-string-to-utf8 sb-vm::*previous-cpu-routines*)))
      (if kept
          (setf (cdr kept) #'leave-it)
          (setf (sb-kernel:%symbol-function 'sb-vm::character-string-to-utf8) #'leave-it))))
  (uiop:call-image-dump-hook)
  (setf *default-pathname-defaults* #p""
        sb-ext:*init-hooks* (list (uiop:find-symbol* '#:prepare-sbcl '#:raclette)))
  (sb-ext:save-lisp-and-die core :compression 19
                           :callable-exports (list (uiop:find-symbol* '#:raclette-start '#:raclette))))
