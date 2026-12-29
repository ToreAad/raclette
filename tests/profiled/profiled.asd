;;; A program with the profiler of SBCL in it. The android check of flake.nix sees that no app is made of it
;;; unless it is asked to be debuggable: see android/image.lisp.

(defsystem "profiled" :depends-on ("raclette" "sb-sprof"))
