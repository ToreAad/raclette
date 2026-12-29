(in-package #:raclette.ui)

;;; How the user interface looks. A style is a plist of colours and measures.
;;; WITH-STYLE puts other values in front of it, so a style is changed for a
;;; few widgets as easily as for all of them.

(defvar *dark-style*
  (list :text #xE4E6EBFF :text-dim #x8D93A1FF
        :window #x1D2027FF :child #x181A20FF :popup #x252932FF :menu-bar #x16181DFF
        :border #x363B47FF :shadow #x00000050
        :title #x16181DFF :title-focused #x242936FF
        :field #x2B303BFF :field-hot #x353B48FF :field-active #x3F4656FF
        :button #x343A47FF :button-hot #x414959FF :button-active #x4D576AFF
        :accent #x5B8DEFFF :accent-hot #x74A0F5FF :accent-active #x4A7AD8FF :on-accent #xFFFFFFFF
        :selected #x5B8DEF55 :hot #xFFFFFF14 :stripe #xFFFFFF08
        :selection #x5B8DEF70 :scrollbar #xFFFFFF2A :scrollbar-hot #xFFFFFF48
        :header #x272B35FF :good #x59C08DFF :warning #xE6B450FF :bad #xE8646AFF
        :dim-behind #x00000088
        ;; For the lines of a plot, the first first. Neighbours can be told apart by those who
        ;; see red and green alike.
        :plot-colors '(#x338CEDFF #xE76624FF #x00A888FF #xD28E05FF #xE24D8BFF #x0AAC23FF #x9887EFFF #xEB6263FF)
        ;; Measures, in units of the window.
        :font-size 14 :padding 10 :field-x 8 :field-y 4 :line-y 2 :gap-x 8 :gap-y 6 :indent 18
        :radius 5 :window-radius 8 :scrollbar-size 12 :border-size 1
        :keep-inside nil                ; all of a window stays on the screen, and it is no larger than that
        :font nil :mono-font nil)       ; nil for raclette's own
  "The usual style: light text on dark grey.")

(defvar *light-style*
  (append (list :text #x23262EFF :text-dim #x737987FF
                :window #xF7F8FAFF :child #xFFFFFFFF :popup #xFFFFFFFF :menu-bar #xECEEF2FF
                :border #xD3D7DFFF :shadow #x00000028
                :title #xECEEF2FF :title-focused #xDDE3F0FF
                :field #xE8EAEFFF :field-hot #xDFE2E9FF :field-active #xD5D9E2FF
                :button #xE1E4EBFF :button-hot #xD5D9E3FF :button-active #xC6CCD9FF
                :accent #x3B73DFFF :accent-hot #x5085EAFF :accent-active #x2F62C4FF
                :selected #x3B73DF38 :hot #x0000000E :stripe #x00000008
                :selection #x3B73DF48 :scrollbar #x00000030 :scrollbar-hot #x00000050
                :header #xECEEF2FF :good #x23885AFF :warning #xA66E00FF :bad #xC93A42FF
                :dim-behind #x00000040
                :plot-colors '(#x257DE0FF #xF47230FF #x00B894FF #xF2A600FF #xEE7FACFF #x008A17FF #x6A4CE2FF #xEC4647FF))
          *dark-style*)
  "Dark text on white.")

(defvar *touch-sizes*
  '(:font-size 16 :padding 12 :field-x 12 :field-y 10 :line-y 9 :gap-x 10 :gap-y 8 :indent 24 :scrollbar-size 10
    :keep-inside t)
  "Measures for fingers and small screens, to put in front of a style: (append *touch-sizes* *light-style*).
They are in the style that a program on a telephone begins with.")

(defvar *style* #-android *dark-style* #+android (append *touch-sizes* *dark-style*)
  "The style in use: a plist. Set it to *LIGHT-STYLE*, or to a plist of your own
in front of one of the two.")

(defvar *disabled* nil "True while widgets are drawn faint and do nothing.")
(keep-by-window '*disabled* (constantly nil))

(declaim (inline style))
(defun style (name)
  "The value of NAME in the style in use."
  (let ((value (getf *style* name)))
    ;; A measure may be any real number. What is worked out from it is in single floats.
    (if (typep value '(or double-float ratio)) (f32 value) value)))

(defun ink (name)
  "The colour NAME in the style in use, fainter if widgets are disabled."
  (let ((color (style name)))
    (if *disabled* (rl:fade color 0.45) color)))

(defmacro with-style ((&rest names-and-values) &body body)
  "Draw BODY with some of the style changed, as in (with-style (:accent rl:+red+
:radius 0) ...). The names are those in *DARK-STYLE*."
  `(let ((*style* (list* ,@names-and-values *style*))) ,@body))

(defun font () (or (style :font) rl:*font*))
(defun mono-font () (or (style :mono-font) rl:*mono-font*))
(defun text-height ()
  "The height of a line of text."
  (rl:line-height :size (style :font-size) :font (font)))
(defun field-height ()
  "The height of a button or a field with one line of text."
  (fround (+ (text-height) (* 2 (style :field-y)))))
(defun line-height ()
  "The height of a line that can be chosen, as in a list or a menu."
  (fround (+ (text-height) (* 2 (style :line-y)))))
(defun width-of (string) (rl:text-width string :size (style :font-size) :font (font)))

(defun put-text (string x y color &key (start 0) end)
  (rl:draw-text string x y color :size (style :font-size) :font (font) :start start :end end))

(defun fit-text (string width)
  "STRING, or as much of its beginning as fits in WIDTH, with an ellipsis."
  (if (or (<= (width-of string) width) (zerop (length string)))
      string
      (let ((room (- width (width-of "…"))) (x 0.0))
        (loop for i from 0 below (length string)
              do (incf x (width-of (string (char string i))))
              when (> x room) return (concatenate 'string (string-right-trim " " (subseq string 0 i)) "…")
              finally (return string)))))
