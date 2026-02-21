;;; seirogan.el --- GitHub GraphQL スキーマから EIEIO クラスを自動生成 -*- lexical-binding: t; -*-

;; Copyright (C) 2025 yanqi

;; Author: yanqi
;; Version: 0.1.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: tools, github, graphql
;; URL: https://github.com/yanqi/seirogan.el

;; This file is not part of GNU Emacs.

;;; Commentary:

;; seirogan.el は GitHub GraphQL API v4 のスキーマ定義から
;; EIEIO (defclass) クラスを自動生成する Emacs Lisp パッケージです。
;;
;; 主な機能:
;; - octokit/graphql-schema リポジトリからスキーマバージョン一覧を取得
;; - 対話的にバージョンを選択してスキーマ JSON をダウンロード
;; - GraphQL の全型（OBJECT, INTERFACE, UNION, ENUM, INPUT_OBJECT, SCALAR）を
;;   EIEIO defclass として Emacs Lisp ファイルに出力
;;
;; 使い方:
;;   M-x seirogan-generate
;;
;; 認証設定:
;;   ~/.authinfo に以下の形式でトークンを設定:
;;   machine api.github.com login <user> password <token>

;;; Code:

(require 'seirogan-http)
(require 'seirogan-schema)
(require 'seirogan-types)
(require 'seirogan-codegen)

;; --- カスタマイズ変数 ---

(defgroup seirogan nil
  "GitHub GraphQL スキーマから EIEIO クラスを自動生成。"
  :group 'tools
  :prefix "seirogan-")

(defcustom seirogan-output-directory
  (expand-file-name "generated" (file-name-directory
                                  (or load-file-name
                                      buffer-file-name
                                      default-directory)))
  "生成ファイルの出力先ディレクトリ。"
  :type 'directory
  :group 'seirogan)

(defcustom seirogan-output-filename "seirogan-generated.el"
  "生成ファイルのファイル名。"
  :type 'string
  :group 'seirogan)

;; --- ユーティリティ ---

(defun seirogan--ensure-output-directory ()
  "出力ディレクトリが存在することを確認し、なければ作成する。"
  (unless (file-directory-p seirogan-output-directory)
    (make-directory seirogan-output-directory t))
  (unless (file-writable-p seirogan-output-directory)
    (user-error "seirogan: 出力ディレクトリに書き込めません: %s"
                seirogan-output-directory)))

(defun seirogan--output-path ()
  "出力ファイルのフルパスを返す。"
  (expand-file-name seirogan-output-filename seirogan-output-directory))

;; --- メインコマンド ---

;;;###autoload
(defun seirogan-generate ()
  "GitHub GraphQL スキーマから EIEIO クラスを対話的に生成する。
octokit/graphql-schema のタグ一覧を取得し、バージョンを選択後、
スキーマ JSON をダウンロードしてクラスファイルを生成する。"
  (interactive)
  ;; 1. 出力ディレクトリの確認
  (seirogan--ensure-output-directory)
  ;; 2. タグ一覧を取得
  (let* ((tags (seirogan-http-fetch-tags))
         (_ (unless tags
              (user-error "seirogan: タグが見つかりませんでした")))
         ;; 3. タグを選択
         (selected-tag (completing-read
                        "seirogan: スキーマバージョンを選択: "
                        tags nil t nil nil (car tags)))
         ;; 4. スキーマ JSON をダウンロード
         (json-string (seirogan-http-fetch-schema selected-tag))
         ;; 5. JSON をパース
         (types (seirogan-schema-parse json-string))
         ;; 6. 出力パス
         (output-file (seirogan--output-path)))
    ;; 7. クラス生成
    (seirogan-codegen-generate-all types selected-tag output-file)
    ;; 8. 結果表示
    (when (y-or-n-p "seirogan: 生成ファイルを開きますか？")
      (find-file output-file))))

;;;###autoload
(defun seirogan-generate-from-file (schema-file &optional output-file)
  "ローカルの SCHEMA-FILE からクラスを生成する。
OUTPUT-FILE が省略された場合は標準の出力パスを使用する。
デバッグやオフライン使用に便利。"
  (interactive "fスキーマ JSON ファイル: ")
  (seirogan--ensure-output-directory)
  (let* ((json-string (with-temp-buffer
                        (insert-file-contents schema-file)
                        (buffer-string)))
         (types (seirogan-schema-parse json-string))
         (output (or output-file (seirogan--output-path)))
         (tag (format "local:%s" (file-name-nondirectory schema-file))))
    (seirogan-codegen-generate-all types tag output)
    (when (called-interactively-p 'interactive)
      (when (y-or-n-p "seirogan: 生成ファイルを開きますか？")
        (find-file output)))))

(provide 'seirogan)
;;; seirogan.el ends here
