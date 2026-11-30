;;; wh-tenderbolt.el --- -*- lexical-binding: t -*-

;;; Commentary: Extensions for interacting with Tenderbolt tools

;;; Code:

(require 'project)
(require 's)
(require 'transient)

(declare-function ghostel-exec "ghostel")

;;;###autoload
(defun tenderbolt-compile-frontend ()
  "Compile the Tenderbolt frontend with the correct `default-directory'."
  (interactive)
  (let* ((root (project-root (project-current t)))
        (default-directory (file-name-concat root "frontend"))
        (compilation-buffer-name-function (lambda (_) "*tenderbolt: tsc*")))
    (compile "yarn typecheck")))

;;;###autoload
(defun tenderbolt-test-frontend (&optional arg)
  "Test the Tenderbolt frontend with the correct `default-directory'.
If ARG is given, then prompt with `completing-read' for a file."
  (interactive "P")
  (let* ((pr (project-current t))
         (root (project-root pr))
         (files (project-files pr))
         (default-directory (file-name-concat root "frontend"))
         (compilation-buffer-name-function (lambda (_) "*tenderbolt: vitest*")))
    (compile (if arg
                 (format "yarn test --run %s"
                         (shell-quote-argument
                          (file-relative-name
                           (funcall project-read-file-name-function "Select file to test" files nil 'file-name-history)
                           default-directory)))
               "yarn test"))))

;;;###autoload
(defun tenderbolt-test-backend (&optional arg)
  "Run the Tenderbolt backend tests with `tb test'.
If ARG is given, then prompt with `completing-read' for a test file."
  (interactive "P")
  (let* ((pr (project-current t))
         (root (project-root pr))
         (default-directory (file-name-concat root "backend/"))
         (files (seq-filter (lambda (f)
                              (and (file-in-directory-p f default-directory)
                                   (string-match-p "/test_[^/]*\\.py\\'" f)))
                            (project-files pr)))
         (compilation-buffer-name-function (lambda (_) "*tenderbolt: pytest*")))
    (compile (if arg
                 (format "tb test %s"
                         (shell-quote-argument
                          (file-relative-name
                           (funcall project-read-file-name-function "Select file to test" files nil 'file-name-history)
                           default-directory)))
               "tb test"))))

;;;###autoload
(defun tenderbolt-run-frontend ()
  "Run the Tenderbolt frontend using pitchfork."
  (interactive)
  (ghostel-shell-command "mise x -- pitchfork start -f ui"))

;;;###autoload
(defun tenderbolt-run-robot (&optional arg)
  "Run a robot session in the current project.
See `wh-run-robot'.  ARG is passed through."
  (interactive "P")
  (require 'wh-robot)
  (wh-run-robot arg))

(defvar tenderbolt-go-robot-history nil
  "History for `tenderbolt-go-robot'.")

;;;###autoload
(defun tenderbolt-go-robot (prompt)
  "Send PROMPT to robot."
  (interactive (list (read-string "Prompt: " nil 'tenderbolt-go-robot-history)))
  (let* ((proj (project-current t))
         (default-directory (project-root proj))
         (name (generate-new-buffer "*robot-prompt: tenderbolt*"))
         (buf (get-buffer-create name))
         (shell-file-name "fish")
         (command (list "claude" "--model" "opus" "--effort" "medium" "-p" prompt)))
    (with-current-buffer buf
      (erase-buffer)
      (markdown-mode))
    (make-process
     :name "robot-prompt"
     :buffer buf
     :command command
     :sentinel (lambda (p _event)
                 (unless (process-live-p p)
                   (with-current-buffer buf
                     (let ((inhibit-read-only t))
                       (ansi-color-filter-region (point-min) (point-max)))
                     (view-mode 1)))))
    (switch-to-buffer buf)))

;;;###autoload
(defun tenderbolt-run-django-shell ()
  "Run a Django shell session within Tenderbolt.
If a session already exists, pop to its buffer."
  (interactive)
  (let* ((proj (project-current t))
         (default-directory (project-root proj))
         (name "*django-shell: tenderbolt*")
         (existing (get-buffer name)))
    (unless existing
      (let ((buf (get-buffer-create name)))
        (ghostel-exec buf "tb" '("shell"))))
    (pop-to-buffer-same-window name)))

;;;###autoload
(defun tenderbolt-run-node-shell ()
  "Run a Node shell within Tenderbolt.
If a session already exists, pop to its buffer."
  (interactive)
  (let* ((proj (project-current "~/dev/tenderbolt/tenderbolt"))
         (default-directory (expand-file-name "frontend/" (project-root proj)))
         (name "*node-shell: tenderbolt*")
         (buf (make-comint-in-buffer "node-shell: tenderbolt"
                                     "*node-shell: tenderbolt*"
                                     "node" nil "-i")))
    (pop-to-buffer-same-window name)))

(defvar-keymap tenderbolt-mode-map
  :doc "Keymap for `tenderbolt-mode'."
  "C-c a" #'tenderbolt-menu)

(transient-define-prefix tenderbolt-menu ()
  "Invoke a command under Tenderbolt project."
  ["Tenderbolt commands"
   ["Robot"
    ("b" "Interactive" tenderbolt-run-robot)
    ("g" "Prompt" tenderbolt-go-robot)]
   ["Backend"
    ("s" "Django Shell" tenderbolt-run-django-shell)
    ("T" "Tests" tenderbolt-test-backend)]
   ["Frontend"
    ("r" "Run" tenderbolt-run-frontend)
    ("t" "Tests" tenderbolt-test-frontend)
    ("c" "Typecheck" tenderbolt-compile-frontend)]])

;;;###autoload
(define-minor-mode tenderbolt-mode
  "Tenderbolt minor mode."
  :lighter "Tenderbolt"
  :keymap tenderbolt-mode-map)

(provide 'wh-tenderbolt)

;;; wh-tenderbolt.el ends here
