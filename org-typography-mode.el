;;; org-typography-mode.el --- Reading and writing layouts for Org -*- lexical-binding: t; -*-

;; Version: 0.2.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: faces, outlines, text

;;; Commentary:

;; Toggle `org-typography-mode' in an Org buffer, or use
;; `org-typography-set-preset' to select a layout.  The mode uses local
;; face remapping, window margins and overlays.  It leaves Org markup,
;; key bindings, folding and export settings alone.

;;; Code:

(require 'cl-lib)
(require 'face-remap)
(require 'org)
(require 'org-element)

(defgroup org-typography nil
  "Typography for Org buffers."
  :group 'org-appearance
  :prefix "org-typography-")

(defcustom org-typography-presets
  '((compact :heights (1.12 1.05 1.0))
    (writing :width 80 :spacing 0.30 :variable-pitch t :paragraph 0.60
             :metadata-height 0.90 :quote-indent 2.0 :list-indent t :tags t
             :heights (1.60 1.42 1.23 1.10 1.0)
             :above (1.35 1.10 0.85 0.65))
    (reading :width 72 :spacing 0.42 :variable-pitch t :paragraph 0.70
             :metadata-height 0.90 :quote-indent 2.5 :list-indent t :tags t
             :heights (1.72 1.50 1.30 1.15 1.0)
             :above (1.55 1.25 0.95 0.75)))
  "Alist of layout names and property lists.
:width is the target measure in fixed-pitch columns.
:spacing is extra leading as a fraction of the frame line height.
:metadata-height scales metadata and block markers relative to prose.
:quote-indent insets quoted text by a number of character widths.
:list-indent aligns wrapped list items with their first word.
:tags positions plain Org tags at the right edge of the window.
:paragraph scales single blank lines between paragraphs.  A blank
line immediately after a heading receives half that height.
:variable-pitch requests proportional prose with fixed-pitch code.
:heights lists target ratios for the title, level 1, level 2, etc.
:above lists space above headings in body lines, starting at level 1.
An existing single blank line counts toward this space.  The last value in
each list carries over to deeper levels.  Omit a key to leave that
aspect of the existing layout alone."
  :type '(alist :key-type symbol :value-type plist))

(defcustom org-typography-preset 'writing
  "Default layout from `org-typography-presets'."
  :type 'symbol)

(defcustom org-typography-features
  '(wrap margins line-spacing headings heading-spacing paragraph-spacing
         variable-pitch cjk-wrap table-align metadata quote-indent
         list-indent tags)
  "Features managed by the mode, subject to the selected preset.
Remove a feature to let a different package control it.
Call `org-typography-refresh' to apply changes to the current buffer."
  :type '(set (const wrap) (const margins) (const line-spacing)
              (const headings) (const heading-spacing) (const paragraph-spacing)
              (const variable-pitch) (const cjk-wrap) (const table-align)
              (const metadata) (const quote-indent) (const list-indent)
              (const tags)))

(defcustom org-typography-prose-fonts
  '("Helvetica Neue" "Segoe UI" "Noto Sans")
  "Preferred text families when `variable-pitch' uses generic sans serif.
Use the first installed family.  Nil always keeps the Emacs face."
  :type '(repeat string))

(defcustom org-typography-han-fonts
  '("PingFang SC" "Noto Sans CJK SC" "Source Han Sans SC"
    "Microsoft YaHei" "Hiragino Sans GB")
  "Preferred families for Chinese prose and headings, in order.
Use nil to keep the existing font selection.  This option does not
modify frame fontsets or change the typeface of code and tables."
  :type '(repeat string))

(defcustom org-typography-fixed-pitch-faces
  '(org-block org-block-begin-line org-block-end-line org-code org-verbatim
    org-table org-formula org-special-keyword org-property-value org-drawer
    org-meta-line org-document-info-keyword org-tag org-indent org-hide
    org-checkbox org-latex-and-related org-column)
  "Faces kept monospaced when proportional prose is active."
  :type '(repeat face))

(defcustom org-typography-cjk-spacing nil
  "Width of a visual gap between Han characters and ASCII letters or digits.
Use a fraction of a canonical character width, for example 0.35.
Nil disables this optional feature.  Only plain paragraph text is
eligible.  No spaces are inserted into the buffer."
  :type '(choice (const :tag "Off" nil) float))

(defvar org-typography-mode)
(defvar-local org-typography--layout nil)
(defvar-local org-typography--saved nil)
(defvar-local org-typography--cookies nil)
(defvar-local org-typography--windows nil)
(defvar-local org-typography--above nil)
(defvar-local org-typography--paragraph nil)
(defvar-local org-typography--gap nil)
(defvar-local org-typography--han-face nil)
(defvar-local org-typography--tables nil)
(defvar-local org-typography--quote-prefix nil)
(defvar-local org-typography--lists nil)
(defvar-local org-typography--tags nil)

(defun org-typography--get (key)
  "Return KEY from the active preset."
  (plist-get (cdr org-typography--layout) key))

(defun org-typography--set (symbol value)
  "Set SYMBOL locally to VALUE and remember its previous binding."
  (unless (equal (symbol-value symbol) value)
    (push (list symbol (local-variable-p symbol) (symbol-value symbol) value)
          org-typography--saved)
    (set (make-local-variable symbol) value)))

(defun org-typography--restore ()
  "Restore bindings that still hold the values set by this mode."
  (pcase-dolist (`(,symbol ,local ,old ,ours) org-typography--saved)
    (when (and (local-variable-p symbol) (equal (symbol-value symbol) ours))
      (if local (set symbol old) (kill-local-variable symbol))))
  (setq org-typography--saved nil))

(defun org-typography--remap (face spec)
  "Apply SPEC to FACE without replacing other remappings."
  (push (face-remap-add-relative face spec) org-typography--cookies))

(defun org-typography--level (values index)
  "Return item INDEX of VALUES, repeating the last item when needed."
  (or (nth index values) (car (last values))))

(defun org-typography--family (families)
  "Return the first installed member of FAMILIES on a graphical display."
  (when (display-graphic-p)
    (cl-find-if (lambda (name) (find-font (font-spec :family name))) families)))

(defun org-typography--height (face target)
  "Scale FACE toward TARGET without compounding a theme's enlargement."
  (let ((existing (face-attribute face :height nil t)))
    (if (and (floatp existing) (> existing 1.0))
        (max 1.0 (/ target existing))
      (float target))))

(defun org-typography--leading (amount)
  "Return the line spacing value for AMOUNT on this version of Emacs."
  (if (>= emacs-major-version 31)
      (cons (/ amount 2.0) (/ amount 2.0))
    (float amount)))

(defun org-typography--faces ()
  "Apply local font choices and relative heading sizes."
  (when (and (memq 'variable-pitch org-typography-features)
             (org-typography--get :variable-pitch)
             (not (bound-and-true-p mixed-pitch-mode)))
    ;; Each cookie must have a distinct identity, even when another mode
    ;; already remaps a face to the same font.
    (unless (bound-and-true-p buffer-face-mode)
      ;; A generic fixed-pitch family can resolve to a different typeface
      ;; from the user's normal programming font.  Keep that font for code.
      (let ((font (face-attribute 'default :font)))
        (when (and (display-graphic-p) (fontp font)
                   (memq (font-get font :spacing) '(100 110))
                   (member (face-attribute 'fixed-pitch :family nil t)
                           '("Monospace" "monospace")))
          (org-typography--remap 'fixed-pitch
                                 (list :family (face-attribute 'default :family)))))
      (let ((family (and (member (face-attribute 'variable-pitch :family nil t)
                                 '("Sans Serif" "Sans" "sans-serif" "sans"))
                         (org-typography--family org-typography-prose-fonts)))
            (han (org-typography--family org-typography-han-fonts)))
        (org-typography--remap 'default
                               (append (list :inherit 'variable-pitch)
                                       (and family (list :family family))))
        (when han (setq org-typography--han-face (list :family han)))))
    (dolist (face org-typography-fixed-pitch-faces)
      (org-typography--remap face (list :inherit 'fixed-pitch))))
  (let ((height (org-typography--get :metadata-height)))
    (when (and height (memq 'metadata org-typography-features))
      (dolist (face '(org-document-info-keyword org-drawer org-property-value
                      org-special-keyword org-meta-line org-footnote
                      org-block-begin-line org-block-end-line))
        (org-typography--remap face (list :height height)))))
  (let ((sizes (org-typography--get :heights)))
    (when (and sizes (memq 'headings org-typography-features))
      (cl-loop for face in (cons 'org-document-title org-level-faces)
               for i from 0
               for size = (org-typography--level sizes i)
               do (org-typography--remap
                   face (list :height (org-typography--height face size)
                              :weight (if (< i 2) 'bold 'semi-bold)))))))

(defun org-typography--wrap ()
  "Set display variables without changing motion commands or fill rules."
  (when (memq 'wrap org-typography-features)
    (org-typography--set 'truncate-lines nil)
    (org-typography--set 'truncate-partial-width-windows nil)
    (org-typography--set 'word-wrap t))
  (when (memq 'cjk-wrap org-typography-features)
    (require 'kinsoku)
    (org-typography--set 'word-wrap-by-category t))
  (let ((spacing (org-typography--get :spacing)))
    (when (and spacing (memq 'line-spacing org-typography-features))
      (org-typography--set 'line-spacing (org-typography--leading spacing)))))

;; Each window has its own baseline and last applied margins.  Splitting a
;; window can copy its margins before the new window runs a change hook.
(defun org-typography--baseline (window current)
  "Find the margins under our layout for WINDOW with CURRENT margins."
  (let ((entry (assq window org-typography--windows)))
    (cond
     (entry (if (equal current (cddr entry)) (cadr entry) current))
     ((cl-loop for (other original . installed) in org-typography--windows
               when (and (window-live-p other) (equal installed current))
               return original))
     (t current))))

(defun org-typography--fit (window)
  "Fit WINDOW and return its original and applied margins."
  (let* ((current (window-margins window))
         (original (org-typography--baseline window current))
         (left (or (car original) 0))
         (right (or (cdr original) 0))
         ;; A named fixed-pitch face does not include the default face's
         ;; buffer-local text scale when measured with window-font-width.
         (scale (if (bound-and-true-p text-scale-mode)
                    (expt text-scale-mode-step text-scale-mode-amount)
                  1.0))
         (columns (ceiling (* (org-typography--get :width) scale
                              (window-font-width window 'fixed-pitch))
                           (frame-char-width (window-frame window))))
         (extra (max 0 (- (+ (window-body-width window)
                              (or (car current) 0) (or (cdr current) 0))
                           left right columns)))
         (l (+ left (/ extra 2)))
         (r (+ right (- extra (/ extra 2))))
         (desired (cons (and (> l 0) l) (and (> r 0) r))))
    (unless (equal current desired)
      (set-window-margins window (car desired) (cdr desired)))
    (cons window (cons original (window-margins window)))))

(defun org-typography--forget (window)
  "Forget stale margins when WINDOW switches to another buffer."
  (unless (eq (window-buffer window) (current-buffer))
    (setq org-typography--windows (assq-delete-all window org-typography--windows))))

(defun org-typography--fit-all (&optional _window)
  "Refit all windows against the same pre-resize snapshot.
A new child can inherit its sibling's old margins, even when the
sibling has already been refitted in this redisplay cycle."
  (setq org-typography--windows
        (mapcar #'org-typography--fit
                (get-buffer-window-list (current-buffer) nil t))))

(defun org-typography--margins ()
  "Set up independent margins for each window."
  (when (and (memq 'margins org-typography-features)
             (org-typography--get :width)
             (not (bound-and-true-p visual-fill-column-mode)))
    (add-hook 'window-size-change-functions #'org-typography--fit-all nil t)
    (add-hook 'window-buffer-change-functions #'org-typography--forget nil t)
    (add-hook 'text-scale-mode-hook #'org-typography--fit-all nil t)
    (org-typography--fit-all)))

(defun org-typography--restore-margins ()
  "Release window hooks and restore only margins we still own."
  (remove-hook 'window-size-change-functions #'org-typography--fit-all t)
  (remove-hook 'window-buffer-change-functions #'org-typography--forget t)
  (remove-hook 'text-scale-mode-hook #'org-typography--fit-all t)
  ;; A split followed immediately by a toggle may precede redisplay.
  ;; Account for children that copied margins but have no entry yet.
  (when org-typography--windows
    (dolist (window (get-buffer-window-list (current-buffer) nil t))
      (let* ((current (window-margins window))
             (original (org-typography--baseline window current)))
        (unless (equal current original)
          (set-window-margins window (car original) (cdr original))))))
  (setq org-typography--windows nil))

(defun org-typography--overlay (pos property value &optional end)
  "Give the character at POS, or the span up to END, PROPERTY and VALUE."
  (let ((overlay (make-overlay pos (or end (1+ pos)) nil t nil)))
    (overlay-put overlay 'org-typography t)
    (overlay-put overlay 'evaporate t)
    (overlay-put overlay property value)
    overlay))

(defun org-typography--headings (limit)
  "Space the newline before each heading, up to LIMIT.
Keep padding outside wrapped headings.  Include a heading starting
at LIMIT when its preceding newline belongs to this region."
  (let ((start (point))
        (stop (save-excursion (goto-char limit) (line-end-position))))
    (while (re-search-forward org-outline-regexp-bol stop t)
      (let* ((beg (match-beginning 0))
             (pos (1- beg))
             (level (org-reduced-level (- (point) beg 1)))
             (amount (org-typography--level org-typography--above (1- level))))
        (when (and (<= start pos) (< pos limit) (> amount 0)
                   (not (get-char-property pos 'line-height))
                   (not (get-char-property pos 'line-spacing)))
          (save-excursion
            (goto-char pos)
            (cond
             ((bolp)
              ;; Preserve deliberate runs of empty lines.
              (when (and (> pos (1+ (point-min)))
                         (not (eq (char-before (1- pos)) ?\n)))
                (org-typography--overlay pos 'face (list :height (float amount)))))
             ((not (save-excursion (beginning-of-line) (looking-at-p "[ \t]*$")))
              (when (save-excursion (beginning-of-line) (looking-at-p org-outline-regexp-bol))
                (setq amount (* 0.5 amount)))
              (org-typography--overlay pos 'line-spacing (cons nil (float amount)))))))))))

(defun org-typography--has-face (pos faces)
  "Return non-nil if POS has any of FACES as a text property."
  (let ((face (get-text-property pos 'face)))
    (if (listp face)
        (cl-some (lambda (f) (memq f faces)) face)
      (memq face faces))))

(defun org-typography--han-runs (limit)
  "Use the chosen family on Han text within the fontified region up to LIMIT."
  (while (re-search-forward "\\cc+" limit t)
    (let ((beg (match-beginning 0)))
      (when (and (memq (aref char-script-table (char-after beg)) '(han cjk-misc))
                 (not (get-char-property beg 'display))
                 (not (org-typography--has-face beg org-typography-fixed-pitch-faces)))
        (org-typography--overlay beg 'face org-typography--han-face (point))))))

(defun org-typography--align-tags (limit)
  "Keep the tag group smaller than its headline and near the right edge."
  (unless (and (bound-and-true-p org-modern-mode) (bound-and-true-p org-modern-tag))
    (while (re-search-forward org-outline-regexp-bol limit t)
      (let ((level (org-reduced-level (1- (- (point) (match-beginning 0))))))
        (when (re-search-forward org-tag-group-re (min limit (line-end-position)) t)
          (let ((beg (match-beginning 0))
                (tag (match-beginning 1))
                (end (match-end 1)))
            (when (and (org-typography--has-face tag '(org-tag))
                       (not (get-char-property beg 'display))
                       (not (get-char-property tag 'display)))
              (let* ((sizes (and (memq 'headings org-typography-features)
                                 (org-typography--get :heights)))
                     (height (/ 0.95 (or (org-typography--level sizes level) 1.0)))
                     (width (string-width (match-string-no-properties 1))))
                (org-typography--overlay beg 'face
                                         (list :inherit 'fixed-pitch :weight 'normal
                                               :height height) end)
                (org-typography--overlay
                 beg 'display `(space :align-to (- right (,(1+ width) . width))) tag)))))))))

(defun org-typography--list-prefixes (limit)
  "Give each list continuation up to LIMIT a hanging indent."
  (unless (or (bound-and-true-p org-modern-mode)
              (bound-and-true-p visual-wrap-prefix-mode)
              (bound-and-true-p adaptive-wrap-prefix-mode))
    (while (re-search-forward org-list-full-item-re limit t)
      (let ((beg (match-beginning 0))
            (end (or (match-beginning 4) (point))))
        (when (and (not (eq (char-after beg) ?*))
                   (< end (line-end-position))
                   (not (get-char-property beg 'wrap-prefix))
                   (not (get-char-property beg 'line-prefix))
                   (not (text-property-not-all beg end 'display nil))
                   (org-element-lineage (org-element-at-point) '(item) t))
          (let ((spaces (make-string (save-excursion (goto-char end) (current-column)) ?\s)))
            (org-typography--overlay beg 'face 'fixed-pitch end)
            (org-typography--overlay beg 'wrap-prefix
                                     (propertize spaces 'face 'fixed-pitch)
                                     (min limit (line-end-position)))))))))

(defun org-typography--quote-prefixes (limit)
  "Inset quoted paragraphs up to LIMIT, including their wrapped lines."
  (let ((start (point)) (first t))
    ;; A Font Lock region can begin halfway through a quote.
    (while (and (< (point) limit)
                (or first (re-search-forward "^[ \t]*#\\+begin_quote\\b" limit t)))
      (setq first nil)
      (let* ((quote-block (org-element-lineage (org-element-at-point) '(quote-block) t))
             (beg (and quote-block (org-element-property :contents-begin quote-block)))
             (end (and beg (min limit (org-element-property :contents-end quote-block)))))
        (when (and beg (< (max beg start) end))
          (setq beg (max beg start))
          (unless (or (get-char-property beg 'line-prefix)
                      (get-char-property beg 'wrap-prefix))
            (overlay-put (org-typography--overlay beg 'line-prefix org-typography--quote-prefix end)
                         'wrap-prefix org-typography--quote-prefix))
          (goto-char end))))))

(defun org-typography--table-stops (table)
  "Return separator columns from the first horizontal rule in TABLE.
Org can round the pixel width of a cell when aligning the source,
so its character count alone need not match the horizontal rule."
  (save-excursion
    (goto-char (max (point-min) (org-element-property :contents-begin table)))
    (when (re-search-forward "^[ \t]*|\\(-[-+]*|\\)[ \t]*$"
                             (min (point-max) (org-element-property :contents-end table)) t)
      (goto-char (match-beginning 1))
      (let (stops)
        (while (re-search-forward "[+|]" (line-end-position) t)
          (push (1- (current-column)) stops))
        (nreverse stops)))))

(defun org-typography--table-display-p (beg end)
  "Check for display substitutions between BEG and END.
Allow the bidirectional separators installed by `org-table-align'."
  (let ((pos beg))
    (catch 'other
      (while (< pos end)
        (let ((display (get-text-property pos 'display)))
          (when (and display
                     (not (and (eq (char-after pos) ?\s)
                               (member display '((space :relative-width 1)
                                                 (space :relative-width 1.001))))))
            (throw 'other t)))
        (setq pos (next-single-property-change pos 'display nil end)))
      nil)))

(defun org-typography--table-row (end stops)
  "Align trailing spaces in wide-character cells before END to STOPS.
Use the cell's last space as an adjustable tab stop.  Each stop
uses the actual fixed-pitch face width, so it follows text scaling."
  (let* ((beg (line-beginning-position))
         (prefix (get-char-property beg 'line-prefix)))
    (when (and (or (null prefix)
                   (and (stringp prefix) (bound-and-true-p org-indent-mode)))
               (not (org-typography--table-display-p beg end))
               (not (text-property-not-all beg end 'invisible nil))
               (not (cl-some (lambda (o)
                               (or (overlay-get o 'display) (overlay-get o 'invisible)))
                             (overlays-in beg end))))
      (let ((start (point))
            (indent (if prefix (string-width prefix) 0)))
        (while (search-forward "|" end t)
          (let ((space (- (point) 2))
                (stop (pop stops)))
            (when (and (> space start) (eq (char-after space) ?\s)
                       (save-excursion (goto-char start) (re-search-forward "\\cc" space t)))
              (org-typography--overlay
               space 'display
               (list 'space :align-to
                     (cons (+ indent (or stop (1- (current-column)))) 'width)))))
          (setq start (point)))))))

(defun org-typography--align-tables (limit)
  "Adjust existing cell padding up to LIMIT in ordinary Org tables."
  (unless (or (bound-and-true-p valign-mode)
              (and (bound-and-true-p org-modern-mode)
                   (bound-and-true-p org-modern-table)))
    (let ((table-end (point)) stops)
      (while (re-search-forward "^[ \t]*|" limit t)
        (let ((end (min limit (line-end-position))))
          (when (save-excursion (re-search-forward "\\cc" end t))
            (when (>= (point) table-end)
              (let ((table (org-element-lineage (org-element-at-point) '(table) t)))
                (when (and table (eq (org-element-property :type table) 'org))
                  (setq table-end (org-element-property :contents-end table)
                        stops (org-typography--table-stops table)))))
            (when (< (point) table-end)
              (org-typography--table-row end stops))))))))

(defun org-typography--han-p (pos)
  "Return non-nil if the character at POS has the Han script."
  (eq (aref char-script-table (char-after pos)) 'han))

(defconst org-typography--prose-elements
  '(paragraph table src-block example-block quote-block plain-list footnote-definition))

(defun org-typography--paragraphs (limit)
  "Scale single separator lines between Org elements up to LIMIT."
  (while (re-search-forward "^\n" limit t)
    (let ((pos (1- (point))))
      (when (and (> pos (1+ (point-min)))
                 (not (eq (char-before (1- pos)) ?\n))
                 (not (looking-at-p "[ \t]*$"))
                 (let ((next (org-element-at-point)))
                   (and (memq (org-element-type next) org-typography--prose-elements)
                        (= (point) (org-element-property :begin next)))))
        (let ((type (save-excursion
                      (goto-char pos)
                      (org-element-type (org-element-at-point)))))
          (when (or (eq type 'headline) (memq type org-typography--prose-elements))
            (org-typography--overlay
             pos 'face (list :height (if (eq type 'headline)
                                         (* 0.5 org-typography--paragraph)
                                       org-typography--paragraph)))))))))

(defun org-typography--plain-end (paragraph limit)
  "Find a prefix of PARAGRAPH free of possible Org markup before LIMIT.
An Org object needs ASCII punctuation.  After the first such
character, defer to Org for every boundary, including across lines."
  (save-excursion
    (goto-char (org-element-property :contents-begin paragraph))
    (let ((end (min limit (org-element-property :contents-end paragraph))))
      (if (re-search-forward "[!-/:-@[-`{-~]" end t)
          (1- (point))
        end))))

(defun org-typography--gaps (limit)
  "Add gaps at Han/ASCII boundaries in plain prose up to LIMIT."
  (let ((case-fold-search nil)
        (plain-end (point))
        paragraph)
    ;; The Chinese category includes punctuation.  Check the script too.
    (while (re-search-forward "\\(?:\\cc[A-Za-z0-9]\\|[A-Za-z0-9]\\cc\\)" limit t)
      ;; Resume on the second character, so 中A文 has two boundaries.
      (backward-char)
      (when (and (or (org-typography--han-p (point))
                     (org-typography--han-p (1- (point))))
                 (not (get-char-property (point) 'display)))
        (unless (and paragraph (< (point) (org-element-property :contents-end paragraph)))
          (let ((element (org-element-at-point)))
            (setq paragraph (and (eq (org-element-type element) 'paragraph)
                                 (>= (point) (org-element-property :contents-begin element))
                                 element))
            (when paragraph
              (setq plain-end (org-typography--plain-end paragraph limit)))))
        (when (and paragraph
                   (or (< (point) plain-end)
                       (eq (org-element-type (org-element-context paragraph)) 'paragraph)))
          (org-typography--overlay (point) 'before-string org-typography--gap))))))

(defun org-typography--decorate (limit)
  "Refresh only the stretch requested by Font Lock, up to LIMIT."
  (save-excursion
    (save-match-data
      (remove-overlays (point) limit 'org-typography t)
      (when org-typography--han-face
        (save-excursion (org-typography--han-runs limit)))
      (when org-typography--tables
        (save-excursion (org-typography--align-tables limit)))
      (when org-typography--above
        (save-excursion (org-typography--headings limit)))
      (when org-typography--tags
        (save-excursion (org-typography--align-tags limit)))
      (when org-typography--lists
        (save-excursion (org-typography--list-prefixes limit)))
      (when org-typography--quote-prefix
        (save-excursion (org-typography--quote-prefixes limit)))
      (when org-typography--paragraph
        (save-excursion (org-typography--paragraphs limit)))
      (when org-typography--gap
        (org-typography--gaps limit))))
  nil)

(defconst org-typography--keywords '((org-typography--decorate)))

(defvar jit-lock-start)
(defvar jit-lock-end)

(defun org-typography--extend (beg end _old-length)
  "Update neighbors of BEG and END when a separator line changes."
  (save-excursion
    (goto-char beg)
    (setq jit-lock-start (min jit-lock-start (line-beginning-position 0)))
    (goto-char end)
    (setq jit-lock-end (max jit-lock-end (line-beginning-position 3)))))

(defun org-typography--decorations ()
  "Enable spacing overlays as a final, incremental fontification step."
  (when (display-graphic-p)
    (when (and (memq 'quote-indent org-typography-features)
               (org-typography--get :quote-indent))
      (setq org-typography--quote-prefix
            (propertize " " 'display (list 'space :width (org-typography--get :quote-indent)))))
    (setq org-typography--lists (and (memq 'list-indent org-typography-features)
                                    (org-typography--get :list-indent))
          org-typography--tags (and (memq 'tags org-typography-features)
                                   (org-typography--get :tags))))
  (setq org-typography--tables
        (and (display-graphic-p) (memq 'table-align org-typography-features))
        org-typography--above
        (and (memq 'heading-spacing org-typography-features)
             (org-typography--get :above))
        org-typography--paragraph
        (and (memq 'paragraph-spacing org-typography-features)
             (org-typography--get :paragraph))
        org-typography--gap
        (and org-typography-cjk-spacing (> org-typography-cjk-spacing 0)
             (propertize " " 'display
                         (list 'space :width org-typography-cjk-spacing))))
  (when (or org-typography--above org-typography--paragraph)
    (add-hook 'jit-lock-after-change-extend-region-functions
              #'org-typography--extend nil t))
  (when (org-typography--decorated-p)
    (font-lock-add-keywords nil org-typography--keywords 'append)
    (save-restriction (widen) (font-lock-flush))))

(defun org-typography--decorated-p ()
  "Return non-nil when this layout uses Font Lock decorations."
  (or org-typography--above org-typography--paragraph org-typography--gap
      org-typography--han-face org-typography--tables org-typography--tags
      org-typography--lists org-typography--quote-prefix))

(defun org-typography--clear ()
  "Release this buffer's typography, including inaccessible overlays."
  (remove-hook 'change-major-mode-hook #'org-typography--clear t)
  (remove-hook 'kill-buffer-hook #'org-typography--clear t)
  (remove-hook 'jit-lock-after-change-extend-region-functions
               #'org-typography--extend t)
  (when (org-typography--decorated-p)
    (font-lock-remove-keywords nil org-typography--keywords)
    (save-restriction
      (widen)
      (remove-overlays (point-min) (point-max) 'org-typography t)))
  (setq org-typography--above nil org-typography--paragraph nil
        org-typography--gap nil org-typography--han-face nil
        org-typography--tables nil org-typography--tags nil
        org-typography--lists nil org-typography--quote-prefix nil)
  (org-typography--restore-margins)
  (mapc #'face-remap-remove-relative org-typography--cookies)
  (setq org-typography--cookies nil org-typography--layout nil)
  (org-typography--restore))

(defun org-typography--preset (name)
  "Look up preset NAME or signal a user error."
  (let* ((entry (or (assq name org-typography-presets)
                    (user-error "Unknown Org typography preset: %s" name)))
         (options (cdr entry)))
    ;; Report malformed presets at selection time, outside redisplay.
    (dolist (key '(:width :spacing :metadata-height :quote-indent :paragraph :heights :above))
      (let ((value (plist-get options key)))
        (when value
          (unless (pcase key
                    (:width (and (integerp value) (> value 0)))
                    ((or :spacing :quote-indent)
                     (and (numberp value) (>= value 0)))
                    ((or :paragraph :metadata-height) (and (floatp value) (> value 0)))
                    (_ (and (proper-list-p value)
                            (cl-every (lambda (x)
                                        (and (numberp x)
                                             (if (eq key :above) (>= x 0) (> x 0))))
                                      value))))
            (user-error "Invalid %s in Org typography preset %s" key name)))))
    entry))

;;;###autoload
(define-minor-mode org-typography-mode
  "Toggle a buffer-local reading and writing layout for Org.
Use `org-typography-set-preset' to choose a preset."
  :lighter " Type"
  :group 'org-typography
  (when org-typography--layout (org-typography--clear))
  (when org-typography-mode
    (let (ready)
      (unwind-protect
          (progn
            (unless (derived-mode-p 'org-mode)
              (user-error "Typography requires an Org buffer"))
            (setq org-typography--layout
                  (org-typography--preset org-typography-preset))
            (add-hook 'change-major-mode-hook #'org-typography--clear nil t)
            (add-hook 'kill-buffer-hook #'org-typography--clear nil t)
            (org-typography--wrap)
            (org-typography--faces)
            (org-typography--margins)
            (org-typography--decorations)
            (setq ready t))
        (unless ready
          (setq org-typography-mode nil)
          (org-typography--clear))))))

;;;###autoload
(defun org-typography-set-preset (name)
  "Select layout NAME locally and enable `org-typography-mode'."
  (interactive
   (list (intern (completing-read "Org typography preset: "
                                  (mapcar (lambda (p) (symbol-name (car p)))
                                          org-typography-presets)
                                  nil t nil nil
                                  (symbol-name org-typography-preset)))))
  (unless (derived-mode-p 'org-mode)
    (user-error "Typography requires an Org buffer"))
  (org-typography--preset name)
  (setq-local org-typography-preset name)
  (org-typography-mode 1))

(defun org-typography-refresh ()
  "Reapply the current preset and options in an active buffer."
  (interactive)
  (when org-typography-mode (org-typography-mode 1)))

(provide 'org-typography-mode)
;;; org-typography-mode.el ends here
