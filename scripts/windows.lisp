;;;; Get ready to load raclette on Windows, where there is no Nix: the Lisp libraries come from
;;;; Quicklisp, in its usual place, and it is installed there if it is not. scripts/windows.ps1
;;;; loads this first.

(require :asdf)

(let* ((home (merge-pathnames "quicklisp/" (user-homedir-pathname)))
       (setup (merge-pathnames "setup.lisp" home)))
  (cond ((probe-file setup) (load setup))
        (t (let ((installer (merge-pathnames "raclette-quicklisp.lisp" (uiop:temporary-directory))))
             (format t "Installing Quicklisp in ~A~%" (uiop:native-namestring home))
             ;; Windows has had curl since 2018. Quicklisp signs what it fetches afterwards.
             (uiop:run-program (list "curl.exe" "-fsSL" "-o" (uiop:native-namestring installer)
                                     "https://beta.quicklisp.org/quicklisp.lisp")
                               :error-output :interactive)
             (load installer)
             (delete-file installer)
             (uiop:symbol-call '#:quicklisp-quickstart '#:install :path home)))))

(asdf:initialize-source-registry
 `(:source-registry (:tree ,(uiop:pathname-parent-directory-pathname (uiop:pathname-directory-pathname *load-truename*)))
                    :inherit-configuration))
(uiop:symbol-call '#:ql '#:quickload '("cffi" "trivial-garbage" "bordeaux-threads" "fiveam") :silent t)
;; Only dev.lisp loads Slynk, so here it is only fetched.
(uiop:symbol-call '#:ql-dist '#:ensure-installed (uiop:symbol-call '#:ql-dist '#:find-system "slynk"))
