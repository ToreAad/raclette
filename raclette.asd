(asdf:defsystem "raclette"
  :description "Native windows, drawing, user interfaces and layout in Common Lisp, from the ground up"
  :version "0.1.0"
  :author "Tore Aadland"
  :license "MIT"
  :depends-on ("cffi" "trivial-garbage" "bordeaux-threads")
  :serial t
  :pathname "src/"
  :components ((:file "package")
               (:file "base")
               (:file "color")
               (:file "geometry")
               ;; Pictures and what they are made of
               (:file "image")
               (:file "deflate")
               (:file "png")
               (:file "draw-list")
               (:file "atlas")
               (:file "shapes")
               (:file "truetype")
               (:file "font")
               (:file "software")
               ;; The window
               (:file "input")
               (:file "sound")
               (:file "window")
               (:file "models")
               (:file "foreign")
               (:file "sdl")
               (:file "gl")
               (:file "own-loop")
               ;; What is built on it
               (:module "ui"
                :serial t
                :components ((:file "style") (:file "core") (:file "pane") (:file "dock") (:file "keys") (:file "drag") (:file "select") (:file "edit")
                             (:file "widgets") (:file "menu") (:file "table") (:file "plot") (:file "inspect") (:file "demo")))
               (:file "layout"))
  :in-order-to ((asdf:test-op (asdf:test-op "raclette/tests"))))

(asdf:defsystem "raclette/tests"
  :description "Tests of raclette; they need neither a screen nor SDL"
  :license "MIT"
  :depends-on ("raclette" "raclette/examples" "fiveam")
  :pathname "tests/"
  :serial t
  :components ((:file "tests") (:file "documents"))
  :perform (asdf:test-op (operation system)
             (unless (uiop:symbol-call '#:fiveam '#:run! (uiop:find-symbol* '#:raclette '#:raclette-tests))
               (error "Some tests failed."))))

(asdf:defsystem "raclette/examples"
  :description "Programs to learn raclette from; each is one file"
  :license "MIT"
  :depends-on ("raclette" (:feature :sbcl "sb-introspect"))
  :pathname "examples/"
  :components ((:file "hello") (:file "shapes") (:file "bricks") (:file "paint") (:file "space") (:file "shader")
               (:file "widgets") (:file "tasks") (:file "page") (:file "sounds") (:file "signals") (:file "gallery")
               (:file "workbench" :if-feature :sbcl)))
