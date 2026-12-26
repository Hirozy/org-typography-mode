;;; structure-test.el --- Tests for optional fonts and detail sizes -*- lexical-binding: t; -*-

(require 'ert)
(require 'org-typography-mode)

(defun org-typography-test--styles (text attribute)
  "Collect typography face ATTRIBUTE values on the first character of TEXT."
  (save-excursion
    (goto-char (point-min))
    (search-forward text)
    (cl-loop for overlay in (overlays-at (match-beginning 0))
             for face = (overlay-get overlay 'face)
             when (and (overlay-get overlay 'org-typography)
                       (listp face) (plist-get face attribute))
             collect (plist-get face attribute))))

(ert-deftest org-typography-han-after-shared-punctuation ()
  (with-temp-buffer
    (insert "“中文”后文——破折号……省略号。 English “words”\n"
            "演示文本 ~代码~\n| 表格 |\n")
    (org-mode)
    (org-typography-mode 1)
    (setq org-typography--han-face '(:family "Test Han"))
    (search-backward "示")
    (overlay-put (make-overlay (point) (1+ (point))) 'display "X")
    (font-lock-fontify-region (point-min) (point-max))
    (dolist (text '("中文" "后文" "破折号" "省略号" "演" "文本"))
      (should (equal '("Test Han") (org-typography-test--styles text :family))))
    (dolist (text '("“" "”" "—" "…" "English" "示" "代码" "表格"))
      (should-not (org-typography-test--styles text :family)))))

(ert-deftest org-typography-distinct-detail-sizes ()
  (with-temp-buffer
    (insert "#+CAPTION[short]: Long caption\n| table |\n\n"
            "#+begin_quote\nQuoted ~literal~\nSecond line\n"
            "#+begin_src text\n#+caption: fake\nSource text\n#+end_src\n"
            "After source\n#+end_quote\n\n"
            "Reference [fn:test]\n\n[fn:test] Footnote =verbatim=\n"
            "Continuation\n\n* Next\nOrdinary text\n")
    (org-mode)
    (set-buffer-modified-p nil)
    (let ((original (buffer-string))
          (org-typography-features '(detail-sizes))
          (org-typography-presets '((sample :quote-height 0.96
                                           :caption-height 0.91
                                           :footnote-height 0.89))))
      (org-typography-set-preset 'sample)
      (font-lock-fontify-region (point-min) (point-max))
      (dotimes (_ 2)
        (goto-char (point-min))
        (search-forward "Second")
        (beginning-of-line)
        (org-typography--decorate (line-beginning-position 2)))
      (dolist (text '("Quoted" "Second line" "After source"))
        (should (equal '(0.96) (org-typography-test--styles text :height))))
      (should (equal '(0.91) (org-typography-test--styles "Long caption" :height)))
      (dolist (text '("Footnote" "Continuation"))
        (should (equal '(0.89) (org-typography-test--styles text :height))))
      (dolist (text '("#+CAPTION" "short" "table" "begin_quote" "literal" "fake"
                      "Source text" "end_quote" "Reference" "[fn:test]" "verbatim"
                      "Ordinary text"))
        (should-not (org-typography-test--styles text :height)))
      (org-typography-mode -1)
      (should-not (org-typography-test--styles "Second line" :height))
      (should-not (buffer-modified-p))
      (should (equal original (buffer-string))))))

(ert-deftest org-typography-detail-sizes-respect-feature-selection ()
  (with-temp-buffer
    (insert "#+begin_quote\nText\n#+end_quote\n")
    (org-mode)
    (let ((org-typography--layout '(sample :quote-height 0.96))
          (org-typography-features '(quote-indent)))
      (goto-char (point-min))
      (org-typography--detail-sizes (point-max))
      (should-not (org-typography-test--styles "Text" :height)))))

(ert-deftest org-typography-quote-prefix-per-line ()
  (with-temp-buffer
    (insert "#+begin_quote\nFirst\nSecond\n#+begin_src text\nLiteral\n#+end_src\n#+end_quote\n")
    (org-mode)
    (goto-char 1)
    (forward-line 2)
    (overlay-put (make-overlay (point) (line-end-position)) 'wrap-prefix ">>")
    (goto-char 1)
    (let ((org-typography--quote-prefix "  "))
      (org-typography--quote-prefixes (point-max)))
    (goto-char 1)
    (forward-line 1)
    (should (equal (get-char-property (point) 'wrap-prefix) "  "))
    (forward-line 1)
    (should (equal (get-char-property (point) 'wrap-prefix) ">>"))
    (should-not (get-char-property (point) 'line-prefix))
    (forward-line 2)
    (should-not (get-char-property (point) 'wrap-prefix))))

(ert-deftest org-typography-skip-unconfigured-footnote-body ()
  (with-temp-buffer
    (insert "[fn:test] First\n" (apply #'concat (make-list 100 "Next line\n"))
            "\n* Heading\n#+caption: A caption\n| value |\n")
    (org-mode)
    (goto-char 1)
    (let ((org-typography--layout '(sample :caption-height 0.91))
          (org-typography-features '(detail-sizes))
          (original (symbol-function 'org-element-at-point))
          (calls 0))
      (cl-letf (((symbol-function 'org-element-at-point)
                 (lambda (&rest args) (cl-incf calls) (apply original args))))
        (org-typography--detail-sizes (point-max)))
      (should (< calls 10))
      (should-not (org-typography-test--styles "Next line" :height))
      (should (equal '(0.91) (org-typography-test--styles "A caption" :height))))))

;;; structure-test.el ends here
