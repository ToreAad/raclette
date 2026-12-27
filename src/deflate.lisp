(in-package #:raclette)

;;; DEFLATE (RFC 1951) in its zlib wrapping (RFC 1950): what is inside a PNG.
;;; INFLATE follows Mark Adler's puff.c: canonical Huffman codes are read a
;;; bit at a time against the count of codes of each length.

(defvar *length-base*
    (small-vector 3 4 5 6 7 8 9 10 11 13 15 17 19 23 27 31 35 43 51 59 67 83 99 115 131 163 195 227 258))
(defvar *length-extra*
    (small-vector 0 0 0 0 0 0 0 0 1 1 1 1 2 2 2 2 3 3 3 3 4 4 4 4 5 5 5 5 0))
(defvar *distance-base*
    (small-vector 1 2 3 4 5 7 9 13 17 25 33 49 65 97 129 193 257 385 513 769 1025 1537 2049 3073
                  4097 6145 8193 12289 16385 24577))
(defvar *distance-extra*
    (small-vector 0 0 0 0 1 1 2 2 3 3 4 4 5 5 6 6 7 7 8 8 9 9 10 10 11 11 12 12 13 13))
(declaim (type (simple-array fixnum (*))
               *length-base* *length-extra* *distance-base* *distance-extra*))

(defstruct (huffman (:constructor %make-huffman (counts symbols)))
  (counts nil :type (simple-array fixnum (*)))    ; how many codes have each length
  (symbols nil :type (simple-array fixnum (*))))  ; the symbols, in order of their codes

(defun make-huffman (lengths)
  "The canonical code in which symbol I has the length (elt LENGTHS I)."
  (let ((counts (make-array 16 :element-type 'fixnum :initial-element 0))
        (offsets (make-array 17 :element-type 'fixnum :initial-element 0))
        (symbols (make-array (length lengths) :element-type 'fixnum :initial-element 0)))
    (map nil (lambda (length) (incf (aref counts length))) lengths)
    (setf (aref counts 0) 0)
    (loop for i from 1 below 16
          do (setf (aref offsets (1+ i)) (+ (aref offsets i) (aref counts i))))
    (loop for length across lengths
          for symbol from 0
          unless (zerop length)
            do (setf (aref symbols (aref offsets length)) symbol)
               (incf (aref offsets length)))
    (%make-huffman counts symbols)))

(defun fixed-lengths ()
  "The code lengths of the literal and length symbols in a fixed block."
  (concatenate 'vector
               (make-array 144 :initial-element 8) (make-array 112 :initial-element 9)
               (make-array 24 :initial-element 7) (make-array 8 :initial-element 8)))

(defvar *fixed-literals* (make-huffman (fixed-lengths)))
(defvar *fixed-distances* (make-huffman (make-array 30 :initial-element 5)))

(defstruct (reader (:constructor make-reader (in out)))
  "Data being unpacked: bits are taken from IN, and octets put in OUT."
  (in nil :type u8-vector) (position 2 :type fixnum) ; after the two octets of zlib
  (bits 0 :type (unsigned-byte 60)) (bit-count 0 :type (integer 0 60))
  (out nil :type u8-vector) (fill 0 :type fixnum))

(defun take (reader n)
  "The next N bits."
  (declare (type reader reader) (type (integer 0 16) n))
  (loop with in = (reader-in reader)
        while (< (reader-bit-count reader) n)
        do (when (>= (reader-position reader) (length in)) (bad-image "the compressed data ends too soon"))
           (setf (reader-bits reader) (logior (reader-bits reader)
                                              (ash (aref in (reader-position reader))
                                                   (the (integer 0 16) (reader-bit-count reader)))))
           (incf (reader-position reader))
           (incf (reader-bit-count reader) 8))
  (prog1 (ldb (byte n 0) (reader-bits reader))
    (setf (reader-bits reader) (ash (reader-bits reader) (- n)))
    (decf (reader-bit-count reader) n)))

(defun decode (reader huffman)
  "The next symbol in the code HUFFMAN."
  (let ((counts (huffman-counts huffman)) (code 0) (first 0) (index 0))
    (declare (type fixnum code first index))
    (loop for length from 1 below 16
          do (setf code (logior code (the bit (take reader 1))))
             (let ((count (aref counts length)))
               (when (< (- code count) first)
                 (return-from decode (aref (huffman-symbols huffman) (+ index (- code first)))))
               (incf index count)
               (setf first (ash (+ first count) 1)
                     code (ash code 1))))
    (bad-image "there is an unknown code in the compressed data")))

(defun make-room (reader count)
  (setf (reader-out reader) (grown (reader-out reader) (+ (reader-fill reader) count))))

(defun read-stored-block (reader)
  (setf (reader-bits reader) 0 (reader-bit-count reader) 0) ; go on at a whole octet
  (let* ((length (take reader 16)) (start (progn (take reader 16) (reader-position reader))) (end (+ start length)))
    (when (> end (length (reader-in reader))) (bad-image "the compressed data ends too soon"))
    (make-room reader length)
    (replace (reader-out reader) (reader-in reader) :start1 (reader-fill reader) :start2 start :end2 end)
    (incf (reader-fill reader) length)
    (setf (reader-position reader) end)))

(defun copy-match (reader i distances)
  "Repeat what was written before: length symbol I says how much, and the next
symbol how far back it is."
  (declare (type fixnum i))
  (let* ((length (+ (aref *length-base* i) (the fixnum (take reader (aref *length-extra* i)))))
         (j (decode reader distances))
         (distance (if (< j 30)
                       (+ (aref *distance-base* j) (the fixnum (take reader (aref *distance-extra* j))))
                       most-positive-fixnum))
         (fill (reader-fill reader)) (out (make-room reader length)))
    (declare (type fixnum length j distance fill) (type u8-vector out))
    (when (> distance fill) (bad-image "the compressed data points before its start"))
    ;; One at a time: the two may overlap.
    (loop for at of-type fixnum from fill below (+ fill length)
          do (setf (aref out at) (aref out (- at distance))))
    (setf (reader-fill reader) (+ fill length))))

(defun read-coded-block (reader literals distances)
  (loop
    (let ((symbol (decode reader literals)))
      (declare (type fixnum symbol))
      (cond ((< symbol 256)
             (setf (aref (the u8-vector (make-room reader 1)) (reader-fill reader)) symbol)
             (incf (reader-fill reader)))
            ((= symbol 256) (return))
            ((> symbol 285) (bad-image "there is an unknown length in the compressed data"))
            (t (copy-match reader (- symbol 257) distances))))))

(defun read-codes (reader)
  "The two codes that a block brings with it, as values."
  (let* ((literal-count (+ 257 (take reader 5))) (distance-count (+ 1 (take reader 5)))
         (code-lengths (make-array 19 :initial-element 0))
         (lengths (make-array (+ literal-count distance-count) :initial-element 0)) (i 0))
    (loop for place in '(16 17 18 0 8 7 9 6 10 5 11 4 12 3 13 2 14 1 15)
          repeat (+ 4 (take reader 4))
          do (setf (aref code-lengths place) (take reader 3)))
    ;; The lengths of the codes are themselves in a code, with repeats.
    (flet ((again (length count)
             (when (> (+ i count) (length lengths)) (bad-image "there are too many code lengths"))
             (fill lengths length :start i :end (+ i count))
             (incf i count)))
      (loop with code = (make-huffman code-lengths)
            while (< i (length lengths))
            do (let ((symbol (decode reader code)))
                 (case symbol
                   (16 (when (zerop i) (bad-image "a repeat comes first"))
                    (again (aref lengths (1- i)) (+ 3 (take reader 2))))
                   (17 (again 0 (+ 3 (take reader 3))))
                   (18 (again 0 (+ 11 (take reader 7))))
                   (t (again symbol 1))))))
    (values (make-huffman (subseq lengths 0 literal-count)) (make-huffman (subseq lengths literal-count)))))

(defun inflate (in size-hint)
  "The octets that the zlib data IN unpacks to; SIZE-HINT is their likely number."
  (let ((reader (make-reader in (make-u8-vector (max size-hint 64)))))
    (loop
      (let ((last (take reader 1)))
        (ecase (take reader 2)
          (0 (read-stored-block reader))
          (1 (read-coded-block reader *fixed-literals* *fixed-distances*))
          (2 (multiple-value-call #'read-coded-block reader (read-codes reader)))
          (3 (bad-image "there is an unknown block in the compressed data")))
        (when (= last 1) (return (subseq (reader-out reader) 0 (reader-fill reader))))))))

;;; Compression: one fixed-Huffman block, with matches found through a hash
;;; of the next three octets. It makes screenshots small, not smallest.

(defun adler32 (octets)
  (declare (type u8-vector octets))
  (let ((a 1) (b 0))
    (declare (type (unsigned-byte 32) a b))
    (loop for octet across octets
          do (setf a (mod (+ a octet) 65521)
                   b (mod (+ b a) 65521)))
    (logior (ash b 16) a)))

(defun code-index (value bases)
  "The place in BASES of the largest base that is not above VALUE."
  (declare (type fixnum value) (type (simple-array fixnum (*)) bases))
  (loop for i of-type fixnum from (1- (length bases)) downto 0
        when (<= (aref bases i) value) return i
        finally (return 0)))

(defstruct (writer (:constructor make-writer (out)))
  "Data being packed: octets in OUT, and bits that do not fill an octet yet."
  (out nil :type u8-vector) (fill 0 :type fixnum)
  (bits 0 :type (unsigned-byte 60)) (bit-count 0 :type (integer 0 60)))

(defun put-octet (writer octet)
  (let ((fill (writer-fill writer)))
    (when (= fill (length (writer-out writer))) (setf (writer-out writer) (grown (writer-out writer) (1+ fill))))
    (setf (aref (writer-out writer) fill) octet
          (writer-fill writer) (1+ fill))))

(defun put-bits (writer value count)
  (declare (type (unsigned-byte 16) value) (type (integer 0 16) count))
  (setf (writer-bits writer) (logior (writer-bits writer) (ash value (the (integer 0 8) (writer-bit-count writer)))))
  (incf (writer-bit-count writer) count)
  (loop while (>= (writer-bit-count writer) 8)
        do (put-octet writer (ldb (byte 8 0) (writer-bits writer)))
           (setf (writer-bits writer) (ash (writer-bits writer) -8))
           (decf (writer-bit-count writer) 8)))

(defun put-code (writer value count)
  "Write a Huffman code, which goes with its most significant bit first."
  (declare (type (unsigned-byte 16) value) (type (integer 0 16) count))
  (loop for i from (1- count) downto 0 do (put-bits writer (ldb (byte 1 i) value) 1)))

(defun put-symbol (writer symbol)
  "Write SYMBOL in the fixed code."
  (declare (type fixnum symbol))
  (cond ((< symbol 144) (put-code writer (+ #x30 symbol) 8))
        ((< symbol 256) (put-code writer (+ #x190 (- symbol 144)) 9))
        ((< symbol 280) (put-code writer (- symbol 256) 7))
        (t (put-code writer (+ #xC0 (- symbol 280)) 8))))

(defun put-match (writer length distance)
  (let ((l (code-index length *length-base*)) (d (code-index distance *distance-base*)))
    (put-symbol writer (+ 257 l))
    (put-bits writer (- length (aref *length-base* l)) (aref *length-extra* l))
    (put-code writer d 5)
    (put-bits writer (- distance (aref *distance-base* d)) (aref *distance-extra* d))))

(defstruct (chains (:constructor make-chains (in)))
  "Where the same three octets, by a hash of them, were seen before in IN."
  (in nil :type u8-vector)
  (heads (make-array 32768 :element-type 'fixnum :initial-element -1) :type (simple-array fixnum (32768)))
  (previous (make-array 32768 :element-type 'fixnum :initial-element -1) :type (simple-array fixnum (32768))))

(declaim (inline hash-at))
(defun hash-at (in i)
  (declare (type u8-vector in) (type fixnum i))
  (logand 32767 (logxor (ash (aref in i) 10) (ash (aref in (+ i 1)) 5) (aref in (+ i 2)))))

(defun enter (chains i)
  "Remember what is at I."
  (declare (type fixnum i))
  (let ((in (chains-in chains)))
    (when (< (+ i 2) (length in))
      (let ((hash (hash-at in i)))
        (setf (aref (chains-previous chains) (logand i 32767)) (aref (chains-heads chains) hash)
              (aref (chains-heads chains) hash) i)))))

(defun longest-match (chains i)
  "How much of what is at I was there before, and how far back, as values."
  (declare (type fixnum i))
  (let* ((in (chains-in chains)) (limit (min 258 (- (length in) i))) (best 0) (at 0))
    (declare (type fixnum best at limit))
    (when (> limit 2)
      (loop repeat 16
            for j of-type fixnum = (aref (chains-heads chains) (hash-at in i)) then (aref (chains-previous chains) (logand j 32767))
            while (and (>= j 0) (<= (- i j) 32767))
            do (let ((n (loop for n of-type fixnum from 0 below limit
                              while (= (aref in (+ i n)) (aref in (+ j n)))
                              finally (return n))))
                 (declare (type fixnum n))
                 (when (> n best) (setf best n at j)))))
    (values best (- i at))))

(defun deflate (in)
  "The octets IN as zlib data."
  (declare (type u8-vector in))
  (let ((writer (make-writer (make-u8-vector (+ 64 (floor (length in) 2))))) (chains (make-chains in)) (i 0))
    (declare (type fixnum i))
    (put-octet writer #x78)
    (put-octet writer #x9C)
    (put-bits writer 1 1)               ; the last block
    (put-bits writer 1 2)               ; in the fixed code
    (loop while (< i (length in))
          do (multiple-value-bind (length distance) (longest-match chains i)
               (declare (type fixnum length))
               (cond ((< length 3) (setf length 1) (put-symbol writer (aref in i)))
                     (t (put-match writer length distance)))
               (loop repeat length do (enter chains i) (incf i))))
    (put-symbol writer 256)
    (put-bits writer 0 7)
    (let ((sum (adler32 in)))
      (loop for shift from 24 downto 0 by 8 do (put-octet writer (ldb (byte 8 shift) sum))))
    (subseq (writer-out writer) 0 (writer-fill writer))))
