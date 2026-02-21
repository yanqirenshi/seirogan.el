;;; seirogan-http.el --- GitHub API との HTTP 通信 -*- lexical-binding: t; -*-

;; Copyright (C) 2025 yanqi

;; Author: yanqi
;; Keywords: tools

;; This file is part of seirogan.

;;; Commentary:

;; GitHub REST API / raw.githubusercontent.com との HTTP 通信を担当する。
;; auth-source を使った認証トークン取得、ページネーション処理を含む。

;;; Code:

(require 'url)
(require 'url-http)
(require 'auth-source)
(require 'json)

;; --- カスタマイズ変数 ---

(defgroup seirogan-http nil
  "seirogan の HTTP 通信設定。"
  :group 'seirogan
  :prefix "seirogan-http-")

(defcustom seirogan-http-github-host "api.github.com"
  "GitHub API のホスト名。
GitHub Enterprise の場合はここを変更する。"
  :type 'string
  :group 'seirogan-http)

(defcustom seirogan-http-schema-repo "octokit/graphql-schema"
  "GraphQL スキーマを取得するリポジトリ（owner/repo 形式）。"
  :type 'string
  :group 'seirogan-http)

(defcustom seirogan-http-timeout 30
  "HTTP リクエストのタイムアウト秒数。"
  :type 'integer
  :group 'seirogan-http)

;; --- 認証 ---

(defun seirogan-http-get-token ()
  "auth-source から GitHub API トークンを取得する。
~/.authinfo または ~/.authinfo.gpg に以下の形式で設定:
  machine api.github.com login <user> password <token>

見つからない場合は nil を返す（認証なしでも動作するがレート制限あり）。"
  (let ((found (car (auth-source-search
                     :host seirogan-http-github-host
                     :max 1))))
    (when found
      (let ((secret (plist-get found :secret)))
        (if (functionp secret)
            (funcall secret)
          secret)))))

;; --- HTTP リクエスト ---

(defun seirogan-http--parse-response ()
  "現在のバッファから HTTP レスポンスをパースする。
戻り値: (status-code . headers-alist) を cons セルで返す。
ポイントはボディの先頭に移動する。"
  (goto-char (point-min))
  (unless (re-search-forward "^HTTP/[0-9.]+ \\([0-9]+\\)" nil t)
    (user-error "seirogan: HTTP レスポンスの解析に失敗しました"))
  (let ((status (string-to-number (match-string 1)))
        (headers nil)
        (header-end nil))
    ;; まず空行（ヘッダー終端）の位置を見つける
    (save-excursion
      (when (re-search-forward "\r?\n\r?\n" nil t)
        (setq header-end (match-beginning 0))))
    ;; ヘッダーをパース（空行の手前まで）
    (forward-line 1)
    (while (and (< (point) (or header-end (point-max)))
                (not (looking-at "[\r\n]*$"))
                (looking-at "\\([^:\r\n]+\\): \\([^\r\n]*\\)"))
      (push (cons (match-string 1)
                  (string-trim-right (match-string 2)))
            headers)
      (forward-line 1))
    ;; 空行を越えてボディの先頭へ
    (when header-end
      (goto-char header-end)
      (re-search-forward "\r?\n\r?\n" nil t))
    (cons status (nreverse headers))))

(defun seirogan-http--check-status (status url)
  "HTTP STATUS コードを検査し、エラーの場合は適切なメッセージを投げる。
URL はエラーメッセージに含める。"
  (unless (and (>= status 200) (< status 300))
    (pcase status
      (403 (user-error
            "seirogan: レート制限に達した可能性があります (HTTP 403)\n\
~/.authinfo に GitHub トークンを設定してください:\n\
  machine %s login <user> password <token>"
            seirogan-http-github-host))
      (404 (user-error "seirogan: リソースが見つかりません (HTTP 404): %s" url))
      (_   (user-error "seirogan: HTTP エラー %d: %s" status url)))))

(defun seirogan-http-request (url &optional token)
  "URL に HTTP GET リクエストを送信し、(body . headers-alist) を返す。
TOKEN が指定された場合は Authorization ヘッダーに含める。"
  (let ((url-request-method "GET")
        (url-request-extra-headers
         (append
          '(("Accept" . "application/vnd.github.v3+json")
            ("User-Agent" . "seirogan.el"))
          (when token
            `(("Authorization" . ,(format "token %s" token)))))))
    (condition-case err
        (with-current-buffer
            (url-retrieve-synchronously url t nil seirogan-http-timeout)
          (let* ((parsed (seirogan-http--parse-response))
                 (status (car parsed))
                 (headers (cdr parsed))
                 (body (buffer-substring-no-properties (point) (point-max))))
            (kill-buffer)
            (seirogan-http--check-status status url)
            (cons body headers)))
      (error
       (user-error "seirogan: ネットワークエラー: %s" (error-message-string err))))))

;; --- ページネーション ---

(defun seirogan-http--parse-link-header (link-header)
  "Link ヘッダーから次ページの URL を抽出する。
LINK-HEADER は Link ヘッダーの値文字列。
次ページが無い場合は nil を返す。"
  (when (and link-header
             (string-match "<\\([^>]+\\)>; rel=\"next\"" link-header))
    (match-string 1 link-header)))

;; --- タグ一覧取得 ---

(defun seirogan-http-fetch-tags ()
  "octokit/graphql-schema の全タグ名を取得する。
ページネーションを処理して全ページのタグを連結する。
戻り値: タグ名文字列のリスト（新しい順）。"
  (let ((url (format "https://%s/repos/%s/tags?per_page=100"
                     seirogan-http-github-host
                     seirogan-http-schema-repo))
        (token (seirogan-http-get-token))
        (all-tags nil)
        (page-count 0))
    (message "seirogan: タグ一覧を取得中...")
    (while url
      (setq page-count (1+ page-count))
      (when (> page-count 1)
        (message "seirogan: タグ一覧を取得中... (ページ %d)" page-count))
      (let* ((response (seirogan-http-request url token))
             (body (car response))
             (headers (cdr response))
             (tags-json (json-parse-string body
                                           :object-type 'alist
                                           :array-type 'list))
             (tag-names (mapcar (lambda (tag) (alist-get 'name tag))
                                tags-json))
             (link (cdr (assoc "Link" headers))))
        (setq all-tags (nconc all-tags tag-names))
        (setq url (seirogan-http--parse-link-header link))))
    (message "seirogan: %d 個のタグを取得しました" (length all-tags))
    all-tags))

;; --- スキーマ JSON ダウンロード ---

(defun seirogan-http-fetch-schema (tag)
  "指定した TAG のスキーマ JSON 文字列をダウンロードして返す。
TAG は octokit/graphql-schema のタグ名（例: \"v15.26.1\"）。"
  (message "seirogan: スキーマをダウンロード中 (%s)..." tag)
  (let* ((url (format "https://raw.githubusercontent.com/%s/%s/schema.json"
                      seirogan-http-schema-repo tag))
         (token (seirogan-http-get-token))
         (response (seirogan-http-request url token))
         (body (car response)))
    (message "seirogan: スキーマのダウンロードが完了しました (%d bytes)"
             (length body))
    body))

(provide 'seirogan-http)
;;; seirogan-http.el ends here
