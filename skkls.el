;;; skkls.el --- Client for skkls  -*- lexical-binding: t; -*-

;; Copyright (C) 2024  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; Version: 0.1.0
;; URL: https://github.com/conao3/skkls.el
;; Keywords: convenience
;; Package-Requires: ((emacs "29.1"))

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Enable `skkls-mode' to send printable keys to an SKK language server.
;; Customize `skkls-server-command' to select the server executable.

;;; Code:

(require 'jsonrpc)
(require 'seq)

(defgroup skkls nil
  "SKK input through a language server."
  :group 'leim)

(defcustom skkls-server-command '("skkls")
  "Program and arguments for the SKK language server over standard I/O."
  :type '(cons (string :tag "Program") (repeat (string :tag "Argument"))))

(defcustom skkls-request-timeout 2
  "Seconds to wait for a reply from the SKK language server."
  :type 'number)

(defcustom skkls-server-initialization-options nil
  "Server-specific JSON value to send as LSP initializationOptions.
Leave this nil to omit the field.  Use a plist or hash table for an
object and a vector for an array.  Settings apply to new sessions."
  :type 'sexp)

(defvar-local skkls--connection nil)
(defvar-local skkls--process nil)
(defvar-local skkls--context nil)
(defvar-local skkls--owner nil
  "Buffer that started the SKK session.
A cloned buffer inherits this value but does not own the session.")
(defvar skkls--active-buffers nil
  "Buffers whose SKK input is in progress on the current call stack.")

(defun skkls--stop ()
  "Close the SKK session for the current buffer.
Forget a session inherited from a cloned buffer without closing it."
  (let ((process (and (eq skkls--owner (current-buffer)) skkls--process)))
    (setq skkls--connection nil
          skkls--process nil
          skkls--context nil
          skkls--owner nil)
    (when (process-live-p process)
      (delete-process process))))

(defun skkls--request (connection method params)
  "Wait for a reply to METHOD with PARAMS on CONNECTION.
Let process callbacks finish before returning or signaling an error."
  (let ((process skkls--process)
        reply)
    (jsonrpc-async-request
     connection method params
     :timeout skkls-request-timeout
     :success-fn (lambda (result) (setq reply (cons t result)))
     :error-fn (lambda (error) (setq reply (cons nil (plist-get error :message))))
     :timeout-fn (lambda () (setq reply (cons nil "Request timed out"))))
    (while (null reply)
      (accept-process-output process 0.01)
      ;; Run the timers and sentinels that deliver replies and server exits.
      (accept-process-output nil (if (process-live-p process) 0 0.01)))
    (if (car reply)
        (cdr reply)
      (user-error "SKK server: %s" (cdr reply)))))

(defun skkls--connect ()
  "Start an SKK connection for the current buffer."
  (unless (and (consp skkls-server-command)
               (proper-list-p skkls-server-command)
               (seq-every-p #'stringp skkls-server-command)
               (not (equal (car skkls-server-command) "")))
    (user-error "Invalid skkls-server-command: expected a program and optional string arguments"))
  (unless (executable-find (car skkls-server-command))
    (user-error "SKK server executable not found: %s" (car skkls-server-command)))
  (let* ((owner (current-buffer))
         (name (make-temp-name "skkls-"))
         (stderr (format "*%s stderr*" name)))
    (setq skkls--owner owner)
    (unwind-protect
        (setq skkls--connection
              (apply
               #'make-instance
               'jsonrpc-process-connection
               :name name
               :notification-dispatcher #'ignore
               :process (lambda ()
                          (setq skkls--process
                                (make-process :name name
                                              :command skkls-server-command
                                              :connection-type 'pipe
                                              :stderr stderr
                                              :noquery t)))
               :on-shutdown (lambda (connection)
                              (jsonrpc-shutdown connection t)
                              (kill-buffer (jsonrpc-events-buffer connection))
                              (when (buffer-live-p owner)
                                (with-current-buffer owner
                                  (when (eq connection skkls--connection)
                                    (skkls--stop)))))
               (if (boundp 'jsonrpc-event-hook)
                   '(:events-buffer-config (:size 0))
                 '(:events-buffer-scrollback-size 0))))
      (unless skkls--connection
        (skkls--stop)
        (when-let* ((buffer (get-buffer stderr)))
          (kill-buffer buffer))))))

(defun skkls--editor-context ()
  "Return the state that ties the SKK session to the current edit."
  (list (point) (buffer-chars-modified-tick) (point-min) (point-max)))

(defun skkls--handle-actions (actions start)
  "Apply server ACTIONS as one edit, allowing deletions back to START."
  (unless (or (vectorp actions) (listp actions))
    (error "Invalid SKK action list"))
  (goto-char
   (save-excursion
     (atomic-change-group
       (mapc
        (lambda (action)
          (let* ((command (plist-get action :command))
                 (arguments (plist-get action :arguments))
                 (value (and (vectorp arguments)
                             (= (length arguments) 1)
                             (aref arguments 0))))
            (pcase command
              ("insert"
               (unless (stringp value)
                 (error "Invalid SKK insert action"))
               (insert value))
              ("delete-backward"
               (unless (and (natnump value) (<= value (- (point) start)))
                 (error "Invalid SKK backward deletion"))
               (delete-char (- value)))
              (_ (error "Unknown SKK action: %S" command)))))
        actions)
       (point)))))

(defun skkls--initialize-params ()
  "Return the parameters for starting an SKK language server session."
  (let ((params (list :processId (emacs-pid) :rootUri nil
                      :capabilities (make-hash-table))))
    (when skkls-server-initialization-options
      (setq params (plist-put params :initializationOptions
                              skkls-server-initialization-options)))
    params))

(defun skkls--check-context (buffer window context connection)
  "Check that BUFFER and WINDOW still have CONTEXT and CONNECTION."
  (unless (and (buffer-live-p buffer)
               (or (null window)
                   (and (window-live-p window)
                        (eq (window-buffer window) buffer))))
    (user-error "SKK input window or buffer closed"))
  (with-current-buffer buffer
    (unless (and (eq connection (bound-and-true-p skkls--connection))
                 (equal context (skkls--editor-context)))
      (user-error "SKK input context changed"))))

(defun skkls--input-key (key)
  "Send printable KEY to the server and apply its response."
  (when (memq (current-buffer) skkls--active-buffers)
    (user-error "SKK input is already pending in this buffer"))
  (let* ((buffer (current-buffer))
         (skkls--active-buffers (cons buffer skkls--active-buffers))
         (window (and (eq (window-buffer) buffer) (selected-window)))
         (context (skkls--editor-context))
         (completed nil))
    (unless (and (eq skkls--owner buffer)
                 (process-live-p skkls--process)
                 (equal context (cdr skkls--context)))
      (skkls--stop))
    (let ((start (or (car skkls--context) (point)))
          connection)
      (unwind-protect
          (condition-case err
              (progn
                (setq connection skkls--connection)
                (unless connection
                  (setq connection (skkls--connect))
                  (skkls--request connection :initialize (skkls--initialize-params))
                  (skkls--check-context buffer window context connection)
                  (jsonrpc-notify connection :initialized (make-hash-table)))
                (let ((actions
                       (skkls--request connection :workspace/executeCommand
                                       (list :command "inputKey" :arguments (vector key)))))
                  (skkls--check-context buffer window context connection)
                  (with-current-buffer buffer
                    (skkls--handle-actions actions start)
                    (setq skkls--context (cons start (skkls--editor-context))
                          completed t))))
            (jsonrpc-error
             (user-error "SKK server: %s" (error-message-string err))))
        (unless completed
          (when (buffer-live-p buffer)
            (with-current-buffer buffer
              (when (and connection (eq connection (bound-and-true-p skkls--connection)))
                (skkls--stop)))))))))

;;;###autoload
(defun skkls-reset-session ()
  "Discard the current SKK session without changing buffer text.
Leave `skkls-mode' enabled so the next printable key starts a new session."
  (interactive)
  (skkls--stop))

(defun skkls--cancel-input ()
  "Discard the SKK session when quitting."
  (when (eq this-command 'keyboard-quit)
    (skkls--stop)))

;;;###autoload
(define-minor-mode skkls-mode
  "Send printable keys to an SKK language server."
  :lighter " Skkls"
  :keymap (let ((map (make-sparse-keymap)))
            (dolist (key (number-sequence 32 126))
              (define-key map (vector key) #'skkls-self-insert))
            map)
  (if skkls-mode
      (progn
        (add-hook 'kill-buffer-hook #'skkls--stop nil t)
        (add-hook 'change-major-mode-hook #'skkls--stop nil t)
        (add-hook 'pre-command-hook #'skkls--cancel-input nil t))
    (remove-hook 'kill-buffer-hook #'skkls--stop t)
    (remove-hook 'change-major-mode-hook #'skkls--stop t)
    (remove-hook 'pre-command-hook #'skkls--cancel-input t)
    (skkls--stop)))

(defun skkls-self-insert (arg)
  "Send the last typed character to the SKK server ARG times."
  (interactive "p")
  (unless skkls-mode
    (user-error "Enable skkls-mode before sending SKK input"))
  (unless (characterp last-command-event)
    (user-error "SKK input requires a character event"))
  (when (> arg 0)
    (barf-if-buffer-read-only)
    (let ((key (char-to-string last-command-event)))
      (dotimes (_ arg)
        (skkls--input-key key)))))

(put 'skkls-self-insert 'delete-selection t)

(defun skkls-unload-function ()
  "Disable SKK input in all buffers before unloading the package."
  (dolist (buffer (buffer-list))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (when skkls-mode
          (skkls-mode -1)))))
  nil)

(provide 'skkls)

;;; skkls.el ends here
