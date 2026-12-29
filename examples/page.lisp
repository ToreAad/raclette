;;;; Page: raclette.layout, for programs that are to look like nothing but
;;;; themselves. Boxes grow, shrink and wrap as the window is resized. Every size
;;;; and place here follows from the boxes; none is worked out by hand.

(defpackage #:raclette-examples.page
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:lay #:raclette.layout))
  (:export #:main #:frame))
(in-package #:raclette-examples.page)

(defvar *paper* #xFBF7F0FF)
(defvar *ink* #x3B2A20FF)
(defvar *soft* #x8A7565FF)
(defvar *cheese* #xF2A93BFF)
(defvar *line* #xE8DDCFFF)

(defvar *articles*
  '(("Melting"
     "Heat the cheese until its surface runs. Scrape it over potatoes while it is soft, and eat at once: it does not wait.")
    ("Potatoes" "Small, waxy, boiled in their skins with a good deal of salt. Keep them warm in a cloth.")
    ("Beside it" "Gherkins and pickled onions, for sharpness. Dried meat if you like, and black pepper.")
    ("Afterwards" "The crust that is left on the pan is called la religieuse, and is shared between those who stayed longest.")
    ("Keeping" "Wrap what is left of the wheel in paper, not plastic. It likes a cool cellar and a little damp.")
    ("Wine" "White and dry, or tea. Cold water is said to be unwise, but no one has shown why.")))
(defvar *chosen* 0)

(defun menu-entry (index title)
  (lay:box (:id (list :entry index) :width :grow :padding '(14 9) :radius 8
            :background (cond ((= index *chosen*) *cheese*) ((lay:hovered-p) *line*)))
    (when (lay:hovered-p) (rl:set-cursor :pointer))
    (when (lay:clicked-p) (setf *chosen* index))
    (lay:text title :size 16 :color *ink*)))

(defun sidebar ()
  (lay:box (:direction :column :width 210 :height :grow :padding 16 :gap 4 :background rl:+white+
            :border (list 1 *line*) :radius 12)
    (lay:text "raclette" :size 26 :color *ink*)
    (lay:box (:height 10))
    (loop for (title) in *articles* for i from 0 do (menu-entry i title))
    (lay:box (:height :grow))           ; pushes what follows to the bottom
    (lay:text "Set with raclette.layout" :size 12 :color *soft*)))

(defun badge (text)
  "A little sign that floats over the corner of the box it is in."
  (lay:box (:float '(:x 8 :y -8 :at (:right :top) :point (:right :top) :clip t) :padding '(9 3) :radius 10 :background *cheese*)
    (lay:text text :size 12 :color *ink*)))

(defun card (index title body chosen)
  (lay:box (:id (list :card index) :direction :column :width '(:grow 180) :height :grow :padding 18 :gap 8 :radius 12 :background rl:+white+
            :border (if chosen (list 2 *cheese*) (list 1 *line*)))
    (when (lay:clicked-p) (setf *chosen* index))
    (lay:text title :size 19 :color *ink*)
    (lay:text body :size 15 :color *soft*)
    (when chosen (badge "reading"))))

(defun wheel (x y width height)
  "A wheel of cheese with a slice gone: boxes can hold any drawing."
  (let ((r (* 0.42 height)) (cx (+ x (/ width 2))) (cy (+ y (/ height 2))))
    (rl:draw-circle cx cy r *cheese* :start 30 :end 320)
    (rl:draw-circle cx cy r #xC97F1FFF :start 30 :end 320 :outline 6)))

(defun narrow-p () (< (rl:window-width) 560))

(defun frame ()
  (rl:clear *paper*)
  (lay:with-layout ()
    (lay:box (:width :grow :height :grow :padding (if (narrow-p) 10 20) :gap 20)
      ;; A telephone has no room for it, and there the cards can be chosen themselves.
      (unless (narrow-p) (sidebar))
      (lay:box (:direction :column :width :grow :height :grow :gap 18)
        (lay:box (:width :grow :padding 20 :gap 20 :radius 12 :background #xF6E3C2FF :align-y :center)
          (lay:box (:width (if (narrow-p) 70 110) :height (if (narrow-p) 70 110) :draw #'wheel))
          (lay:box (:direction :column :width :grow :gap 6)
            (lay:text "A dish of few parts" :size (if (narrow-p) 24 30) :color *ink*)
            (lay:text "Cheese, heat and potatoes. What there is to it is how they meet, and that they meet at the right moment."
                      :size 16 :color *ink*)))
        ;; Two cards to a row, or one when the window is narrow.
        (lay:box (:id "cards" :direction :column :width :grow :height :grow :gap 14 :padding '(0 10 10 10) :scroll :y)
          (let ((columns (if (< (rl:window-width) 720) 1 2)))
            (loop for start from 0 below (length *articles*) by columns
                  do (lay:box (:width :grow :gap 14)
                       (loop for i from start below (min (length *articles*) (+ start columns))
                             do (destructuring-bind (title body) (nth i *articles*)
                                  (card i title body (= i *chosen*))))))))))))

(defun main ()
  (rl:run 'frame :title "Page" :width 920 :height 620 :idle t))
