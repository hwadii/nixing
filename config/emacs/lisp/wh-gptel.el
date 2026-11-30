;;; wh-gptel.el --- -*- lexical-binding: t -*-

;;; Commentary:

;;; Code:

(use-package gptel
  :ensure t
  :bind ((:map wh-map ("l" . gptel-menu)))
  :custom
  (gptel-default-mode 'org-mode)
  :config
  (defvar wh-gptel-xai
    (gptel-make-xai "xAI"
        :stream t
        :models '(grok-4.7 grok-4.6 grok-4.5 grok-4.3)
        :key #'gptel-api-key-from-auth-source)
    "xAI backend for gptel.")
  (defvar wh-gptel-mistral
    (gptel-make-openai "Mistral"
      :host "api.mistral.ai"
      :endpoint "/v1/chat/completions"
      :protocol "https"
      :stream t
      :key #'gptel-api-key-from-auth-source
      :models '(mistral-small-latest   ; cheapest, fine for quick edits
                mistral-medium-latest  ; mid-tier, pricier output
                mistral-large-latest   ; strongest general model
                codestral-latest))     ; code-focused
    "Mistral backend for gptel.")
  (setq gptel-backend wh-gptel-xai
        gptel-model 'grok-4.7))

(use-package gptel-agent
  :ensure t
  :config (gptel-agent-update))

(provide 'wh-gptel)

;;; wh-gptel.el ends here
