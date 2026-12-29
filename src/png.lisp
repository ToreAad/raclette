(in-package #:raclette)

;;; PNG, both ways. Every kind of PNG in the standard is read: grey, colour
;;; and palette, 1 to 16 bits, interlaced or not.

(defvar *png-signature*
  (coerce #(137 80 78 71 13 10 26 10) 'u8-vector))

(defun u32-at (bytes position)
  (logior (ash (aref bytes position) 24) (ash (aref bytes (+ position 1)) 16)
          (ash (aref bytes (+ position 2)) 8) (aref bytes (+ position 3))))

(defun paeth (a b c)
  (declare (type u8 a b c))
  (let* ((p (- (+ a b) c)) (pa (abs (- p a))) (pb (abs (- p b))) (pc (abs (- p c))))
    (cond ((and (<= pa pb) (<= pa pc)) a) ((<= pb pc) b) (t c))))

(defun unfilter-row (data start above length step)
  "Undo the PNG filter of the row of LENGTH octets that begins at START, after
its filter octet. ABOVE is where the row above it begins, or nil; STEP is the
number of octets in a pixel."
  (declare (type u8-vector data) (type fixnum start length step) (type (or null fixnum) above))
  (let ((filter (aref data (1- start))))
    (unless (zerop filter)
      (dotimes (i length)
        (let* ((at (+ start i))
               (a (if (>= i step) (aref data (- at step)) 0))
               (b (if above (aref data (+ above i)) 0))
               (c (if (and above (>= i step)) (aref data (- (+ above i) step)) 0)))
          (setf (aref data at)
                (logand 255 (+ (aref data at)
                               (case filter
                                 (1 a) (2 b) (3 (floor (+ a b) 2)) (4 (paeth a b c))
                                 (t (bad-image "a row has the unknown filter ~D" filter)))))))))))

(defstruct png
  "What a PNG file says about its picture, and the DATA of it, unpacked."
  (width nil) (height 0 :type fixnum) (depth 8 :type (integer 0 255)) (kind 0 :type fixnum) (interlaced nil)
  (palette nil) (transparency nil)
  (data (make-u8-vector 0) :type u8-vector) (offset 0 :type fixnum)) ; how far in the data one has read

(defun png-channels (png)
  (case (png-kind png) (0 1) (2 3) (3 1) (4 2) (6 4) (t (bad-image "colour type ~D is unknown" (png-kind png)))))

(defun map-chunks (function bytes)
  "Call FUNCTION with the name, start and end of each chunk in BYTES."
  (loop with position = 8
        while (<= (+ position 12) (length bytes))
        do (let* ((start (+ position 8)) (end (+ start (u32-at bytes position)))
                  (name (map 'string #'code-char (subseq bytes (+ position 4) start))))
             (when (> end (length bytes)) (bad-image "the file ends too soon"))
             (when (string= name "IEND") (return))
             (funcall function name start end)
             (setf position (+ end 4)))))

(defun read-png (bytes)
  "The PNG in BYTES, with its data unpacked."
  (let ((png (make-png)) (parts '()))
    (map-chunks (lambda (name start end)
                  (cond ((string= name "IHDR")
                         (when (< (- end start) 13) (bad-image "the file ends too soon"))
                         (setf (png-width png) (u32-at bytes start) (png-height png) (u32-at bytes (+ start 4))
                               (png-depth png) (aref bytes (+ start 8)) (png-kind png) (aref bytes (+ start 9))
                               (png-interlaced png) (= 1 (aref bytes (+ start 12)))))
                        ((string= name "PLTE") (setf (png-palette png) (subseq bytes start end)))
                        ((string= name "tRNS") (setf (png-transparency png) (subseq bytes start end)))
                        ((string= name "IDAT") (push (subseq bytes start end) parts))))
                bytes)
    (unless (and (png-width png) parts) (bad-image "the PNG has no picture in it"))
    (check-png png)
    (let ((row (ceiling (* (png-width png) (png-channels png) (png-depth png)) 8))
          (packed (apply #'concatenate 'u8-vector (reverse parts))))
      ;; Nothing unpacks to more than 1032 times its size, so a file that says it does is not given the room.
      (when (> (* (png-height png) (1+ row)) (* 1032 (length packed))) (bad-image "the picture is cut short"))
      (setf (png-data png) (inflate packed (* (png-height png) (1+ row)))))
    png))

(defun check-png (png)
  "Signal BAD-IMAGE unless the size and the kind of PNG are such as there are."
  (let ((width (png-width png)) (height (png-height png)) (depth (png-depth png)))
    (unless (and (<= 1 width 32768) (<= 1 height 32768))
      (bad-image "it is ~D by ~D pixels, and an image is at most 32768 each way" width height))
    (unless (member depth (case (png-kind png) (0 '(1 2 4 8 16)) (3 '(1 2 4 8)) (t '(8 16))))
      (bad-image "~D bits do not go with colour type ~D" depth (png-kind png)))
    ;; A colour that stands for nothing, but is too short to be one, stands for nothing at all.
    (when (< (length (png-transparency png)) (case (png-kind png) (0 2) (2 6) (t 0)))
      (setf (png-transparency png) nil))))

(defun sample (png row i)
  "Sample I of the row that begins at ROW. Of 16 bits the high octet is enough."
  (declare (type fixnum row i))
  (let ((data (png-data png)) (depth (png-depth png)))
    (case depth
      (8 (aref data (+ row i)))
      (16 (aref data (+ row (* 2 i))))
      (t (multiple-value-bind (octet bit) (floor (* i depth) 8)
           (ldb (byte depth (- 8 depth bit)) (aref data (+ row octet))))))))

(defun palette-color (png index)
  (let ((palette (png-palette png)) (transparency (png-transparency png)) (at (* 3 index)))
    (unless (< (+ at 2) (length palette)) (bad-image "a pixel is not in the palette"))
    (rgba (aref palette at) (aref palette (+ at 1)) (aref palette (+ at 2))
          (if (< index (length transparency)) (aref transparency index) 255))))

(defun png-pixel (png row x)
  "The colour of pixel X in the row that begins at ROW."
  (let* ((kind (png-kind png)) (transparency (png-transparency png)) (i (* x (png-channels png))) (a (sample png row i)))
    (flet ((next (n) (sample png row (+ i n)))
           (key-p (n)                   ; is it the colour that stands for nothing?
             (and transparency
                  (if (= (png-depth png) 16)
                      ;; Of 16 bits the low octet, which is not kept, counts here.
                      (let ((at (+ row (* 2 (+ i n)))) (data (png-data png)))
                        (and (= (aref data at) (aref transparency (* 2 n)))
                             (= (aref data (1+ at)) (aref transparency (1+ (* 2 n))))))
                      (= (sample png row (+ i n)) (aref transparency (1+ (* 2 n))))))))
      (ecase kind
        (0 (let ((grey (if (< (png-depth png) 8) (floor (* 255 a) (1- (ash 1 (png-depth png)))) a)))
             (rgba grey grey grey (if (key-p 0) 0 255))))
        (2 (rgba a (next 1) (next 2) (if (and (key-p 0) (key-p 1) (key-p 2)) 0 255)))
        (3 (palette-color png a))
        (4 (rgba a a a (next 1)))
        (6 (rgba a (next 1) (next 2) (next 3)))))))

(defun read-pass (png image x0 y0 dx dy)
  "Fill every DXth pixel of every DYth row of IMAGE, from X0, Y0."
  (let* ((columns (ceiling (- (image-width image) x0) dx)) (rows (ceiling (- (image-height image) y0) dy))
         (bits (* (png-channels png) (png-depth png))) (length (ceiling (* columns bits) 8))
         (data (png-data png)) (above nil))
    (when (and (plusp columns) (plusp rows))
      (when (> (+ (png-offset png) (* rows (1+ length))) (length data)) (bad-image "the picture is cut short"))
      (dotimes (row rows)
        (let ((start (1+ (png-offset png))) (line (* (image-width image) (+ y0 (* row dy)))))
          (unfilter-row data start above length (max 1 (floor bits 8)))
          (dotimes (column columns)
            (setf (aref (image-pixels image) (+ line x0 (* column dx))) (png-pixel png start column)))
          (setf above start
                (png-offset png) (+ start length)))))))

(defun decode-png (bytes)
  "The image in BYTES, the contents of a PNG file."
  (unless (and (> (length bytes) 33) (not (mismatch *png-signature* bytes :end2 8)))
    (bad-image "it does not begin like a PNG"))
  (let* ((png (read-png bytes)) (image (make-image (png-width png) (png-height png))))
    (loop for (x0 y0 dx dy) in (if (png-interlaced png)
                                   '((0 0 8 8) (4 0 8 8) (0 4 4 8) (2 0 4 4) (0 2 2 4) (1 0 2 2) (0 1 1 2))
                                   '((0 0 1 1)))
          do (read-pass png image x0 y0 dx dy))
    image))

(defvar *crc-table*
  (let ((table (make-u32-vector 256)))
    (dotimes (n 256 table)
      (let ((c n))
        (loop repeat 8 do (setf c (if (logtest c 1) (logxor #xEDB88320 (ash c -1)) (ash c -1))))
        (setf (aref table n) c)))))

(defun crc32 (bytes)
  (declare (type u8-vector bytes))
  (let ((table *crc-table*) (c #xFFFFFFFF))
    (declare (type u32 c) (type u32-vector table))
    (loop for byte across bytes
          do (setf c (logxor (aref table (logand 255 (logxor c byte))) (ash c -8))))
    (logxor c #xFFFFFFFF)))

(defun encode-png (image)
  "The contents of a PNG file with IMAGE in it."
  (let* ((width (image-width image)) (height (image-height image)) (pixels (image-pixels image))
         (opaque (every (lambda (color) (= 255 (alpha color))) pixels))
         (channels (if opaque 3 4)) (length (* width channels))
         (data (make-u8-vector (* height (1+ length)))))
    (declare (type u32-vector pixels) (type u8-vector data) (type fixnum width height length channels))
    ;; Each row holds its difference from the row above, or for the first row,
    ;; from the pixel before.
    (dotimes (y height)
      (let ((start (* y (1+ length))))
        (setf (aref data start) (if (zerop y) 1 2))
        (dotimes (x width)
          (let ((color (aref pixels (+ x (* y width))))
                (other (cond ((plusp y) (aref pixels (+ x (* (1- y) width))))
                             ((plusp x) (aref pixels (1- x)))
                             (t 0))))
            (dotimes (channel channels)
              (let ((at (byte 8 (- 24 (* 8 channel)))))
                (setf (aref data (+ start 1 channel (* x channels)))
                      (logand 255 (- (ldb at color) (ldb at other))))))))))
    (flet ((u32 (n) (loop for shift from 24 downto 0 by 8 collect (ldb (byte 8 shift) n)))
           (chunk (name contents)
             (let ((body (concatenate 'u8-vector (map 'list #'char-code name) contents)))
               (list (length contents) body (crc32 body)))))
      (apply #'concatenate 'u8-vector *png-signature*
             (loop for (size body crc)
                     in (list (chunk "IHDR" (append (u32 width) (u32 height) (list 8 (if opaque 2 6) 0 0 0)))
                              (chunk "IDAT" (deflate data))
                              (chunk "IEND" '()))
                   append (list (u32 size) body (u32 crc)))))))

(defun load-image (path &key (filter :linear))
  "The image in the PNG file PATH. FILTER is as for MAKE-IMAGE."
  (let ((image (decode-png (read-file-bytes path))))
    (setf (image-filter image) filter)
    image))

(defun save-image (image path)
  "Write IMAGE to the PNG file PATH, over any file there, and return PATH."
  (ensure-directories-exist (file-path path))
  (with-open-file (out (file-path path) :direction :output :if-exists :supersede :element-type 'u8)
    (write-sequence (encode-png image) out))
  path)
