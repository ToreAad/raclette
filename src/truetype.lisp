(in-package #:raclette)

;;; TrueType fonts: the outlines of the glyphs, and how to fill them. What is
;;; read is what screen text needs: the tables head, hhea, maxp, hmtx, cmap,
;;; loca and glyf. Hinting instructions are ignored, as they are on most
;;; screens today; OpenType fonts with PostScript outlines are not read.
;;; A file may be cut short or damaged, and a page and an app are compiled without
;;; checks, so every read is compared here with the length of the file.

(defstruct (typeface (:constructor %make-typeface))
  "A TrueType font file, and where the parts of it are."
  (data nil :type u8-vector)
  (units 1000 :type fixnum)             ; to the em
  (ascent 0 :type fixnum)
  (descent 0 :type fixnum)              ; below the line, negative
  (line-gap 0 :type fixnum)
  (glyph-count 0 :type fixnum)
  (metric-count 0 :type fixnum)
  (long-offsets nil :type boolean)
  (loca 0 :type fixnum)
  (glyf 0 :type fixnum)
  (hmtx 0 :type fixnum)
  (characters nil :type function))      ; from a character code to a glyph index

(define-condition bad-font (error)
  ((reason :initarg :reason :reader bad-font-reason))
  (:documentation "The data given to LOAD-FONT is not a TrueType font raclette can read. LOAD-FONT signals
it, and so does drawing or measuring a glyph that is damaged.")
  (:report (lambda (condition stream)
             (format stream "This font cannot be used: ~A." (bad-font-reason condition)))))

(defun bad-font (control &rest arguments)
  (error 'bad-font :reason (apply #'format nil control arguments)))

(declaim (ftype (function () nil) cut-short))
(defun cut-short ()
  (bad-font "it is cut short or damaged"))

(declaim (inline octet-at u16-at s16-at long-at))
(defun octet-at (data position)
  (declare (type u8-vector data) (type fixnum position))
  (if (< -1 position (length data)) (aref data position) (cut-short)))

(defun u16-at (data position)
  (declare (type u8-vector data) (type fixnum position))
  (if (< -1 position (1- (length data)))
      (logior (ash (aref data position) 8) (aref data (1+ position)))
      (cut-short)))

(defun long-at (data position)
  (declare (type u8-vector data) (type fixnum position))
  (if (< -1 position (- (length data) 3)) (u32-at data position) (cut-short)))

(defun s16-at (data position)
  (let ((n (u16-at data position)))
    (if (logbitp 15 n) (- n 65536) n)))

(defun character-map (data cmap)
  "A function from character codes to glyph indices, from the table at CMAP."
  (let ((best nil) (best-format 0))
    (dotimes (i (u16-at data (+ cmap 2)))
      (let* ((record (+ cmap 4 (* 8 i))) (platform (u16-at data record))
             (table (+ cmap (long-at data (+ record 4)))) (format (u16-at data table)))
        (when (and (member platform '(0 3)) (member format '(4 12)) (> format best-format))
          (setf best table best-format format))))
    (case best-format
      (12 (let ((groups (long-at data (+ best 12))))
            (when (> (+ best 16 (* 12 groups)) (length data)) (cut-short))
            (lambda (code)
              ;; Binary search in the groups, which are in order.
              (let ((low 0) (high (1- groups)))
                (loop while (<= low high)
                      do (let* ((middle (ash (+ low high) -1)) (group (+ best 16 (* 12 middle))))
                           (cond ((< code (long-at data group)) (setf high (1- middle)))
                                 ((> code (long-at data (+ group 4))) (setf low (1+ middle)))
                                 (t (return (+ (long-at data (+ group 8)) (- code (long-at data group)))))))
                      finally (return 0))))))
      (4 (let* ((segments (floor (u16-at data (+ best 6)) 2))
                (ends (+ best 14)) (starts (+ ends (* 2 segments) 2))
                (deltas (+ starts (* 2 segments))) (offsets (+ deltas (* 2 segments))))
           (when (> (+ offsets (* 2 segments)) (length data)) (cut-short))
           (lambda (code)
             (if (> code #xFFFF)
                 0
                 (loop for i below segments
                       when (<= code (u16-at data (+ ends (* 2 i))))
                         return (let ((start (u16-at data (+ starts (* 2 i))))
                                      (delta (u16-at data (+ deltas (* 2 i))))
                                      (offset (u16-at data (+ offsets (* 2 i)))))
                                  (cond ((< code start) 0)
                                        ((zerop offset) (logand #xFFFF (+ code delta)))
                                        (t (let ((glyph (u16-at data (+ offsets (* 2 i) offset
                                                                        (* 2 (- code start))))))
                                             (if (zerop glyph) 0 (logand #xFFFF (+ glyph delta)))))))
                       finally (return 0))))))
      (t (bad-font "it has no table of Unicode characters")))))

(defun check-typeface (typeface)
  "Signal BAD-FONT unless the tables of TYPEFACE are as large as it says they are."
  (let ((length (length (typeface-data typeface))) (metrics (typeface-metric-count typeface)))
    (unless (<= 16 (typeface-units typeface) 16384)
      (bad-font "it has ~D units to the em" (typeface-units typeface)))
    (unless (plusp metrics) (bad-font "it does not say how wide its glyphs are"))
    (unless (and (<= (+ (typeface-hmtx typeface) (* 4 metrics)) length)
                 (<= (+ (typeface-loca typeface)
                        (* (if (typeface-long-offsets typeface) 4 2) (1+ (typeface-glyph-count typeface))))
                     length)
                 (<= (typeface-glyf typeface) length))
      (cut-short))
    typeface))

(defun parse-typeface (data)
  "The typeface in DATA, the contents of a TrueType file."
  (when (< (length data) 12) (bad-font "the file is too short"))
  (unless (member (u32-at data 0) '(#x00010000 #x74727565))
    (bad-font (if (= (u32-at data 0) #x4F54544F)
                  "it has PostScript outlines; look for the .ttf version"
                  "it is not a TrueType file")))
  (flet ((table (name)
           (dotimes (i (u16-at data 4) (bad-font "the table ~A is missing" name))
             (let ((record (+ 12 (* 16 i))))
               (when (loop for char across name for j from 0
                           always (= (char-code char) (octet-at data (+ record j))))
                 (return (long-at data (+ record 8))))))))
    (let ((head (table "head")) (hhea (table "hhea")))
      (check-typeface
       (%make-typeface :data data
                      :units (u16-at data (+ head 18))
                      :long-offsets (= 1 (u16-at data (+ head 50)))
                      :ascent (s16-at data (+ hhea 4))
                      :descent (s16-at data (+ hhea 6))
                      :line-gap (s16-at data (+ hhea 8))
                      :metric-count (u16-at data (+ hhea 34))
                      :glyph-count (u16-at data (+ (table "maxp") 4))
                      :loca (table "loca") :glyf (table "glyf") :hmtx (table "hmtx")
                      :characters (character-map data (table "cmap")))))))

(defun glyph-advance (typeface glyph)
  "How far the text moves on after GLYPH, in units of the em."
  (u16-at (typeface-data typeface)
          (+ (typeface-hmtx typeface) (* 4 (min glyph (1- (typeface-metric-count typeface)))))))

(defun glyph-location (typeface glyph)
  "Where the outline of GLYPH is in the file, or nil if it has none."
  (let ((data (typeface-data typeface)) (loca (typeface-loca typeface)))
    (when (< -1 glyph (typeface-glyph-count typeface))
      (multiple-value-bind (start end)
          (if (typeface-long-offsets typeface)
              (values (long-at data (+ loca (* 4 glyph))) (long-at data (+ loca (* 4 glyph) 4)))
              (values (* 2 (u16-at data (+ loca (* 2 glyph)))) (* 2 (u16-at data (+ loca (* 2 glyph) 2)))))
        (when (< start end)
          (+ (typeface-glyf typeface) start))))))

(defun simple-contours (data position contour-count)
  "The contours of an outline: lists of points (x y on-curve-p)."
  (let* ((ends (loop for i below contour-count collect (u16-at data (+ position (* 2 i)))))
         (count (if ends (1+ (reduce #'max ends)) 0)) ; in a sound file the last end is the largest
         (position (+ position (* 2 contour-count)))
         (position (+ position 2 (u16-at data position))) ; past the instructions
         (flags (make-array count)) (xs (make-array count)) (ys (make-array count)))
    (loop with i = 0
          while (< i count)
          do (let* ((flag (octet-at data position)) (repeat (if (logbitp 3 flag) (octet-at data (1+ position)) 0)))
               (incf position (if (logbitp 3 flag) 2 1))
               (loop repeat (1+ repeat)
                     while (< i count)
                     do (setf (aref flags i) flag) (incf i))))
    (flet ((coordinates (into short-bit same-bit)
             (let ((value 0))
               (dotimes (i count)
                 (let ((flag (aref flags i)))
                   (cond ((logbitp short-bit flag)
                          (if (logbitp same-bit flag)
                              (incf value (octet-at data position))
                              (decf value (octet-at data position)))
                          (incf position))
                         ((not (logbitp same-bit flag))
                          (incf value (s16-at data position))
                          (incf position 2)))
                   (setf (aref into i) value))))))
      (coordinates xs 1 4)
      (coordinates ys 2 5))
    ;; In a damaged file an end may come before the one before it. No point is in two contours.
    (let ((start 0))
      (loop for end in ends
            when (<= start end)
              collect (prog1 (loop for i from start to end
                                   collect (list (aref xs i) (aref ys i) (logbitp 0 (aref flags i))))
                        (setf start (1+ end)))))))

(defun count-points (so-far count)
  "Add COUNT to the points that a glyph has SO-FAR, and signal BAD-FONT if no sound glyph has so many."
  (when (> (incf (first so-far) count) 16384) (bad-font "a glyph has more than 16384 points")))

(defun glyph-contours (typeface glyph &optional (depth 0) (points (list 0)))
  "The outline of GLYPH: a list of contours, each a list of (x y on-curve-p). POINTS counts them."
  (let ((location (glyph-location typeface glyph)) (data (typeface-data typeface)))
    (when (and location (< depth 8))
      (let ((contour-count (s16-at data location)) (position (+ location 10)))
        (if (>= contour-count 0)
            (let ((contours (simple-contours data position contour-count)))
              (count-points points (reduce #'+ contours :key #'length))
              contours)
            ;; Made of other glyphs, moved and scaled.
            (loop
              for flags = (u16-at data position)
              for part = (u16-at data (+ position 2))
              ;; A damaged glyph may be made of itself, many times over.
              do (count-points points 1)
              append (flet ((fixed () (prog1 (/ (s16-at data position) 16384.0) (incf position 2)))
                            (s8 (at) (let ((n (octet-at data at))) (if (logbitp 7 n) (- n 256) n))))
                       (incf position 4)
                       (multiple-value-bind (dx dy)
                           (cond ((not (logbitp 1 flags)) (values 0 0)) ; matched points: rare, ignored
                                 ((logbitp 0 flags) (values (s16-at data position) (s16-at data (+ position 2))))
                                 (t (values (s8 position) (s8 (1+ position)))))
                         (incf position (if (logbitp 0 flags) 4 2))
                         (let ((a 1.0) (b 0.0) (c 0.0) (d 1.0))
                           (cond ((logbitp 3 flags) (setf a (fixed) d a))
                                 ((logbitp 6 flags) (setf a (fixed) d (fixed)))
                                 ((logbitp 7 flags) (setf a (fixed) b (fixed) c (fixed) d (fixed))))
                           (loop for contour in (glyph-contours typeface part (1+ depth) points)
                                 collect (loop for (x y on) in contour
                                               collect (list (+ (* a x) (* c y) dx) (+ (* b x) (* d y) dy) on))))))
              while (logbitp 5 flags)))))))

(defun map-contour-lines (function contour)
  "Call FUNCTION with x0 y0 x1 y1 for each straight line that CONTOUR, with its
quadratic curves, is made of."
  (let* ((points (loop for ((x0 y0 on0) (x1 y1 on1)) on (append contour (list (first contour)))
                       collect (list (f32 x0) (f32 y0) on0)
                       ;; Between two control points there is a point on the curve.
                       when (and x1 (not on0) (not on1))
                         collect (list (/ (+ x0 x1) 2.0) (/ (+ y0 y1) 2.0) t)))
         (points (butlast points))
         (start (position-if #'third points)))
    (when start
      (let* ((points (append (nthcdr start points) (subseq points 0 (1+ start))))
             (x (first (first points))) (y (second (first points))))
        (loop with rest = (rest points)
              while rest
              do (destructuring-bind (x1 y1 on) (pop rest)
                   (cond (on (funcall function x y x1 y1) (setf x x1 y y1))
                         (t (destructuring-bind (x2 y2 on) (pop rest)
                              (declare (ignore on))
                              (let ((steps 6) (px x) (py y))
                                (loop for i from 1 to steps
                                      do (let* ((b (/ (f32 i) steps)) (a (- 1.0 b))
                                                (nx (+ (* a a x) (* 2 a b x1) (* b b x2)))
                                                (ny (+ (* a a y) (* 2 a b y1) (* b b y2))))
                                           (funcall function px py nx ny)
                                           (setf px nx py ny))))
                              (setf x x2 y y2))))))))))

;;; Outlines are filled as in version 2 of the rasterizer of Sean Barrett's
;;; stb_truetype.h: for every line, and every row of pixels it crosses, the exact
;;; area to the right of the line is found. A line that goes down adds its area and
;;; one that goes up takes it away, so what is left in the end is the inside.

(defun cover-row (cover beyond at height left right)
  "Add a piece of a line that crosses part of one row, from LEFT to RIGHT. HEIGHT is
how much of the row it crosses, negative for a line that goes up, and AT is where the
row begins. COVER gets the area to the right of the line in each pixel the line is
in, and BEYOND what every pixel to the right of those gets."
  (declare (type f32-vector cover beyond) (type index at) (type single-float height)
           (type (single-float 0.0 1e6) left right))
  (let ((first (the fixnum (truncate left))) (last (the fixnum (truncate right))))
    (declare (type (integer 0 1000000) first last))
    (if (= first last)
        ;; In one pixel, a trapezoid lies between the line and the pixel's right side.
        (incf (aref cover (+ at first)) (* height (- (+ first 1.0) (* 0.5 (+ left right)))))
        (let* ((step (/ height (- right left))) ; the height it crosses in a whole pixel
               (width (- (+ first 1.0) left)) (area (* step width)))
          (declare (type single-float step width area))
          ;; A triangle in the first pixel. Each of the next has a triangle too, on top of
          ;; all the height that was crossed before it.
          (incf (aref cover (+ at first)) (* 0.5 area width))
          (loop for x of-type fixnum from (1+ first) below last
                do (incf (aref cover (+ at x)) (+ area (* 0.5 step)))
                   (incf area step))
          (incf (aref cover (+ at last)) (+ area (* (- height area) (- 1.0 (* 0.5 (- right last))))))))
    (incf (aref beyond (+ at last)) height)))

(defun cover-line (cover beyond width x0 y0 x1 y1)
  "Add the line from X0, Y0 to X1, Y1 to COVER and BEYOND, which have rows of WIDTH
pixels: see COVER-ROW. The line must be inside them."
  (declare (type (integer 0 1000000) width) (type single-float x0 y0 x1 y1))
  (unless (= y0 y1)
    (let ((direction 1.0) (slope (/ (- x1 x0) (- y1 y0))))
      (declare (type single-float direction slope))
      (when (> y0 y1) (rotatef x0 x1) (rotatef y0 y1) (setf direction -1.0))
      (let ((low (max 0.0 (min x0 x1))) (high (max x0 x1)))
        (loop for row of-type (integer 0 1000000) from (the fixnum (truncate (max 0.0 y0))) below (the fixnum (ceiling y1))
              do (let* ((top (max y0 (f32 row))) (bottom (min y1 (+ row 1.0)))
                        ;; Rounding must not put a point outside the line.
                        (a (clamp (+ x0 (* slope (- top y0))) low high)) (b (clamp (+ x0 (* slope (- bottom y0))) low high)))
                   ;; Upside down, the areas are the same, so it may always go to the right.
                   (cover-row cover beyond (* row width) (* direction (- bottom top)) (min a b) (max a b))))))))

(defun fill-outline (lines width height)
  "How much of each pixel is inside the closed outline LINES, a list of (x0 y0 x1 y1):
WIDTH times HEIGHT octets. The outline must end before the last column."
  (let ((cover (make-f32-vector (* width height))) (beyond (make-f32-vector (* width height)))
        (result (make-u8-vector (* width height))))
    (loop for (x0 y0 x1 y1) in lines do (cover-line cover beyond width (f32 x0) (f32 y0) (f32 x1) (f32 y1)))
    (dotimes (row height result)
      (loop with sum of-type single-float = 0.0
            for i from (* row width) below (* (1+ row) width)
            do (setf (aref result i) (min 255 (round (* 255 (abs (+ sum (aref cover i)))))))
               (incf sum (aref beyond i))))))

(defun rasterize-glyph (typeface glyph scale shift &optional (limit 1023))
  "The picture of GLYPH with SCALE pixels to the unit, moved SHIFT of a pixel to
the right: a vector of coverages 0 to 255, its width and height, and how far
right of the pen and below the line its corner is. Nil if there is nothing to see.
A picture wider or higher than LIMIT is made at half the scale instead, as often as
it takes, and the last value is how many times smaller than asked for it is."
  (multiple-value-bind (lines x0 y0 x1 y1 shrunk) (glyph-lines typeface glyph scale shift (- limit 4))
    (when (and lines (< x0 x1) (< y0 y1))
      (let* ((left (floor x0)) (top (floor y0))
             (width (+ 2 (- (ceiling x1) left))) (height (+ 1 (- (ceiling y1) top)))
             (lines (loop for (ax ay bx by) in lines collect (list (- ax left) (- ay top) (- bx left) (- by top)))))
        (values (fill-outline lines width height) width height left top shrunk)))))

(defun glyph-lines (typeface glyph scale shift limit)
  "The lines that the outline of GLYPH is made of, in pixels, and the box they are in as four values. A box
wider or higher than LIMIT is halved, with its lines, until it is not, and the last value is how often."
  (let ((lines '()) (x0 1e9) (y0 1e9) (x1 -1e9) (y1 -1e9))
    (dolist (contour (glyph-contours typeface glyph))
      (map-contour-lines
       (lambda (ax ay bx by)
         (let ((ax (+ shift (* scale ax))) (ay (- (* scale ay)))
               (bx (+ shift (* scale bx))) (by (- (* scale by))))
           (setf x0 (min x0 ax bx) y0 (min y0 ay by) x1 (max x1 ax bx) y1 (max y1 ay by))
           (push (list ax ay bx by) lines)))
       contour))
    (let* ((shrunk (loop for n = 1 then (* 2 n) while (> (/ (max (- x1 x0) (- y1 y0)) n) limit) finally (return n)))
           (lines (if (= shrunk 1) lines (loop for line in lines collect (loop for x in line collect (/ x shrunk))))))
      ;; Filling takes as long as the rows that the lines cross are many. Of a damaged glyph they can be
      ;; without number; of a sound one they are some tens of thousands.
      (when (> (loop for (nil ay nil by) in lines sum (1+ (abs (- by ay)))) 1e6)
        (bad-font "a glyph has more lines than can be filled"))
      (values lines (/ x0 shrunk) (/ y0 shrunk) (/ x1 shrunk) (/ y1 shrunk) shrunk))))
