EMACS ?= emacs
GUI = $(EMACS) -Q -L "$(CURDIR)" -l "$(CURDIR)/org-typography-mode.el"
BATCH = $(EMACS) -Q --batch -L .

.PHONY: check compile test demo bench test-gui test-modern
check: compile test

compile:
	$(BATCH) --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile org-typography-mode.el

test:
	$(BATCH) -l org-typography-mode.el -l test/org-typography-test.el -l test/structure-test.el -f ert-run-tests-batch-and-exit

demo:
	$(GUI) "$(CURDIR)/example.org" --eval '(when (display-graphic-p) (set-frame-width nil 116))' --eval '(setq-local org-typography-cjk-spacing 0.35)' -f org-typography-mode

bench:
	$(BATCH) -l org-typography-mode.el -l test/benchmark.el

test-gui:
	$(GUI) -l "$(CURDIR)/test/gui-smoke.el" -f org-typography-test--run-gui --kill

test-modern:
	$(BATCH) $(EXTRA_LOAD_PATH) -l org-typography-mode.el -l test/org-modern-test.el -f ert-run-tests-batch-and-exit
