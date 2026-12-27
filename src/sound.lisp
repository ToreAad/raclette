(in-package #:raclette)

;;; Sound. A sound is an array of samples; playing it gives a voice; the
;;; voices are added together in Lisp, a little ahead of what is heard, once
;;; in each frame. There is no callback from another thread, so nothing here
;;; can run in the middle of the program, and a debugger that stops the
;;; program makes it silent.

(defconstant +sample-rate+ 48000)

(defstruct (sound (:constructor %make-sound (samples)) (:copier nil))
  "Something to play: samples from -1 to 1, left and right in turn, 48000 of
each a second."
  (samples nil :type f32-vector))

(defstruct (voice (:copier nil))
  "A sound being played. Its VOLUME (0 and up), PAN (-1 left to 1 right), PITCH
(1 is as recorded), LOOP and PAUSED can be set while it plays."
  (sound nil :type sound)
  (position 0d0 :type double-float)
  (volume 1.0 :type real) (pan 0.0 :type real) (pitch 1.0 :type real)
  (loop nil) (paused nil))

(document voice-volume "How loud the voice is: 1 is as recorded. Setf-able while it plays."
          voice-pan "Where the voice is heard: -1 is left, 1 is right. Setf-able while it plays."
          voice-pitch "How fast the voice plays: 2 is an octave up. Setf-able while it plays."
          voice-loop "True if the voice begins again when it ends. Setf-able while it plays."
          voice-paused "True while the voice waits. Setf-able.")

(defmethod print-object ((sound sound) stream)
  (print-unreadable-object (sound stream :type t :identity t)
    (format stream "~,2F s" (sound-seconds sound))))

(defvar *voices* '() "The voices that are playing.")
(defvar *volume* 1.0 "The loudness of everything, 0 to 1.")

(defun sound-seconds (sound)
  "How long SOUND is, in seconds."
  (/ (length (sound-samples sound)) (* 2.0 +sample-rate+)))

(defun make-sound (seconds function)
  "A sound of SECONDS. FUNCTION gets the time in seconds and returns the sample
then, from -1 to 1, or two values for left and right."
  (let* ((frames (round (* seconds +sample-rate+))) (samples (make-f32-vector (* 2 frames))))
    (dotimes (i frames (%make-sound samples))
      (multiple-value-bind (left right) (funcall function (/ (f32 i) +sample-rate+))
        (setf (aref samples (* 2 i)) (f32 left)
              (aref samples (1+ (* 2 i))) (f32 (or right left)))))))

(defun tone (frequency seconds &key (shape :sine) (volume 0.5) (attack 0.005) (release 0.05) (slide 0))
  "A sound of one note. SHAPE is :SINE, :SQUARE, :TRIANGLE, :SAW or :NOISE. It
swells for ATTACK seconds and dies away for RELEASE. SLIDE is how much the
frequency rises each second."
  (let ((phase 0.0))
    (make-sound
     seconds
     (lambda (time)
       (incf phase (/ (max 1.0 (+ frequency (* slide time))) (f32 +sample-rate+)))
       (when (>= phase 1.0) (decf phase (ffloor phase)))
       (* volume
          (clamp (min (/ time (max attack 1e-4)) (/ (- seconds time) (max release 1e-4))) 0.0 1.0)
          (ecase shape
            (:sine (sin (* 2 +pi+ phase)))
            (:square (if (< phase 0.5) 1.0 -1.0))
            (:triangle (- (* 4 (abs (- phase 0.5))) 1.0))
            (:saw (- (* 2 phase) 1.0))
            (:noise (- (random 2.0) 1.0))))))))

(define-condition bad-sound (error)
  ((reason :initarg :reason :reader bad-sound-reason))
  (:documentation "The data given to LOAD-SOUND is not a WAV file raclette can read.")
  (:report (lambda (condition stream)
             (format stream "This sound cannot be read: ~A." (bad-sound-reason condition)))))

(defun load-sound (path)
  "The sound in the WAV file PATH: 8, 16, 24 or 32 bits, any rate, one channel or
more, of which the first two are kept."
  (decode-wav (read-file-bytes path)))

(defun decode-wav (bytes)
  "The sound in BYTES, the contents of a WAV file."
  (labels ((int (at size) (loop for i below size sum (ash (aref bytes (+ at i)) (* 8 i))))
           (signed (at size) (let ((n (int at size)) (bits (* 8 size))) (if (logbitp (1- bits) n) (- n (ash 1 bits)) n)))
           (tag-p (tag at) (loop for char across tag for i from at always (= (char-code char) (aref bytes i))))
           (bad (reason) (error 'bad-sound :reason reason)))
    (unless (and (> (length bytes) 44) (tag-p "RIFF" 0) (tag-p "WAVE" 8)) (bad "it is not a WAV file"))
    (let ((position 12) format channels rate bits data size)
      (loop while (<= (+ position 8) (length bytes))
            do (let ((length (int (+ position 4) 4)) (start (+ position 8)))
                 (cond ((tag-p "fmt " position)
                        (setf format (int start 2) channels (int (+ start 2) 2)
                              rate (int (+ start 4) 4) bits (int (+ start 14) 2))
                        ;; In the extensible form the real format comes later.
                        (when (and (= format #xFFFE) (>= length 26)) (setf format (int (+ start 24) 2))))
                       ((tag-p "data" position)
                        (setf data start size (min length (- (length bytes) start)))))
                 (setf position (+ start length (mod length 2)))))
      (unless (and data channels (plusp channels)) (bad "it has no samples in it"))
      (unless (or (and (= format 1) (member bits '(8 16 24 32))) (and (= format 3) (= bits 32)))
        (bad (format nil "its samples are of an unknown kind (format ~D, ~D bits)" format bits)))
      (let* ((width (floor bits 8)) (stride (* width channels)) (count (floor size stride))
             (frames (floor (* count +sample-rate+) rate)) (samples (make-f32-vector (* 2 frames))))
        (flet ((sample (frame channel)
                 (let ((at (+ data (* stride (min frame (1- count))) (* width (min channel (1- channels))))))
                   (cond ((= format 3) (float-from-bits (int at 4)))
                         ((= bits 8) (/ (- (int at 1) 128) 128.0))
                         (t (/ (f32 (signed at width)) (f32 (ash 1 (1- bits)))))))))
          (dotimes (i frames)
            (multiple-value-bind (frame part) (floor (* i rate) +sample-rate+)
              (let ((part (/ (f32 part) +sample-rate+)))
                (dotimes (channel 2)
                  (setf (aref samples (+ channel (* 2 i)))
                        (lerp (sample frame channel) (sample (1+ frame) channel) part)))))))
        (%make-sound samples)))))

(defun float-from-bits (bits)
  "The single float that the 32 BITS stand for."
  (let ((sign (if (logbitp 31 bits) -1.0 1.0)) (exponent (ldb (byte 8 23) bits)) (fraction (ldb (byte 23 0) bits)))
    (cond ((= exponent 255) 0.0)
          ((zerop exponent) (* sign (scale-float (f32 fraction) -149)))
          (t (* sign (scale-float (f32 (logior fraction (ash 1 23))) (- exponent 150)))))))

(defun play-sound (sound &key (volume 1) (pan 0) (pitch 1) loop)
  "Start SOUND and return its voice, which can be changed while it plays. LOOP
plays it over and over, until STOP-SOUND."
  (let ((voice (make-voice :sound sound :volume volume :pan pan :pitch pitch :loop loop)))
    (push voice *voices*)
    voice))

(defun stop-sound (what)
  "Stop WHAT: a voice, or a sound and with it all voices that play it, or T for all."
  (setf *voices* (remove-if (lambda (voice)
                              (or (eq what t) (eq voice what) (eq (voice-sound voice) what)))
                            *voices*))
  nil)

(defun playing-p (what)
  "True while WHAT, a voice or a sound, is playing."
  (some (lambda (voice) (or (eq voice what) (eq (voice-sound voice) what))) *voices*))

(defun mix-voice (voice buffer frames)
  "Add FRAMES pairs of samples of VOICE to BUFFER; return false once it is over."
  (declare (type f32-vector buffer) (type fixnum frames))
  (let* ((samples (sound-samples (voice-sound voice))) (length (floor (length samples) 2))
         (position (voice-position voice)) (step (float (max 0 (voice-pitch voice)) 1d0))
         (volume (f32 (* (voice-volume voice) *volume*))) (pan (clamp (f32 (voice-pan voice)) -1.0 1.0))
         (left (* volume (min 1.0 (- 1.0 pan)))) (right (* volume (min 1.0 (+ 1.0 pan)))))
    (declare (type (double-float 0d0 1d12) position step) (type single-float left right) (type fixnum length))
    (when (zerop length) (return-from mix-voice nil))
    (dotimes (i frames (progn (setf (voice-position voice) position) t))
      (when (>= position length)
        (if (voice-loop voice)
            (setf position (mod position (float length 1d0)))
            (return nil)))
      (multiple-value-bind (frame part) (floor position)
        (declare (type fixnum frame))
        (let* ((next (if (< (1+ frame) length) (1+ frame) (if (voice-loop voice) 0 frame)))
               (part (f32 part)))
          (incf (aref buffer (* 2 i)) (* left (lerp (aref samples (* 2 frame)) (aref samples (* 2 next)) part)))
          (incf (aref buffer (1+ (* 2 i)))
                (* right (lerp (aref samples (1+ (* 2 frame))) (aref samples (1+ (* 2 next))) part)))))
      (incf position step))))

(defun mix-sound (frames)
  "The next FRAMES pairs of samples of everything that plays."
  (let ((buffer (make-f32-vector (* 2 frames))))
    (setf *voices* (remove-if-not (lambda (voice) (or (voice-paused voice) (mix-voice voice buffer frames)))
                                  *voices*))
    (dotimes (i (length buffer) buffer)
      (setf (aref buffer i) (clamp (aref buffer i) -1.0 1.0)))))
