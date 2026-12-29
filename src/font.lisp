(in-package #:raclette)

;;; Text. A font is a typeface with the glyphs drawn from it so far. It has no
;;; size: any text can be drawn at any size, and is sharp at all of them, also
;;; under a camera that zooms and on a dense screen, since a glyph is made for
;;; the number of pixels it will cover.

(defstruct (font (:constructor %make-font (name typeface)) (:copier nil))
  "A font, from LOAD-FONT."
  (name "" :type string)
  (typeface nil :type typeface)
  (fallback nil :type (or null font))   ; asked for characters this one lacks
  ;; Text is measured in any thread, so the table can be used by several at once.
  (advances (make-hash-table #+(or sbcl ecl) :synchronized #+(or sbcl ecl) t) :type hash-table))

(defmethod print-object ((font font) stream)
  (print-unreadable-object (font stream :type t) (write-string (font-name font) stream)))

(defun load-font (source &key fallback)
  "The font in SOURCE, the path of a TrueType file (.ttf) or its contents as a
vector of octets. FALLBACK is a font to take missing characters from."
  (multiple-value-bind (name data)
      (if (typep source '(or string pathname))
          (values (pathname-name (file-path source)) (read-file-bytes source))
          (values "font" (coerce source 'u8-vector)))
    (let ((font (%make-font name (parse-typeface data))))
      (setf (font-fallback font) fallback)
      font)))

(defvar *font* (load-font (asset "InterVariable.ttf"))
  "The font text is drawn in when no other is given: Inter.")

(defvar *mono-font* (load-font (asset "JetBrainsMono-Regular.ttf") :fallback *font*)
  "A font in which all characters have the same width: JetBrains Mono.")

(defun font-glyph (font code)
  "The glyph for the character CODE, and the font it is in: FONT, or a fallback."
  (let ((glyph (funcall (typeface-characters (font-typeface font)) code)))
    (cond ((plusp glyph) (values glyph font))
          ((font-fallback font)
           (multiple-value-bind (glyph other) (font-glyph (font-fallback font) code)
             (if (plusp glyph) (values glyph other) (values 0 font))))
          (t (values 0 font)))))

(defun font-covers-p (font char)
  "True if FONT, or the one it falls back on, has a picture of CHAR."
  (plusp (font-glyph font (char-code char))))

(declaim (inline font-scale))
(defun font-scale (font size)
  "How large a unit of FONT is in text of SIZE."
  (/ (the single-float size) (typeface-units (font-typeface font))))

(defun character-advance (font char)
  "How far the text moves on after CHAR, as a part of the size of the text."
  (declare (type character char))
  (let ((advances (font-advances font)) (code (char-code char)))
    (the single-float
         (or (gethash code advances)
             (setf (gethash code advances)
                   (case char
                     (#\Tab (* 4 (character-advance font #\Space)))
                     (#\Return 0.0)     ; before a newline, in text from Windows
                     (t (multiple-value-bind (glyph font) (font-glyph font code)
                          (let ((typeface (font-typeface font)))
                            (/ (f32 (glyph-advance typeface glyph)) (typeface-units typeface)))))))))))

(defun line-height (&key (size 20) (font *font*))
  "The distance between two lines of text."
  (let ((typeface (font-typeface font)))
    (* (font-scale font (f32 size))
       (+ (- (typeface-ascent typeface) (typeface-descent typeface)) (typeface-line-gap typeface)))))

(defstruct (sprite (:constructor make-sprite (x y width height left top scale)))
  "Where a glyph is in the atlas, and where it goes from the pen. SCALE is how many times larger it is drawn
than it is there: more than 1 for a glyph too large for the atlas."
  (x 0.0 :type f32) (y 0.0 :type f32) (width 0.0 :type f32) (height 0.0 :type f32)
  (left 0.0 :type f32) (top 0.0 :type f32) (scale 1.0 :type f32))

(defun make-glyph-sprite (font code pixels phase)
  "Put the character CODE in the atlas; return its sprite, or nil if it has no
picture or the atlas is full."
  (multiple-value-bind (glyph font) (font-glyph font code)
    (multiple-value-bind (cover width height left top shrunk)
        ;; A tab and the end of a line from Windows are room, not the box of a missing glyph.
        (unless (member code '(9 13))
          (rasterize-glyph (font-typeface font) glyph (font-scale font (f32 pixels)) (/ phase 4.0) (1- +atlas-width+)))
      (when cover
        (multiple-value-bind (x y) (atlas-place *atlas* width height)
          (when x
            (let* ((image (atlas-image *atlas*)) (pixels (image-pixels image)))
              (dotimes (row height)
                (dotimes (column width)
                  (setf (aref pixels (+ x column (* +atlas-width+ (+ y row))))
                        (logior #xFFFFFF00 (aref cover (+ column (* row width)))))))
              (touch image))
            (make-sprite (f32 x) (f32 y) (f32 width) (f32 height) (f32 left) (f32 top) (f32 shrunk))))))))

(defun font-sprites (font)
  "The sprites of FONT that are in the atlas: a table, see GLYPH-SPRITE."
  (let ((sprites (atlas-sprites *atlas*)))
    (or (gethash font sprites) (setf (gethash font sprites) (make-hash-table)))))

(defun glyph-sprite (sprites font code pixels phase)
  "The sprite of the character CODE at a size of PIXELS, a whole number, moved
PHASE quarters of a pixel to the right; or nil. SPRITES is where those of FONT
are kept."
  (declare (type fixnum code pixels) (type (integer 0 3) phase))
  (let ((key (logior phase (ash pixels 2) (ash code 16))))
    (multiple-value-bind (sprite found) (gethash key sprites)
      (if found
          sprite
          (let ((sprite (make-glyph-sprite font code pixels phase)))
            ;; Without room there is no picture this time, but maybe the next.
            (when (or sprite (not (atlas-full *atlas*)))
              (setf (gethash key sprites) sprite))
            sprite)))))

(defmacro do-text ((char x string start end font size advance) &body body)
  "Run BODY for each character of a line, with X how far from its start it is. ADVANCE, if it is not
zero, is how far apart they are."
  (let ((i (gensym)) (s (gensym)))
    `(let ((,s ,string) (,x 0.0))
       (declare (type single-float ,x) (type string ,s))
       (loop for ,i of-type fixnum from ,start below ,end
             do (let ((,char (char ,s ,i)))
                  ,@body
                  (incf ,x (if (zerop ,advance) (* ,size (character-advance ,font ,char)) ,advance)))))))

(defun text-width (string &key (size 20) (font *font*) (start 0) end)
  "How wide STRING is, or the part of it from START to END, taken as one line."
  (let ((size (f32 size)) (width 0.0) (end (or end (length string))))
    (declare (type single-float width size) (type string string))
    (loop for i of-type fixnum from start below end
          do (incf width (* size (character-advance font (char string i)))))
    width))

(defmacro do-lines ((start end string) &body body)
  "Run BODY with START and END around each line of STRING."
  (let ((s (gensym)))
    `(let ((,s ,string))
       (loop for ,start = 0 then (1+ ,end)
             for ,end = (or (position #\Newline ,s :start ,start) (length ,s))
             do (progn ,@body)
             until (= ,end (length ,s))))))

(defun measure-text (string &key (size 20) (font *font*))
  "The width and height of STRING, which may have several lines, as values."
  (let ((width 0.0) (lines 0))
    (do-lines (start end string)
      (setf width (max width (text-width string :size size :font font :start start :end end)))
      (incf lines))
    (values width (* lines (line-height :size size :font font)))))

(defun glyph-pixels (size)
  "How many pixels high glyphs for text of SIZE should be, a whole number.
Under a camera, which may zoom smoothly, larger sizes go in steps, to keep the
atlas small."
  (let* ((list *draw-list*) (exact (* size (draw-list-density list) (draw-list-scale list)))
         (pixels (max 1 (round exact))))
    (cond ((> pixels 256) 256)
          ((and (draw-list-transformed list) (> pixels 24)) (* 4 (round pixels 4)))
          (t pixels))))

(defun draw-text (string x y color &key (size 20) (font *font*) (start 0) end (advance 0))
  "Draw STRING with the top left corner of its first line at X, Y. A newline
starts a new line. START and END pick a part of the string. ADVANCE sets how far it
is from one character to the next, for text in cells of whole pixels; at 0 the font
does. Returns the x at which the last line ends."
  (with-f32 (x y size advance)
    (use-atlas)
    (let* ((list *draw-list*) (scale (* (draw-list-density list) (draw-list-scale list)))
           (pixels (glyph-pixels size)) (ratio (/ size pixels))
           (typeface (font-typeface font)) (line-height (line-height :size size :font font))
           (sprites (font-sprites font))
           (ascent (* (font-scale font size)
                      (+ (typeface-ascent typeface) (/ (typeface-line-gap typeface) 2.0))))
           ;; Where points of the window are pixels of the screen, glyphs are
           ;; placed on whole pixels down and quarters across, and copied as
           ;; they are.
           (m (draw-list-transform list))
           (aligned (and (null (state-projection (draw-list-state list)))
                         (zerop (aref m 1)) (zerop (aref m 4)) (= (f32 pixels) (* size scale))))
           (tx (if aligned (* (draw-list-density list) (aref m 12)) 0.0))
           (ty (if aligned (* (draw-list-density list) (aref m 13)) 0.0))
           (last-end x) (end (or end (length string))) (line start))
      (declare (type single-float scale ratio ascent tx ty last-end line-height) (type fixnum pixels end line))
      (loop
        (let* ((line-end (or (position #\Newline string :start line :end end) end))
               (baseline (+ y ascent)))
          (declare (type fixnum line-end) (type single-float baseline))
          (when aligned
            (setf baseline (/ (- (f32 (the fixnum (round (+ ty (* scale baseline))))) ty) scale)))
          (do-text (char dx string line line-end font size advance)
            (let ((pen (+ x dx)) (phase 0))
              (declare (type single-float pen) (type (integer 0 3) phase))
              (when aligned
                (multiple-value-bind (whole rest) (floor (+ tx (* scale pen) 0.125))
                  (declare (type fixnum whole))
                  (setf phase (min 3 (the (integer 0 4) (floor (* 4 rest))))
                        pen (/ (- (f32 whole) tx) scale))))
              (let ((sprite (glyph-sprite sprites font (char-code char) pixels phase)))
                (when sprite
                  (let* ((ratio (* ratio (sprite-scale sprite)))
                         (left (+ pen (* ratio (sprite-left sprite)))) (top (+ baseline (* ratio (sprite-top sprite))))
                         (width (sprite-width sprite)) (height (sprite-height sprite))
                         (u (sprite-x sprite)) (v (sprite-y sprite)))
                    (%quad left top (+ left (* ratio width)) (+ top (* ratio height))
                           u v (+ u width) (+ v height) color)))))
            (setf last-end (+ x dx (if (zerop advance) (* size (character-advance font char)) advance))))
          (when (= line line-end) (setf last-end x))
          (when (>= line-end end) (return last-end))
          (setf line (1+ line-end))
          (incf y line-height))))))

(defun wrap-text (string width &key (size 20) (font *font*))
  "STRING broken between words into lines no wider than WIDTH: a list of
strings. A word that is wider than that has a line to itself."
  (let ((lines '()) (size (f32 size)) (width (+ 0.01 (f32 width))))
    (do-lines (start end string)
      (let ((line start) (break nil) (x 0.0) (i start))
        (loop while (< i end)
              do (let ((char (char string i)))
                   (cond ((char= char #\Space)
                          (setf break i))
                         ((and break (> (+ x (* size (character-advance font char))) width))
                          (push (string-right-trim " " (subseq string line break)) lines)
                          (setf line (1+ break) i line break nil x 0.0)
                          (when (< i end) (setf char (char string i)))))
                   (incf x (* size (character-advance font char)))
                   (incf i)))
        (push (subseq string (min line end) end) lines)))
    (nreverse lines)))
