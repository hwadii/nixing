;;; wh-robot.el --- Project robot sessions -*- lexical-binding: t -*-

;;; Commentary:

;; Generalization of `tenderbolt-run-robot' for any project, including
;; Git worktrees.  Worktrees come from `magit-list-worktrees'; the main
;; checkout is the first record, as in Magit.  A session's buffer name
;; is the repository and the worktree's directory name in parentheses,
;; so two worktrees of the same project do not share a buffer.
;;
;; `wh-robot-worktrees' lists the checkouts.
;; `wh-robot-buffer-name' names a session.
;; `wh-run-robot' starts or reuses one in a given checkout.
;; `wh-robot' lists running sessions for the repository, in every
;; worktree, and can start one in a chosen worktree.  The prompt follows
;; `consult-ghostel': buffer names, with status and title in the
;; annotation, and a New section for creating a session.

;;; Code:

(require 'magit-core)
(require 'project)
(require 'seq)

(declare-function consult--multi "consult")
(declare-function consult--buffer-state "consult")
(declare-function consult--buffer-query "consult")
(declare-function consult--buffer-pair "consult" (buffer))
(declare-function ghostel-annotate-buffer "ghostel" (name))
(declare-function marginalia-annotate-buffer "marginalia" (cand))
(declare-function nerd-icons-icon-for-buffer "nerd-icons" (&rest arg-overrides))
(declare-function nerd-icons-icon-for-mode "nerd-icons" (mode &rest arg-overrides))
(declare-function embark--refine-multi-category "embark" (type target))
(defvar consult--buffer-display)
(defvar nerd-icons-completion-icon-size)
(defvar embark-transformer-alist)

(defgroup wh-robot nil
  "Project-scoped robot sessions."
  :group 'external)

(defcustom wh-robot-program "mise"
  "Program used to start a robot session.
See `wh-robot-arguments'."
  :type 'string
  :group 'wh-robot)

(defcustom wh-robot-arguments '("x" "--" "claude")
  "Arguments passed to `wh-robot-program'."
  :type '(repeat string)
  :group 'wh-robot)

(defvar wh-robot-worktree-history nil
  "History for the worktree section of `wh-robot'.")

(defvar wh-robot-history nil
  "History for `wh-robot'.")

(defvar-local wh-robot-root nil
  "Worktree or project root this robot session was started in.")
(put 'wh-robot-root 'permanent-local t)

(declare-function ghostel-exec "ghostel")
(declare-function ghostel-find-buffer-by-identity "ghostel")
(declare-function ghostel-next-instance "ghostel")

(defun wh-robot--normalize-root (root)
  "Return ROOT as a directory name suitable for comparison and identity."
  (if (file-remote-p root)
      (file-name-as-directory root)
    (abbreviate-file-name (file-name-as-directory (expand-file-name root)))))

(defun wh-robot--fallback-worktree (directory)
  "Return a synthetic `magit-list-worktrees' record for DIRECTORY."
  (list (list (directory-file-name (expand-file-name directory))
              nil nil nil nil nil nil)))

;;;###autoload
(defun wh-robot-worktrees (directory)
  "Return worktrees of the repository containing DIRECTORY.
This is `magit-list-worktrees', without checkouts whose path is missing.
The first element is the main worktree.  Each element has the form
\(PATH COMMIT BRANCH BARE DETACHED LOCKED PRUNABLE).  Outside a Git
repository, return one synthetic record for DIRECTORY."
  (let ((default-directory (file-name-as-directory (expand-file-name directory))))
    (or (and (magit-toplevel)
             (seq-filter (lambda (wt) (file-directory-p (car wt)))
                         (magit-list-worktrees)))
        (wh-robot--fallback-worktree directory))))

;;;###autoload
(defun wh-robot-current-worktree (directory worktrees)
  "Return the element of WORKTREES that contains DIRECTORY.
Match `magit-toplevel' of DIRECTORY against each worktree path.
WORKTREES is a value from `wh-robot-worktrees'.  Fall back to the
main worktree, which Magit lists first."
  (let ((top (or (magit-toplevel directory) directory)))
    (or (seq-find (lambda (wt) (file-equal-p (car wt) top)) worktrees)
        (car worktrees))))

;;;###autoload
(defun wh-robot-repository-name (directory &optional worktrees)
  "Return a stable repository name for DIRECTORY.
Linked worktrees share the main checkout's `project-name' when that
checkout is a project.  WORKTREES defaults to `wh-robot-worktrees'.
Otherwise use the current project's name, then the main worktree's
directory name."
  (let* ((worktrees (or worktrees (wh-robot-worktrees directory)))
         (main (caar worktrees))
         (main-proj (and main (project-current nil main)))
         (proj (project-current nil directory)))
    (or (and main-proj (project-name main-proj))
        (and proj (project-name proj))
        (and main (file-name-nondirectory (directory-file-name main)))
        (file-name-nondirectory (directory-file-name directory)))))

(defun wh-robot--head (worktree)
  "Return the branch or abbreviated commit checked out in WORKTREE.
WORKTREE is a `magit-list-worktrees' record.  BRANCH is already the
short ref name.  Detached checkouts use `magit-rev-abbrev'."
  (pcase-let ((`(,path ,commit ,branch ,_bare ,detached) worktree))
    (or branch
        (and commit
             (let ((default-directory (file-name-as-directory path)))
               (ignore-errors (magit-rev-abbrev commit))))
        (and detached "detached"))))

(defun wh-robot--worktree-name (path)
  "Return the directory name of worktree PATH."
  (file-name-nondirectory (directory-file-name path)))

;;;###autoload
(defun wh-robot-buffer-name (worktree repo-name)
  "Return the robot buffer name for WORKTREE.
REPO-NAME is the repository.  The worktree's directory name is in
parentheses."
  (format "*robot: %s (%s)*"
          repo-name
          (wh-robot--worktree-name (car worktree))))

(defun wh-robot--identity (root)
  "Return the ghostel identity alist for a robot session at ROOT.
Includes `command' so a bookmark can respawn the program."
  `((kind . robot)
    (project-root . ,(wh-robot--normalize-root root))
    (command . (,wh-robot-program . ,(copy-sequence wh-robot-arguments)))))

(defun wh-robot--same-root-p (buffer root)
  "Return non-nil if BUFFER belongs to the robot session at ROOT."
  (let* ((stored (buffer-local-value 'wh-robot-root buffer))
         (normalized (wh-robot--normalize-root root)))
    (or (and stored (equal stored normalized))
        (and (null stored)
             (file-equal-p (buffer-local-value 'default-directory buffer)
                           root)))))

(defun wh-robot--unique-buffer-name (worktree repo root)
  "Return a buffer name for WORKTREE at ROOT, in REPO.
Uses `wh-robot-buffer-name'.  If that name is already used by a session
for a different root, append ROOT so the two checkouts stay distinct."
  (let* ((name (wh-robot-buffer-name worktree repo))
         (buf (get-buffer name)))
    (if (and buf (not (wh-robot--same-root-p buf root)))
        (format "*robot: %s (%s)*"
                repo
                (abbreviate-file-name (directory-file-name root)))
      name)))

(defun wh-robot--find-session (name root identity)
  "Return an existing robot buffer for ROOT named NAME, or nil.
IDENTITY is matched first, so a renamed buffer is still found."
  (or (and (fboundp 'ghostel-find-buffer-by-identity)
           (ghostel-find-buffer-by-identity identity))
      (let ((buf (get-buffer name)))
        (and buf (wh-robot--same-root-p buf root) buf))))

(defun wh-robot--buffer-root (buffer)
  "Return the worktree root of robot BUFFER, or nil."
  (or (buffer-local-value 'wh-robot-root buffer)
      (let ((id (and (boundp 'ghostel-identity)
                     (buffer-local-value 'ghostel-identity buffer))))
        (and (eq (alist-get 'kind id) 'robot)
             (alist-get 'project-root id)))))

(defun wh-robot--sessions-at (path)
  "Return robot buffers whose root is PATH, most recent first."
  (seq-filter
   (lambda (buf)
     (let ((root (wh-robot--buffer-root buf)))
       (and root (file-equal-p root path))))
   (buffer-list)))

(defun wh-robot--project-sessions (worktrees)
  "Return robot buffers for any checkout in WORKTREES, most recent first."
  (seq-filter
   (lambda (buf)
     (let ((root (wh-robot--buffer-root buf)))
       (and root
            (seq-some (lambda (wt) (file-equal-p root (car wt)))
                      worktrees))))
   (buffer-list)))

(defun wh-robot--prefer-root (buffers root)
  "Return BUFFERS with those at ROOT moved to the front, stably."
  (if (null root)
      buffers
    (let (here there)
      (dolist (buf buffers)
        (let ((stored (wh-robot--buffer-root buf)))
          (if (and stored (file-equal-p stored root))
              (push buf here)
            (push buf there))))
      (nconc (nreverse here) (nreverse there)))))

(defun wh-robot--buffer-pairs (buffers)
  "Return Consult (name . buffer) pairs for BUFFERS, in that order.
Runs BUFFERS through `consult--buffer-query', so its filter applies."
  (consult--buffer-query :sort nil
                         :buffer-list buffers
                         :as #'consult--buffer-pair))

(defun wh-robot--annotate-session (cand)
  "Annotate robot buffer CAND like `consult-ghostel'.
The terminal status and title come first.  When Marginalia is loaded,
its buffer annotation follows."
  (let ((name (if (bufferp cand) (buffer-name cand) cand)))
    (concat
     (when-let* ((title (and (fboundp 'ghostel-annotate-buffer)
                             (ghostel-annotate-buffer name))))
       (if (facep 'marginalia-value)
           (propertize title 'face 'marginalia-value)
         title))
     (when (fboundp 'marginalia-annotate-buffer)
       (marginalia-annotate-buffer name)))))

(defun wh-robot--new-items (worktrees current repo)
  "Return New-section pairs for WORKTREES, CURRENT first in REPO.
Each car is the buffer name `wh-robot-buffer-name' would use.  The cdr
is the worktree path."
  (let ((ordered (if (and current (memq current worktrees))
                     (cons current (delq current (copy-sequence worktrees)))
                   worktrees)))
    (mapcar (lambda (wt)
              (cons (wh-robot-buffer-name wt repo) (car wt)))
            ordered)))

(defun wh-robot--annotate-new (path worktrees)
  "Return the branch checked out at PATH, or nil.
WORKTREES is the repository's checkout list."
  (when-let* ((wt (seq-find (lambda (w) (file-equal-p (car w) path)) worktrees)))
    (wh-robot--head wt)))

(defun wh-robot--icon-string (icon)
  "Return ICON as a completion prefix, or nil."
  (cond
   ((stringp icon) (concat icon " "))
   ((and (symbolp icon) (fboundp icon))
    (concat (funcall icon) " "))))

(defun wh-robot--ghost-icon ()
  "Return the `ghostel-mode' icon from `nerd-icons-mode-icon-alist'."
  (when (fboundp 'nerd-icons-icon-for-mode)
    (wh-robot--icon-string
     (nerd-icons-icon-for-mode
      'ghostel-mode
      :height (if (boundp 'nerd-icons-completion-icon-size)
                  nerd-icons-completion-icon-size
                1.0)))))

(defun wh-robot--setup-completion ()
  "Load Consult and the Ghostel nerd-icon integration."
  (require 'consult)
  (require 'nerd-icons nil t)
  (require 'nerd-icons-completion nil t))

(defun wh-robot--display (buffer &optional norecord)
  "Show BUFFER in the selected window, like `wh-run-robot'.
NORECORD is passed through to `pop-to-buffer'."
  (pop-to-buffer buffer
                 (append display-buffer--same-window-action
                         '((category . comint)))
                 norecord))

(defun wh-robot--usable-worktrees (directory)
  "Return non-bare worktrees of the repository at DIRECTORY."
  (seq-filter (lambda (wt) (not (nth 3 wt)))
              (wh-robot-worktrees directory)))

(with-eval-after-load 'nerd-icons-completion
  (cl-defmethod nerd-icons-completion-get-icon (cand (_cat (eql wh-robot-session)))
    "Ghost icon for a robot session, from the buffer's major mode.
Falls back to the `ghostel-mode' mapping when the buffer has no icon
of its own, so `nerd-icons-mode-icon-alist' stays the source of truth."
    (or (when-let* ((buf (get-buffer cand))
                    ((buffer-live-p buf)))
          (wh-robot--icon-string
           (with-current-buffer buf
             (nerd-icons-icon-for-buffer
              :height nerd-icons-completion-icon-size))))
        (wh-robot--ghost-icon)
        "")))

(defun wh-robot--embark-refine (type target)
  "Refine multi-category TARGET of TYPE for Embark.
Treat a live `wh-robot-session' buffer as a `buffer', so Embark offers
`embark-buffer-map', including `kill-buffer' on `k'.  Embark's own
refiner only unwraps a buffer object when the Consult category is
`buffer'.  Sessions use `wh-robot-session' so the ghost icon can stay
distinct, and would otherwise fall back to the general map.
Other candidates are passed to `embark--refine-multi-category'."
  (let ((mc (get-text-property 0 'multi-category target)))
    (if (and (eq (car mc) 'wh-robot-session)
             (buffer-live-p (cdr mc)))
        (cons 'buffer (buffer-name (cdr mc)))
      (embark--refine-multi-category type target))))

(with-eval-after-load 'embark
  (setf (alist-get 'multi-category embark-transformer-alist)
        #'wh-robot--embark-refine))

;;;###autoload
(defun wh-run-robot (&optional arg directory)
  "Run a robot session in the current project.
Pop to the existing session when one exists.  With prefix ARG, create a
new session instead of reusing one.

DIRECTORY, when non-nil, is a project or worktree root to use instead of
the current project.  The buffer name includes the repository and the
worktree's directory name in parentheses.
Return the buffer."
  (interactive "P")
  (require 'ghostel)
  (let* ((proj (unless directory (project-current t)))
         (root (file-name-as-directory
                (expand-file-name
                 (or directory (project-root proj)))))
         (worktrees (wh-robot-worktrees root))
         (worktree (wh-robot-current-worktree root worktrees))
         (repo (wh-robot-repository-name root worktrees))
         (name (wh-robot--unique-buffer-name worktree repo root))
         (base-identity (wh-robot--identity root))
         ;; Extra sessions must not share the base identity, or reuse
         ;; would pop whichever of them was used most recently.
         (identity (if arg
                       (append base-identity
                               `((instance . ,(ghostel-next-instance
                                               base-identity))))
                     base-identity))
         (existing (and (not arg)
                        (wh-robot--find-session name root base-identity))))
    (if existing
        (pop-to-buffer-same-window existing)
      (let ((default-directory root)
            (buf (generate-new-buffer name)))
        (with-current-buffer buf
          (setq default-directory root
                wh-robot-root (wh-robot--normalize-root root)))
        (pop-to-buffer-same-window buf)
        (ghostel-exec buf wh-robot-program (copy-sequence wh-robot-arguments)
                      identity)
        (with-current-buffer buf
          (setq wh-robot-root (wh-robot--normalize-root root)))
        buf))))

(defun wh-robot--create (path &optional force-new)
  "Start a robot session in worktree PATH.
When FORCE-NEW is non-nil, or PATH already has a session, start an
additional session.  Otherwise start the primary session, which
`wh-run-robot' can reuse.  Return the buffer."
  (wh-run-robot (or force-new (and (wh-robot--sessions-at path) t)) path))

;;;###autoload
(defun wh-robot (&optional arg directory)
  "Pick a robot session, or start one in a worktree.
Running sessions of this repository are listed regardless of which
worktree they were started in.  The New section lists worktrees;
selecting one starts a session there.  With prefix ARG, that start is
always an additional session.

DIRECTORY, when non-nil, is a project or worktree root to use instead
of the current project.  Return the selected or created buffer.

Running candidates are buffer names.  The annotation is the terminal
status and title, as in `consult-ghostel'.  Narrow with
`consult-narrow-key': `r' for running sessions, `n' to create one.
RET on the default jumps to this checkout's session, or starts one
when there is none."
  (interactive "P")
  (wh-robot--setup-completion)
  (let* ((directory (or directory (project-root (project-current t))))
         (worktrees (wh-robot--usable-worktrees directory))
         (current (wh-robot-current-worktree directory worktrees))
         (current-root (car current))
         (repo (wh-robot-repository-name directory worktrees))
         (sessions (wh-robot--prefer-root
                    (wh-robot--project-sessions worktrees)
                    current-root))
         (here (and current-root (wh-robot--sessions-at current-root)))
         (consult--buffer-display #'wh-robot--display)
         ;; Vertico preselects the first row, so the section that RET
         ;; should confirm comes first: this checkout's session, or the
         ;; checkout itself when it has none.
         (running
          (and sessions
               `( :name "Running"
                  :narrow ?r
                  :category wh-robot-session
                  :face consult-buffer
                  :history buffer-name-history
                  :default ,(and here t)
                  :state ,#'consult--buffer-state
                  :annotate ,#'wh-robot--annotate-session
                  :items ,(wh-robot--buffer-pairs sessions))))
         (new
          (and worktrees
               `( :name "New"
                  :narrow ?n
                  :category wh-robot-new
                  :face font-lock-constant-face
                  :history wh-robot-worktree-history
                  :default ,(not here)
                  :annotate ,(lambda (path)
                               (wh-robot--annotate-new path worktrees))
                  :items ,(wh-robot--new-items worktrees current repo))))
         (sources
          (or (delq nil (if here (list running new) (list new running)))
              (user-error "No worktrees for %s" directory)))
         (selected
          (consult--multi sources
                          :prompt (format "Robot buffer (%s): " repo)
                          :require-match t
                          :history 'wh-robot-history
                          :sort nil)))
    (unless (eq (plist-get (cdr selected) :match) t)
      (user-error "No robot selection"))
    (pcase (plist-get (cdr selected) :category)
      ('wh-robot-session
       (if (bufferp (car selected))
           (car selected)
         (get-buffer (car selected))))
      ('wh-robot-new (wh-robot--create (car selected) arg))
      (_ (user-error "No robot selection")))))

;;;###autoload
(use-package project
  :ensure nil
  :bind (:map project-prefix-map ("q" . wh-robot)))

(provide 'wh-robot)

;;; wh-robot.el ends here
