;;; skkls-tests.el --- Tests for skkls -*- lexical-binding: t; -*-

(require 'ert)
(require 'skkls)

(defconst skkls-test--server
  (expand-file-name "mock-skkls.py" (file-name-directory load-file-name)))

(defmacro skkls-test--with-server (&rest body)
  `(let ((skkls-server-command (list "python3" skkls-test--server))
         (skkls-request-timeout 2))
     ,@body))

(defun skkls-test--type (keys)
  (mapc (lambda (key)
          (let ((last-command-event key))
            (call-interactively (lookup-key skkls-mode-map (vector key)))))
        keys))

(ert-deftest skkls-test-conversion-and-empty-result ()
  (skkls-test--with-server
   (with-temp-buffer
     (skkls-mode 1)
     (should-not skkls--process)
     (skkls-test--type "ka ")
     (should (equal (buffer-string) "蚊"))
     (skkls-test--type "!|\"")
     (should (equal (buffer-string) "科「\\\"😀」")))))

(ert-deftest skkls-test-rollback-and-reconnect ()
  (skkls-test--with-server
   (with-temp-buffer
     (insert "untouched")
     (skkls-mode 1)
     (dolist (key '("?" "^"))
       (skkls-test--type "k")
       (let ((process skkls--process)
             (connection skkls--connection)
             (cursor (point)))
         (should-error (skkls-test--type key))
         (should (equal (buffer-string) "untouchedk"))
         (should (= (point) cursor))
         (should-not (process-live-p process))
         (should-not (buffer-live-p (process-buffer process)))
         (should-not (buffer-live-p (jsonrpc-stderr-buffer connection)))
         (should-not skkls--connection))
       (delete-char -1))
     (skkls-test--type "a")
     (should (equal (buffer-string) "untoucheda")))))

(ert-deftest skkls-test-independent-buffers-and-reload ()
  (skkls-test--with-server
   (let ((second (generate-new-buffer " *skkls-test*")))
     (unwind-protect
         (with-temp-buffer
           (skkls-mode 1)
           (skkls-test--type "k")
           (let ((first skkls--process))
             (load "skkls" nil t)
             (skkls-mode 1)
             (with-current-buffer second
               (skkls-mode 1)
               (skkls-test--type "a")
               (should (equal (buffer-string) "a"))
               (should-not (eq first skkls--process)))
             (skkls-test--type "a")
             (should (equal (buffer-string) "か"))
             (should (eq first skkls--process))
             (skkls-mode -1)
             (skkls-mode -1)
             (should-not (process-live-p first))
             (with-current-buffer second
               (let ((process skkls--process))
                 (should (process-live-p process))
                 (fundamental-mode)
                 (should-not (process-live-p process))))))
       (kill-buffer second)))))

(ert-deftest skkls-test-narrowing-resets-input-context ()
  (skkls-test--with-server
   (with-temp-buffer
     (insert "前")
     (skkls-mode 1)
     (skkls-test--type "k")
     (let ((process skkls--process))
       (narrow-to-region 2 (point-max))
       (skkls-test--type "a")
       (should-not (process-live-p process))
       (should (equal (buffer-string) "ka")))
     (widen)
     (should (equal (buffer-string) "前ka")))))

(ert-deftest skkls-test-quit-and-timeout ()
  (skkls-test--with-server
   (with-temp-buffer
     (skkls-mode 1)
     (skkls-test--type "k")
     (let ((process skkls--process)
           (skkls-request-timeout 0.1))
       (should-error (skkls-test--type "~") :type 'user-error)
       (should-not (process-live-p process)))
     (skkls-test--type "k")
     (let ((process skkls--process)
           (timer (run-at-time 0.05 nil (lambda () (setq quit-flag t)))))
       (unwind-protect
           (should (eq 'interrupted
                       (condition-case nil (skkls-test--type "~")
                         (quit 'interrupted))))
         (cancel-timer timer))
       (should-not (process-live-p process)))
     (should (equal (buffer-string) "kk"))
     (should-not (overlays-in (point-min) (point-max))))))

(ert-deftest skkls-test-window-deleted-during-request ()
  (skkls-test--with-server
   (save-window-excursion
     (let ((window (split-window)))
       (with-temp-buffer
         (set-window-buffer window (current-buffer))
         (with-selected-window window
           (skkls-mode 1)
           (skkls-test--type "k")
           (let ((process skkls--process)
                 (timer (run-at-time 0.05 nil #'delete-window window)))
             (unwind-protect
                 (should-error (skkls-test--type "~") :type 'user-error)
               (cancel-timer timer))
             (should (equal (buffer-string) "k"))
             (should-not (process-live-p process)))))))))

(ert-deftest skkls-test-missing-executable-and-server-exit ()
  (with-temp-buffer
    (let ((skkls-server-command '("skkls-test-not-installed")))
      (skkls-mode 1)
      (should-error (skkls-test--type "k") :type 'user-error)
      (should-not skkls--process))
    (skkls-test--with-server
     (skkls-test--type "k")
     (let ((process skkls--process))
       (should-error (skkls-test--type "&") :type 'user-error)
       (should-not (process-live-p process))
       (skkls-test--type "a")
       (should (equal (buffer-string) "ka"))))))

(ert-deftest skkls-test-edit-and-quit-reset-session ()
  (skkls-test--with-server
   (with-temp-buffer
     (skkls-mode 1)
     (let ((last-command-event ?k))
       (skkls-self-insert 0)
       (should-not skkls--process))
     (skkls-test--type "k")
     (let ((process skkls--process))
       (insert "前")
       (skkls-test--type "a")
       (should-not (process-live-p process))
       (should (equal (buffer-string) "k前a")))
     (skkls-test--type "k")
     (let ((process skkls--process)
           (this-command 'keyboard-quit))
       (run-hooks 'pre-command-hook)
       (should-not (process-live-p process))
       (should-not skkls--connection)))))

(ert-deftest skkls-test-killing-buffer-closes-server ()
  (skkls-test--with-server
   (let ((buffer (generate-new-buffer " *skkls-test*")))
     (unwind-protect
         (with-current-buffer buffer
           (skkls-mode 1)
           (skkls-test--type "k")
           (let ((process skkls--process)
                 (events (jsonrpc-events-buffer skkls--connection)))
             (kill-buffer buffer)
             (should-not (process-live-p process))
             (should-not (buffer-live-p events))))
       (when (buffer-live-p buffer)
         (kill-buffer buffer))))))

(ert-deftest skkls-test-unload-closes-all-sessions ()
  (let ((first (generate-new-buffer " *skkls-unload-first*"))
        (second (generate-new-buffer " *skkls-unload-second*"))
        processes)
    (unwind-protect
        (progn
          (skkls-test--with-server
           (dolist (buffer (list first second))
             (with-current-buffer buffer
               (skkls-mode 1)
               (skkls-test--type "k")
               (push skkls--process processes))))
          (unload-feature 'skkls t)
          (dolist (process processes)
            (should-not (process-live-p process)))
          (require 'skkls)
          (skkls-test--with-server
           (with-current-buffer first
             (should-not skkls-mode)
             (skkls-mode 1)
             (skkls-test--type "a")
             (should (equal (buffer-string) "ka")))))
      (require 'skkls)
      (dolist (process processes)
        (when (process-live-p process)
          (delete-process process)))
      (kill-buffer first)
      (kill-buffer second))))

(ert-deftest skkls-test-insertion-requires-active-mode ()
  (skkls-test--with-server
   (with-temp-buffer
     (let ((last-command-event ?k))
       (unwind-protect
           (progn
             (should-error (skkls-self-insert 1) :type 'user-error)
             (should-not skkls--process)
             (should (equal (buffer-string) "")))
         (skkls--stop))))))

(ert-deftest skkls-test-killing-buffer-during-request ()
  (skkls-test--with-server
   (let ((buffer (generate-new-buffer " *skkls-kill-during-request*")))
     (unwind-protect
         (with-current-buffer buffer
           (skkls-mode 1)
           (skkls-test--type "k")
           (let* ((process skkls--process)
                  (timer (run-at-time 0.05 nil #'kill-buffer buffer)))
             (unwind-protect
                 (should-error (skkls-test--type "~") :type 'user-error)
               (cancel-timer timer))
             (should-not (process-live-p process))
             (should-not (buffer-live-p buffer))))
       (when (buffer-live-p buffer)
         (kill-buffer buffer))))))

(ert-deftest skkls-test-changing-mode-during-initialization ()
  (let ((skkls-server-command
         (list "python3" skkls-test--server "--slow-initialize")))
    (with-temp-buffer
      (skkls-mode 1)
      (let* ((buffer (current-buffer))
             process
             (timer (run-at-time 0.05 nil
                                 (lambda ()
                                   (with-current-buffer buffer
                                     (setq process skkls--process)
                                     (text-mode))))))
        (unwind-protect
            (should-error (skkls-test--type "k") :type 'user-error)
          (cancel-timer timer))
        (should process)
        (should-not (process-live-p process))
        (should (eq major-mode 'text-mode))
        (should (equal (buffer-string) ""))))))

;;; skkls-tests.el ends here
