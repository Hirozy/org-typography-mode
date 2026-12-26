;;; org-typography-test.el --- Tests for Org typography -*- lexical-binding: t; -*-

(require 'ert)
(require 'org-typography-mode)
(require 'ox-html)
(require 'ox-latex)

(defmacro org-typography-test--buffer (text &rest body)
  (declare (indent 1) (debug t))
  `(with-temp-buffer
     (insert ,text)
     (goto-char (point-min))
     (org-mode)
     (set-buffer-modified-p nil)
     ,@body))

(defun org-typography-test--decorations (&optional prop)
  (cl-remove-if-not
   (lambda (ov)
     (and (overlay-get ov 'org-typography)
          (or (not prop) (overlay-get ov prop))))
   (overlays-in (point-min) (point-max))))

(defun org-typography-test--pairs ()
  (mapcar (lambda (ov)
            (buffer-substring-no-properties (1- (overlay-start ov)) (overlay-end ov)))
          (sort (org-typography-test--decorations 'before-string)
                (lambda (a b) (< (overlay-start a) (overlay-start b))))))

(ert-deftest org-typography-org-only ()
  (with-temp-buffer
    (should-error (org-typography-mode 1) :type 'user-error)
    (should-not org-typography-mode)
    (should-not org-typography--cookies)
    (should-error (org-typography-set-preset 'reading) :type 'user-error)
    (should-not (local-variable-p 'org-typography-preset))))

(ert-deftest org-typography-restores-locals-and-existing-remaps ()
  (org-typography-test--buffer "* Title\nText\n"
    (setq-local line-spacing 2 truncate-lines t word-wrap nil)
    (kill-local-variable 'word-wrap-by-category)
    (let* ((cookie (face-remap-add-relative 'org-level-1 :height 1.04))
           (before (copy-tree face-remapping-alist))
           (body (buffer-string)))
      (visual-line-mode 1)
      (org-typography-mode 1)
      (should word-wrap-by-category)
      (should (assq 'org-block face-remapping-alist))
      (should (assq 'org-table face-remapping-alist))
      (should (assq 'default face-remapping-alist))
      (should (equal line-spacing (if (>= emacs-major-version 31)
                                      '(0.15 . 0.15) 0.30)))
      (org-typography-mode 1)
      (org-typography-mode -1)
      (should visual-line-mode)
      (should (equal line-spacing 2))
      (should (local-variable-p 'line-spacing))
      (should-not (local-variable-p 'word-wrap-by-category))
      (should (equal before face-remapping-alist))
      (should (face-remap-remove-relative cookie))
      (should (equal body (buffer-string)))
      (should-not (buffer-modified-p)))))

(ert-deftest org-typography-switch-presets-without-stacking ()
  (org-typography-test--buffer "* Heading\n中文\n"
    (setq-local line-spacing 6)
    (org-typography-set-preset 'reading)
    (let ((n (length org-typography--cookies)))
      (should (= (org-typography--get :width) 72))
      (org-typography-set-preset 'writing)
      (should (= (org-typography--get :width) 80))
      (org-typography-refresh)
      (should (= n (length org-typography--cookies)))
      (should-error (org-typography-set-preset 'bogus) :type 'user-error)
      (should (eq org-typography-preset 'writing))
      (org-typography-set-preset 'compact)
      (should-not (assq 'default face-remapping-alist))
      (should (= line-spacing 6))
      (should (assq 'org-level-1 face-remapping-alist)))
    (with-temp-buffer
      (should-not org-typography-mode)
      (should (eq org-typography-preset (default-value 'org-typography-preset))))
    (org-typography-mode -1)
    (should-not org-typography--cookies)))

(ert-deftest org-typography-respects-changes-during-use ()
  (org-typography-test--buffer "Body"
    (org-typography-mode 1)
    (setq-local line-spacing 8)
    (let ((cookie (face-remap-add-relative 'default :height 1.3)))
      (org-typography-mode -1)
      (should (= line-spacing 8))
      (should (face-remap-remove-relative cookie)))))

(ert-deftest org-typography-features-are-independent ()
  (org-typography-test--buffer "* Title\n段落A\n"
    (setq-local org-typography-features '(headings) truncate-lines t)
    (let ((old line-spacing))
      (org-typography-mode 1)
      (should (assq 'org-level-1 face-remapping-alist))
      (should-not (assq 'default face-remapping-alist))
      (should (equal line-spacing old))
      (should truncate-lines)
      (should-not (memq #'org-typography--fit-all window-size-change-functions))
      (font-lock-ensure)
      (should-not (org-typography-test--decorations)))))

(ert-deftest org-typography-empty-preset-restores-wrap ()
  (org-typography-test--buffer "Plain"
    (setq-local org-typography-presets '((empty)) word-wrap nil)
    (org-typography-set-preset 'empty)
    (should word-wrap)
    (org-typography-mode -1)
    (should-not word-wrap)))

(ert-deftest org-typography-invalid-preset-rolls-back ()
  (org-typography-test--buffer "Test"
    (setq-local org-typography-presets '((broken :spacing 0.2 :heights (bad)))
                line-spacing 3 word-wrap nil)
    (should-error (org-typography-set-preset 'broken))
    (should-not org-typography-mode)
    (should-not word-wrap)
    (should (= line-spacing 3))
    (should-not org-typography--layout)
    (should-not org-typography--cookies)))

(ert-deftest org-typography-prose-only ()
  (org-typography-test--buffer
      (concat "#+title: 文A\n* 标题A\n:PROPERTIES:\n:KEY: 值B\n:END:\n"
              "中A文 第3章 中文 ABC ，A。 [[https://example.org/中A][文X]]\n"
              "代码 ~文X~ 和 =字B= 以及 $文X$\n"
              "| 中A | 文B |\n# 中A\n: 中A\n"
              "#+begin_src emacs-lisp\n(message \"中A\")\n#+end_src\n"
              "#+begin_example\n文A\n#+end_example\n")
    (setq-local org-typography-cjk-spacing 0.35)
    (org-typography-mode 1)
    (dotimes (_ 2)
      (font-lock-fontify-region (point-min) (point-max))
      (should (equal (org-typography-test--pairs) '("中A" "A文" "第3" "3章"))))
    (org-typography-mode -1)
    (font-lock-fontify-region (point-min) (point-max))
    (should-not (org-typography-test--decorations))))

(ert-deftest org-typography-technical-word-boundaries ()
  (org-typography-test--buffer
      (concat "选择C++开发与C#语言，提升10%后，载入GPU数据。\n"
              "保留 C++ 空格和 ~选C++写~ 以及 =增10%后=\n"
              "[[https://example.org/][在C#中]]\n| 提升10%后 |\n")
    (setq-local org-typography-cjk-spacing 0.35)
    (org-typography-mode 1)
    (font-lock-ensure)
    (should (equal (org-typography-test--pairs)
                   '("择C" "+开" "与C" "#语" "升1" "%后" "入G" "U数")))))

(ert-deftest org-typography-units-preserve-source-and-markup ()
  (org-typography-test--buffer
      (concat "* 128 GB\n容量128 GB和12.8 ms，带宽1.2 GB/s。\n"
              "错例 5 msx 6 gb 7  ms 8 GB123 9\tGB\n"
              "代码 ~2 GB~ =3 ms= [[https://example.org][4 GB]]\n"
              "| 128 GB |\n#+begin_src text\n99 GB\n#+end_src\n")
    (let ((original (buffer-string)) (org-typography-features '(keep-units)))
      (org-typography-mode 1)
      (dotimes (_ 2)
        (font-lock-fontify-region 1 (point-max))
        (let ((joins (org-typography-test--decorations 'after-string)))
          (should (= 3 (length joins)))
          (dolist (ov joins)
            (should (= (line-number-at-pos (overlay-start ov)) 2))
            (should (= 1 (- (overlay-end ov) (overlay-start ov))))
            (should (eq ?\s (char-after (overlay-start ov))))
            (should-not (invisible-p (overlay-start ov)))
            (should (equal "\u00a0" (overlay-get ov 'after-string)))
            (should (get-text-property 0 'display (overlay-get ov 'after-string)))
            (should (get-text-property 0 'cursor (overlay-get ov 'after-string))))))
      (goto-char 1)
      (search-forward "12.8 ms")
      (should (equal original (buffer-string)))
      (should-not (buffer-modified-p))
      (setq-local org-typography-units nil)
      (org-typography-refresh)
      (font-lock-ensure)
      (should-not (org-typography-test--decorations)))))

(ert-deftest org-typography-units-respect-existing-display ()
  (org-typography-test--buffer "10 mm\n"
    (let ((other (make-overlay 3 4)))
      (overlay-put other 'display " ")
      (org-typography-mode 1)
      (font-lock-ensure)
      (should-not (org-typography-test--decorations 'after-string))
      (org-typography-mode -1)
      (should (overlay-buffer other)))))

(ert-deftest org-typography-units-check-number-boundaries ()
  (org-typography-test--buffer
      (concat "IPv4 A record, HBM3 GB, F32 GB, v2.1 GHz, GPU_2 W.\n\n"
              "容量1,024 GB，耗时0.25 ms。 ~需 1 GB~\n\n"
              "延迟 12 ms 和 ~另需 4 GB~ 以及 [[file:test][5 GB]]。\n")
    (let ((org-typography-features '(keep-units)))
      (org-typography-mode 1)
      (font-lock-ensure)
      (let ((joins (org-typography-test--decorations 'after-string)))
        (should (= 3 (length joins)))
        (dolist (number '("1,024" "0.25" "12"))
          (goto-char (point-min))
          (search-forward number)
          (should (get-char-property (point) 'after-string)))))))

(ert-deftest org-typography-english-final-word-in-reading ()
  (org-typography-test--buffer
      "Keep this line\nin the same paragraph.\n\n#+begin_example\nFinal word.\n#+end_example\n"
    (org-typography-set-preset 'reading)
    (font-lock-ensure)
    (let ((joins (org-typography-test--decorations 'after-string)))
      (should (= (length joins) 1))
      (should (= (line-number-at-pos (overlay-start (car joins))) 2)))
    (org-typography-set-preset 'writing)
    (font-lock-ensure)
    (should-not (org-typography-test--decorations 'after-string))))

(ert-deftest org-typography-measure-fallback-and-options ()
  (org-typography-test--buffer "one ~two~\n"
    (setq-local org-typography-presets
                '((valid :width 63 :measure (alphabet . 2.8) :inline-code-height 0.96)
                  (bad :measure (unknown . 2))
                  (zero :measure (han . 0)) (invalid :caption-height -0.90)))
    (org-typography-set-preset 'valid)
    (should (= (org-typography--measure (selected-window))
               (* 63 (window-font-width nil 'fixed-pitch))))
    (cl-letf (((symbol-function 'org-typography--sample-width)
               (lambda (_win unit) (and (eq unit 'alphabet) 150))))
      (should (= 420 (org-typography--measure (selected-window)))))
    (dolist (face '(org-code org-verbatim))
      (should (member '(:height 0.96) (assq face face-remapping-alist))))
    (should-not (member '(:height 0.96) (assq 'org-block face-remapping-alist)))
    (dolist (bad '(bad zero invalid))
      (should-error (org-typography-set-preset bad) :type 'user-error))
    (should (eq org-typography-preset 'valid))))

(ert-deftest org-typography-spacing-follows-local-edits ()
  (org-typography-test--buffer "中A文\n\n第2章\n"
    (setq-local org-typography-cjk-spacing 0.35)
    (org-typography-mode 1)
    (font-lock-ensure)
    (let ((outside (car (last (sort (org-typography-test--decorations 'before-string)
                                    (lambda (a b) (< (overlay-start a) (overlay-start b))))))))
      (goto-char 2)
      (insert " ")
      (font-lock-fontify-region 1 (line-beginning-position 2))
      (should (equal (org-typography-test--pairs) '("A文" "第2" "2章")))
      (should (overlay-buffer outside))
      (delete-region (point-min) (line-beginning-position 2))
      (font-lock-fontify-region 1 (point-max))
      (should (equal (org-typography-test--pairs) '("第2" "2章"))))))

(ert-deftest org-typography-heading-and-paragraph-spacing ()
  (org-typography-test--buffer
      "* First\n\nOne\n\nTwo\n** Next\nBody\n\n** Spaced\nBody\n\n\nThree\n#+begin_example\nA\n\nB\n#+end_example\n"
    (org-typography-mode 1)
    (font-lock-ensure)
    (let ((headings (org-typography-test--decorations 'line-spacing))
          (gaps (org-typography-test--decorations 'face)))
      (should (= (length headings) 1))
      (should (= (line-number-at-pos (overlay-start (car headings))) 5))
      (should (= (length gaps) 3))
      (should (equal (sort (mapcar (lambda (o)
                                     (plist-get (overlay-get o 'face) :height))
                                   gaps) #'<)
                     '(0.30 0.60 1.10))))))

(ert-deftest org-typography-space-before-final-heading ()
  (org-typography-test--buffer "* First\n\n\n** Keep both blanks\nBody\n** Final"
    (org-typography-mode 1)
    (font-lock-ensure)
    (should (= 1 (length (org-typography-test--decorations))))
    (search-forward "Body")
    (let ((newline (point)))
      (beginning-of-line)
      (org-typography--decorate (1+ newline))
      (should (equal (get-char-property newline 'line-spacing) '(nil . 1.10)))
      (should-not (get-char-property (1+ newline) 'line-spacing)))))

(ert-deftest org-typography-heading-theme-scale ()
  (cl-letf (((symbol-function 'face-attribute) (lambda (&rest _) 1.25)))
    (should (= 1.20 (org-typography--height 'org-level-1 1.50)))
    (should (= 1.00 (org-typography--height 'org-level-1 1.10)))))

(ert-deftest org-typography-table-padding-only ()
  (org-typography-test--buffer
      (concat "| 方案  | Samples | 耗时 (ms) | 备注       |\n"
              "|-------+---------+-----------+------------|\n"
              "| Alpha |     128 |      12.8 | 首次运行   |\n\n"
              "|没空格|\n\n#+begin_src text\n| 中文 |\n#+end_src\n"
              "#+begin_example\n| 中文 |\n#+end_example\n")
    (let ((source (buffer-string)))
      (org-typography-mode 1)
      (should-not org-typography--tables) ; Batch Emacs has no graphical display.
      (setq org-typography--tables t)
      (dotimes (_ 2)
        (font-lock-fontify-region 1 (point-max))
        (let (columns)
          (dolist (ov (org-typography-test--decorations 'display))
            (should (= 1 (- (overlay-end ov) (overlay-start ov))))
            (should (eq ?\s (char-after (overlay-start ov))))
            (should (eq ?| (char-after (overlay-end ov))))
            (pcase (overlay-get ov 'display)
              (`(space :align-to (,column . width)) (push column columns))))
          (should (equal (sort columns #'<) '(8 30 43 43)))))
      (org-typography-mode -1)
      (should-not (org-typography-test--decorations))
      (should (equal source (buffer-string)))
      (should-not (buffer-modified-p)))))

(ert-deftest org-typography-table-respects-other-displays ()
  (org-typography-test--buffer "| 中文 | A |\n| [[https://example.org][中文]] | B |\n"
    (org-typography-mode 1)
    (setq org-typography--tables t)
    (let ((foreign (make-overlay 1 2)))
      (overlay-put foreign 'display "│")
      (font-lock-fontify-region 1 (point-max))
      (should-not (org-typography-test--decorations 'display))
      (should (equal "│" (overlay-get foreign 'display)))
      (delete-overlay foreign))
    (setq-local valign-mode t)
    (font-lock-fontify-region 1 (point-max))
    (should-not (org-typography-test--decorations 'display))
    (setq-local valign-mode nil)
    (font-lock-fontify-region 1 (point-max))
    (should (= 1 (length (org-typography-test--decorations 'display))))))

(ert-deftest org-typography-han-font-excludes-fixed-pitch ()
  (org-typography-test--buffer
      "* 标题\n正文 ~代码~ =原文=\n| 表格 |\n#+begin_src emacs-lisp\n;; 注释\n#+end_src\n"
    (org-typography-mode 1)
    (setq org-typography--han-face '(:family "Test"))
    (font-lock-fontify-region 1 (point-max))
    (should (equal (sort (mapcar (lambda (ov)
                                  (buffer-substring-no-properties
                                   (overlay-start ov) (overlay-end ov)))
                                (org-typography-test--decorations 'face))
                         #'string<)
                   (sort (list "标题" "正文") #'string<)))))

(ert-deftest org-typography-tags-lists-and-quotes ()
  (org-typography-test--buffer
      (concat "* Header    :a:b:\n\n- [ ] A task\n  - A child\n\n"
              "#+begin_quote\nAn excerpt\nSecond line\n#+end_quote\n\n"
              "#+begin_src text\n- A literal dash\n\nMore\n#+end_src\n")
    (let ((source (buffer-string)))
      (org-typography-mode 1)
      (setq org-typography--tags t org-typography--lists t
            org-typography--quote-prefix "  ")
      (font-lock-ensure)
      (should (equal (org-get-tags nil t) '("a" "b")))
      (search-forward "Header")
      (should (equal (get-char-property (point) 'display)
                     '(space :align-to (- right (6 . width)))))
      (search-forward "task")
      (should (equal (get-char-property (1- (point)) 'wrap-prefix) "      "))
      (search-forward "child")
      (should (equal (get-char-property (1- (point)) 'wrap-prefix) "    "))
      (search-forward "Second")
      (beginning-of-line)
      (org-typography--decorate (line-beginning-position 2))
      (should (equal (get-char-property (point) 'line-prefix) "  "))
      (should (equal (get-char-property (point) 'wrap-prefix) "  "))
      (search-forward "literal")
      (should-not (get-char-property (point) 'wrap-prefix))
      (forward-line 1)
      (should-not (cl-some (lambda (o) (overlay-get o 'org-typography))
                           (overlays-at (point))))
      (org-typography-mode -1)
      (should-not (org-typography-test--decorations))
      (should (equal (buffer-string) source))
      (should-not (buffer-modified-p)))))

(ert-deftest org-typography-preserves-foreign-prefixes ()
  (org-typography-test--buffer "- A task\n\n#+begin_quote\nAn excerpt\n#+end_quote\n"
    (let ((foreign (make-overlay 1 (point-max))))
      (overlay-put foreign 'wrap-prefix ">>>")
      (org-typography-mode 1)
      (setq org-typography--lists t org-typography--quote-prefix "  ")
      (font-lock-ensure)
      (should-not (org-typography-test--decorations 'wrap-prefix))
      (org-typography-mode -1)
      (should (equal (overlay-get foreign 'wrap-prefix) ">>>")))))

(ert-deftest org-typography-follows-org-rule-after-realignment ()
  (org-typography-test--buffer "| 方案   | x |\n|-------+---|\n| Alpha | y |\n"
    (org-typography-mode 1)
    (setq org-typography--tables t)
    (font-lock-ensure)
    (let ((ov (car (org-typography-test--decorations 'display))))
      (should (equal (overlay-get ov 'display) '(space :align-to (8 . width)))))))

(ert-deftest org-typography-read-only-narrowed-and-folded ()
  (org-typography-test--buffer "* First\n中A文\n** Child\nText\n* Next\n第3章\n"
    (setq-local org-typography-cjk-spacing 0.35)
    (let ((foreign (make-overlay 1 3))
          (text (buffer-string))
          (buffer-read-only t))
      (buffer-enable-undo)
      (org-fold-hide-subtree)
      (should (org-invisible-p (line-beginning-position 2)))
      (org-typography-mode 1)
      (font-lock-ensure)
      (should (org-typography-test--decorations))
      (save-restriction
        (narrow-to-region 1 3)
        (org-typography-mode -1)
        (should (= (point-max) 3)))
      (should (org-invisible-p (line-beginning-position 2)))
      (should (overlay-buffer foreign))
      (should-not (org-typography-test--decorations))
      (should (equal text (buffer-string)))
      (should-not buffer-undo-list)
      (should-not (buffer-modified-p)))))

(ert-deftest org-typography-cleanup-on-major-mode-change ()
  (org-typography-test--buffer "* First\nText\n* Next\n"
    (org-typography-mode 1)
    (font-lock-ensure)
    (should (org-typography-test--decorations))
    (fundamental-mode)
    (should-not (org-typography-test--decorations))
    (should-not org-typography-mode)))

(ert-deftest org-typography-margin-lifecycle ()
  (save-window-excursion
    (delete-other-windows)
    (org-typography-test--buffer "* One\n"
      (switch-to-buffer (current-buffer))
      (let ((w (selected-window)))
        (set-window-margins w 2 3)
        (setq-local org-typography-presets '((narrow :width 35)))
        (org-typography-set-preset 'narrow)
        (should (> (car (window-margins w)) 2))
        (let* ((first (window-margins w))
               (other (split-window-below)))
          (org-typography--fit-all)
          (should (equal first (window-margins w)))
          (should (equal first (window-margins other)))
          (org-typography-mode -1)
          (should (equal (window-margins w) '(2 . 3)))
          (should (equal (window-margins other) '(2 . 3))))
        (org-typography-mode 1)
        (set-window-margins w 4 5)
        (org-typography-mode -1)
        (should (equal (window-margins w) '(4 . 5)))))))

(ert-deftest org-typography-narrow-window ()
  (save-window-excursion
    (org-typography-test--buffer "One"
      (switch-to-buffer (current-buffer))
      (set-window-margins nil 1 2)
      (setq-local org-typography-presets '((wide :width 500)))
      (org-typography-set-preset 'wide)
      (should (equal (window-margins) '(1 . 2)))
      (org-typography-mode -1)
      (should (equal (window-margins) '(1 . 2))))))

(ert-deftest org-typography-export-does-not-change ()
  (org-typography-test--buffer "* Example\n:PROPERTIES:\n:CUSTOM_ID: sample\n:END:\n\n中A文 ~code~ 128 GB\n\nAnother paragraph.\n"
    (let* ((org-export-use-babel nil)
           (org-html-htmlize-output-type nil)
           (org-latex-prefer-user-labels t)
           (render (lambda (backend)
                     (org-export-as backend nil nil t '(:with-toc nil :with-section-numbers nil))))
           (html (funcall render 'html))
           (tex (funcall render 'latex)))
      (setq-local org-typography-cjk-spacing 0.35)
      (org-typography-mode 1)
      (font-lock-ensure)
      (should (org-typography-test--decorations))
      (should (equal html (funcall render 'html)))
      (should (equal tex (funcall render 'latex))))))

(ert-deftest org-typography-font-families-are-opt-in ()
  (org-typography-test--buffer "正文 Body\n"
    (should-not org-typography-han-fonts)
    (should-not org-typography-prose-fonts)
    (cl-letf (((symbol-function 'org-typography--family)
               (lambda (_) (ert-fail "Unexpected family lookup"))))
      (dolist (preset '(writing reading compact))
        (org-typography-set-preset preset)
        (should-not org-typography--han-face)
        (should-not (assq 'fixed-pitch face-remapping-alist))
        (should-not (member :family (flatten-tree face-remapping-alist)))))))

(ert-deftest org-typography-defers-to-mixed-pitch ()
  (org-typography-test--buffer "正文 Body\n"
    (setq-local mixed-pitch-mode t
                org-typography-han-fonts '("Test Han")
                org-typography-prose-fonts '("Test Latin"))
    (org-typography-mode 1)
    (should-not (assq 'default face-remapping-alist))
    (should-not (assq 'org-table face-remapping-alist))
    (should-not org-typography--han-face)))

(ert-deftest org-typography-keeps-existing-prose-font ()
  (org-typography-test--buffer "Prose"
    (variable-pitch-mode 1)
    (let ((before (copy-tree (assq 'default face-remapping-alist))))
      (org-typography-mode 1)
      (should (equal before (assq 'default face-remapping-alist)))
      (should (assq 'org-code face-remapping-alist))
      (org-typography-mode -1)
      (should buffer-face-mode)
      (should (equal before (assq 'default face-remapping-alist))))))

(ert-deftest org-typography-indent-and-numbering ()
  (org-typography-test--buffer "* Parent\n** Child\n\nBody\n"
    (org-indent-mode 1)
    (org-indent-indent-buffer)
    (org-num-mode 1)
    (forward-line 3)
    (let ((prefix (get-text-property (point) 'wrap-prefix)))
      (should prefix)
      (org-typography-mode 1)
      (font-lock-ensure)
      (should (equal prefix (get-text-property (point) 'wrap-prefix)))
      (org-typography-mode -1)
      (should org-num-mode)
      (should org-indent-mode)
      (should (equal prefix (get-text-property (point) 'wrap-prefix))))
    (org-num-mode -1)
    (org-indent-mode -1)))

(ert-deftest org-typography-split-recomputes-both-siblings ()
  (save-window-excursion
    (delete-other-windows)
    (org-typography-test--buffer "* One\n"
      (switch-to-buffer (current-buffer))
      (set-window-margins nil nil nil)
      (setq-local org-typography-presets
                  `((wide :width ,(- (window-body-width) 12))))
      (org-typography-set-preset 'wide)
      (should (car (window-margins)))
      (let ((right (split-window-right)))
        (org-typography--fit-all)
        (should (equal (window-margins) '(nil . nil)))
        (should (equal (window-margins right) '(nil . nil)))
        (delete-window right)
        (org-typography--fit-all)
        (should (car (window-margins)))
        (org-typography-mode -1)
        (should (equal (window-margins) '(nil . nil)))))))

(ert-deftest org-typography-split-before-redisplay ()
  (save-window-excursion
    (delete-other-windows)
    (org-typography-test--buffer "Body"
      (switch-to-buffer (current-buffer))
      (set-window-margins nil 1 2)
      (setq-local org-typography-presets
                  `((wide :width ,(- (window-body-width) 12))))
      (org-typography-set-preset 'wide)
      (let ((right (split-window-right)))
        (org-typography-mode -1)
        (should (equal (window-margins) '(1 . 2)))
        (should (equal (window-margins right) '(1 . 2)))))))

(ert-deftest org-typography-dense-paragraph-before-inline-markup ()
  (org-typography-test--buffer
      (concat (apply #'concat (make-list 100 "中A文。"))
              " ~中B文~ [[https://example.org/中C文][中D文]] 末段5行\n")
    (setq-local org-typography-cjk-spacing 0.35)
    (org-typography-mode 1)
    (font-lock-ensure)
    (let ((pairs (org-typography-test--pairs)))
      (should (= (length pairs) 202))
      (should (equal (last pairs 2) '("段5" "5行"))))))

(ert-deftest org-typography-babel-information-is-unchanged ()
  (org-typography-test--buffer
      "#+begin_src emacs-lisp :eval never\n(message \"中A文\")\n#+end_src\n"
    (let ((block (org-babel-get-src-block-info 'light)))
      (should (equal (car block) "emacs-lisp"))
      (setq-local org-typography-cjk-spacing 0.35)
      (org-typography-mode 1)
      (font-lock-ensure)
      (should-not (org-typography-test--pairs))
      (should (equal block (org-babel-get-src-block-info 'light))))))

;;; org-typography-test.el ends here
