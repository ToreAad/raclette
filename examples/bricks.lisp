;;;; Bricks: a whole little game, with keyboard, mouse, sound and a score.
;;;;
;;;; The state is a structure in a variable, so it can be looked at and changed
;;;; from the REPL while the game runs: try
;;;; (setf (ball-dx (game-ball *game*)) 900).

(defpackage #:raclette-examples.bricks
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette))
  (:export #:main #:frame))
(in-package #:raclette-examples.bricks)

(defconstant +width+ 800)
(defconstant +height+ 500)

;;; Sounds are made here and need no files. They can be made before there is a
;;; window, like images and fonts.
(defvar *hit-sound* (rl:tone 520 0.06 :shape :triangle))
(defvar *break-sound* (rl:tone 700 0.09 :shape :square :volume 0.15 :slide 2500))
(defvar *lose-sound* (rl:tone 300 0.5 :shape :saw :volume 0.25 :slide -450))

(defstruct ball (x 400.0) (y 400.0) (dx 220.0) (dy -300.0))
(defstruct brick x y color)
(defstruct game
  (ball (make-ball))
  (paddle 400.0)                        ; the middle of it
  (bricks '())
  (score 0)
  (lives 3)
  (state :ready))                       ; :ready, :playing, :won or :lost

(defconstant +brick-width+ 72)
(defconstant +brick-height+ 22)
(defconstant +paddle-width+ 110)
(defconstant +paddle-y+ 460)
(defconstant +radius+ 8)

(defun new-game ()
  (make-game :bricks (loop for row below 6
                           append (loop for column below 10
                                        collect (make-brick :x (+ 22 (* column 76)) :y (+ 60 (* row 26))
                                                            :color (rl:hsv (* row 45) 0.65 0.95))))))

(defvar *game* (new-game))

(defun move-paddle (game)
  "The arrow keys move the paddle, and so does the mouse."
  (let ((speed (* 560 (rl:frame-time))))
    (when (rl:key-down-p :left) (decf (game-paddle game) speed))
    (when (rl:key-down-p :right) (incf (game-paddle game) speed))
    (unless (zerop (rl:mouse-dx)) (setf (game-paddle game) (rl:mouse-x)))
    (setf (game-paddle game) (rl:clamp (game-paddle game) (/ +paddle-width+ 2) (- +width+ (/ +paddle-width+ 2))))))

(defun lose-ball (game)
  (rl:play-sound *lose-sound*)
  (setf (game-ball game) (make-ball)
        (game-state game) (if (zerop (decf (game-lives game))) :lost :ready)))

(defun move-ball (game)
  (let* ((ball (game-ball game)) (dt (min 0.03 (rl:frame-time))))
    (incf (ball-x ball) (* dt (ball-dx ball)))
    (incf (ball-y ball) (* dt (ball-dy ball)))
    ;; Walls
    (when (or (and (< (ball-x ball) +radius+) (minusp (ball-dx ball)))
              (and (> (ball-x ball) (- +width+ +radius+)) (plusp (ball-dx ball))))
      (setf (ball-dx ball) (- (ball-dx ball))))
    (when (and (< (ball-y ball) +radius+) (minusp (ball-dy ball)))
      (setf (ball-dy ball) (- (ball-dy ball))))
    ;; The paddle sends the ball to the side it was hit on
    (when (and (plusp (ball-dy ball))
               (rl:circle-overlaps-rectangle-p (ball-x ball) (ball-y ball) +radius+
                                               (- (game-paddle game) (/ +paddle-width+ 2)) +paddle-y+ +paddle-width+ 14))
      (rl:play-sound *hit-sound* :pan (- (/ (ball-x ball) 400) 1))
      (setf (ball-dy ball) (- (* 1.02 (abs (ball-dy ball))))
            (ball-dx ball) (* 6 (- (ball-x ball) (game-paddle game)))))
    ;; Bricks
    (let ((brick (find-if (lambda (brick)
                            (rl:circle-overlaps-rectangle-p (ball-x ball) (ball-y ball) +radius+
                                                            (brick-x brick) (brick-y brick) +brick-width+ +brick-height+))
                          (game-bricks game))))
      (when brick
        (rl:play-sound *break-sound* :pitch (+ 0.9 (random 0.3)) :pan (- (/ (ball-x ball) 400) 1))
        (setf (game-bricks game) (remove brick (game-bricks game))
              (ball-dy ball) (- (ball-dy ball)))
        (incf (game-score game) 10)
        (unless (game-bricks game) (setf (game-state game) :won))))
    (when (> (ball-y ball) (+ +height+ 20)) (lose-ball game))))

(defun draw-centered (text y size color)
  (rl:draw-text text (/ (- +width+ (rl:text-width text :size size)) 2) y color :size size))

(defun draw-game (game)
  (rl:clear #x14161CFF)
  (dolist (brick (game-bricks game))
    (rl:draw-rectangle (brick-x brick) (brick-y brick) +brick-width+ +brick-height+ (brick-color brick) :radius 4))
  (rl:draw-rectangle (- (game-paddle game) (/ +paddle-width+ 2)) +paddle-y+ +paddle-width+ 14 rl:+ray-white+ :radius 7)
  (rl:draw-circle (ball-x (game-ball game)) (ball-y (game-ball game)) +radius+ rl:+gold+)
  (rl:draw-text (format nil "~D" (game-score game)) 22 16 rl:+ray-white+ :size 24)
  (dotimes (i (game-lives game))
    (rl:draw-circle (- +width+ 30 (* i 24)) 30 7 rl:+gold+))
  (ecase (game-state game)
    (:playing)
    (:ready (draw-centered "Space or a click to begin" 330 22 rl:+light-gray+))
    (:won (draw-centered "All gone!" 250 48 rl:+gold+))
    (:lost (draw-centered "Game over" 290 48 rl:+red+))))

(defun frame ()
  (let ((game *game*))
    (move-paddle game)
    (if (eq (game-state game) :playing)
        (move-ball game)
        (when (or (rl:key-pressed-p :space) (rl:mouse-pressed-p))
          (when (member (game-state game) '(:won :lost)) (setf game (setf *game* (new-game))))
          (setf (game-state game) :playing)))
    (draw-game game)))

(defun main ()
  (setf *game* (new-game))
  (rl:run 'frame :title "Bricks" :width +width+ :height +height+ :resizable nil))
