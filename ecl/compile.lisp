;;;; Compile raclette, and programs that use it, to WebAssembly or for Android with the ECL
;;;; of this machine, for nix/web.nix or nix/android.nix to link.
;;;;
;;;;   ecl --norc --load ecl/compile.lisp -- PLACE TARGET-INFO OUT-DIRECTORY ASD SYSTEM [ASD SYSTEM]...
;;;;
;;;; PLACE is web or android, and TARGET-INFO is target-info.lsp of ECL for it
;;;; (nix/ecl-wasm.nix, nix/ecl-android.nix). The files of each SYSTEM are found in its ASD
;;;; file, compiled to objects, and loaded here as well, so that later files see their
;;;; macros. The result is OUT-DIRECTORY/libraclette-lisp.a, with the function
;;;; init_raclette_lisp.

(require :cmp)

(defvar *place* (second (member "--" ext:*command-args* :test #'string=)))

;; What a macro expands to depends on it, and macros are expanded here.
(when (string= *place* "android") (pushnew :android *features*))

(defun files-instead (name)
  "What takes the place of the file NAME of raclette: a list of files, or T for itself."
  (if (string= *place* "android")
      (cond ((equal name "foreign") '("ecl/foreign"))
            ((equal name "own-loop") '("src/own-loop" "android/program"))
            (t t))
      (cond ((equal name "foreign") '("ecl/foreign"))
            ((equal name "sdl") '("web/window"))
            ((equal name "own-loop") '()) ; a page has a loop already
            (t t))))

(ext:package-lock "FFI" nil)
(defun load-here (source)
  "Load SOURCE into this ECL, which wants its macros and structures but cannot run its C."
  (let ((names '(ffi:clines ffi:c-inline)))
    (let ((before (mapcar #'macro-function names)))
      (dolist (name names)
        (setf (macro-function name) (lambda (form environment) (declare (ignore form environment)) nil)))
      (unwind-protect (load source)
        (loop for name in names for function in before
              do (if function (setf (macro-function name) function) (fmakunbound name)))))))

(defun files (component directory)
  "The source files of COMPONENT, a component of a system."
  (destructuring-bind (kind name &key pathname components ((:if-feature feature) nil conditional) &allow-other-keys)
      component
    (cond ((and conditional (not (member feature *features*))) '())
          ((eq kind :file)
           (let ((files (if (equal directory "src/") (files-instead name) t)))
             (if (eq files t) (list (concatenate 'string directory name)) files)))
          (t (let ((directory (concatenate 'string directory (or pathname (format nil "~A/" name)))))
               (loop for component in components append (files component directory)))))))

(defun definitions (asd)
  "The systems defined in the file ASD, each a list of its name and options."
  (with-open-file (in asd)
    (let ((*package* (find-package "ASDF")))
      (loop for form = (read in nil) while form
            when (string= (first form) "DEFSYSTEM") collect (rest form)))))

(defun system-files (system definitions directory)
  "The source files of SYSTEM, one of DEFINITIONS, after those of the others there that it depends on.
raclette itself is compiled apart."
  (let ((options (rest (or (assoc system definitions :test #'equal) (error "There is no system ~A." system))))
        (files '()))
    (dolist (other (getf options :depends-on))
      (when (and (stringp other) (string/= other "raclette") (assoc other definitions :test #'equal))
        (setf files (append files (system-files other definitions directory)))))
    (remove-duplicates (append files (files (list* :module system :pathname (getf options :pathname "") options)
                                            directory))
                       :test #'equal :from-end t)))

(destructuring-bind (target-info out &rest systems) (cddr (member "--" ext:*command-args* :test #'string=))
  (let ((target (c:read-target-info target-info)) (objects '()))
    (flet ((build (file safety)
             (proclaim `(optimize (speed 2) (debug 0) (safety ,safety)))
             (let ((source (concatenate 'string file ".lisp"))
                   (object (format nil "~A/~A.o" out (substitute #\- #\/ (string-left-trim "./" file)))))
               (unless (compile-file source :target target :system-p t :output-file object
                                     :c-file (and (ext:getenv "RACLETTE_KEEP_C") t))
                 (error "~A could not be compiled." source))
               (push object objects)
               (load-here source))))
      (build "ecl/shims" 1)
      (loop for (asd system) on systems by #'cddr
            ;; ECL believes a declaration only without safety: else it asks of each
            ;; vector it is given whether it has the type declared, and that is most
            ;; of a frame. What raclette declares has been tried in SBCL, which
            ;; checks it all. The programs that use raclette are compiled with checks.
            do (dolist (file (system-files system (definitions asd)
                                              (namestring (make-pathname :name nil :type nil :defaults asd))))
                 (build file (if (equal system "raclette") 0 1)))))
    (with-compilation-unit (:target target)
      (c:build-static-library (format nil "~A/raclette-lisp" out)
                              :lisp-files (reverse objects) :init-name "init_raclette_lisp"))))
(ext:quit 0)
