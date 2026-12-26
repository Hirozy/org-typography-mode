;;; benchmark.el --- Timings for local comparisons -*- lexical-binding: t; -*-

(require 'benchmark)
(require 'org-typography-mode)

(let ((source (with-temp-buffer
                (dotimes (i 1000)
                  (insert (format "* Note %d\n" i)
                          "今天用Emacs打开3份笔记。\n\n"
                          "The next paragraph has an inline ~sample~.\n"
                          "| A | B |\n| 1 | 2 |\n"))
                (buffer-string))))
  (dolist (preset '(plain writing reading))
    (with-temp-buffer
      (insert source)
      (org-mode)
      (setq-local org-typography-cjk-spacing 0.35)
      (let* ((enable (benchmark-run 1
                       (unless (eq preset 'plain)
                         (org-typography-set-preset preset))))
             (full (benchmark-run 1 (font-lock-fontify-region 1 (point-max))))
             (local (benchmark-run 100 (font-lock-fontify-region 1 500))))
        (princ (format "%-8s %d chars | enable %.3fs | full %.3fs | 100 local passes %.3fs\n"
                       preset (length source) (car enable) (car full) (car local)))))))

;;; benchmark.el ends here
