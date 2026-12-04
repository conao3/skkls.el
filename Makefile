EMACS ?= emacs

.PHONY: build lint test check clean
build:
	$(EMACS) -Q --batch --eval '(setq byte-compile-error-on-warn t)' -f batch-byte-compile skkls.el

lint:
	$(EMACS) -Q --batch -l checkdoc --eval '(checkdoc-file "skkls.el")'

test: build
	$(EMACS) -Q --batch -L . -l test/skkls-tests.el -f ert-run-tests-batch-and-exit

check: lint test

clean:
	rm -f skkls.elc
