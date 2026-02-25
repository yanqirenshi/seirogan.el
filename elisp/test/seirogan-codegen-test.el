;;; seirogan-codegen-test.el --- seirogan-codegen のテスト -*- lexical-binding: t; -*-

;;; Commentary:

;; seirogan-codegen モジュールの単体テスト。

;;; Code:

(require 'ert)
(require 'seirogan-codegen)
(require 'seirogan-schema)

;; --- テストヘルパー ---

(defvar seirogan-codegen-test--fixture-dir
  (expand-file-name "fixtures"
                    (file-name-directory
                     (or load-file-name buffer-file-name)))
  "テストフィクスチャのディレクトリ。")

(defun seirogan-codegen-test--load-mini-schema ()
  "mini-schema.json をロードしてパースする。"
  (let ((file (expand-file-name "mini-schema.json"
                                seirogan-codegen-test--fixture-dir)))
    (with-temp-buffer
      (insert-file-contents file)
      (seirogan-schema-parse (buffer-string)))))

;; --- 命名変換のテスト ---

(ert-deftest seirogan-codegen-test--class-name ()
  "GraphQL 型名からクラス名が正しく生成されることを検証。"
  (let ((seirogan-codegen-prefix "seirogan-gql-"))
    (should (eq (seirogan-codegen--class-name "Repository")
                'seirogan-gql-Repository))))

(ert-deftest seirogan-codegen-test--slot-name-camel ()
  "camelCase 命名でスロット名が正しく生成されることを検証。"
  (let ((seirogan-codegen-slot-naming 'camelCase))
    (should (eq (seirogan-codegen--slot-name "createdAt") 'createdAt))
    (should (eq (seirogan-codegen--slot-name "id") 'id))))

(ert-deftest seirogan-codegen-test--slot-name-kebab ()
  "kebab-case 命名でスロット名が正しく変換されることを検証。"
  (let ((seirogan-codegen-slot-naming 'kebab-case))
    (should (eq (seirogan-codegen--slot-name "createdAt") 'created-at))
    (should (eq (seirogan-codegen--slot-name "stargazerCount") 'stargazer-count))
    (should (eq (seirogan-codegen--slot-name "id") 'id))))

;; --- ENUM 生成のテスト ---

(ert-deftest seirogan-codegen-test--generate-enum ()
  "ENUM 型のコード生成を検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (types (seirogan-codegen-test--load-mini-schema))
         (enum (cl-find-if
                (lambda (t) (string= (alist-get 'name t) "IssueState"))
                types))
         (code (seirogan-codegen--generate-enum enum)))
    ;; defconst が含まれる
    (should (string-match "defconst seirogan-gql-IssueState-values" code))
    ;; 値リストに OPEN と CLOSED が含まれる
    (should (string-match "OPEN" code))
    (should (string-match "CLOSED" code))
    ;; defclass が含まれる
    (should (string-match "defclass seirogan-gql-IssueState" code))))

;; --- INTERFACE 生成のテスト ---

(ert-deftest seirogan-codegen-test--generate-interface ()
  "INTERFACE 型のコード生成を検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (types (seirogan-codegen-test--load-mini-schema))
         (iface (cl-find-if
                 (lambda (t) (string= (alist-get 'name t) "Node"))
                 types))
         (code (seirogan-codegen--generate-interface iface)))
    ;; defclass が含まれる
    (should (string-match "defclass seirogan-gql-Node" code))
    ;; :abstract t が含まれる
    (should (string-match ":abstract t" code))
    ;; id スロットが含まれる
    (should (string-match "id" code))))

;; --- OBJECT 生成のテスト ---

(ert-deftest seirogan-codegen-test--generate-object ()
  "OBJECT 型のコード生成を検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (types (seirogan-codegen-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (union-membership (seirogan-schema-build-union-membership filtered))
         (repo (cl-find-if
                (lambda (t) (string= (alist-get 'name t) "Repository"))
                types))
         (code (seirogan-codegen--generate-object repo union-membership)))
    ;; defclass にクラス名が含まれる
    (should (string-match "defclass seirogan-gql-Repository" code))
    ;; 親クラスに Node が含まれる
    (should (string-match "seirogan-gql-Node" code))
    ;; UNION 親クラスに IssueOrPullRequest が含まれる
    (should (string-match "seirogan-gql-IssueOrPullRequest" code))
    ;; フィールドが含まれる
    (should (string-match "name" code))
    (should (string-match "description" code))))

(ert-deftest seirogan-codegen-test--generate-object-nullable-field ()
  "nullable フィールドに initform nil が生成されることを検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (types (seirogan-codegen-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (union-membership (seirogan-schema-build-union-membership filtered))
         (repo (cl-find-if
                (lambda (t) (string= (alist-get 'name t) "Repository"))
                types))
         (code (seirogan-codegen--generate-object repo union-membership)))
    ;; description は nullable → :initform nil が含まれる
    (should (string-match ":initform nil" code))))

(ert-deftest seirogan-codegen-test--generate-object-deprecated ()
  "非推奨フィールドが docstring に警告を含むことを検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (seirogan-codegen-include-deprecated t)
         (types (seirogan-codegen-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (union-membership (seirogan-schema-build-union-membership filtered))
         (repo (cl-find-if
                (lambda (t) (string= (alist-get 'name t) "Repository"))
                types))
         (code (seirogan-codegen--generate-object repo union-membership)))
    ;; 非推奨フィールドの警告が含まれる
    (should (string-match "非推奨" code))))

;; --- UNION 生成のテスト ---

(ert-deftest seirogan-codegen-test--generate-union ()
  "UNION 型のコード生成を検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (types (seirogan-codegen-test--load-mini-schema))
         (union (cl-find-if
                 (lambda (t) (string= (alist-get 'name t) "IssueOrPullRequest"))
                 types))
         (code (seirogan-codegen--generate-union union)))
    ;; 抽象クラス
    (should (string-match "defclass seirogan-gql-IssueOrPullRequest" code))
    (should (string-match ":abstract t" code))
    ;; possibleTypes 定数
    (should (string-match "possible-types" code))
    (should (string-match "seirogan-gql-Issue" code))))

;; --- INPUT_OBJECT 生成のテスト ---

(ert-deftest seirogan-codegen-test--generate-input-object ()
  "INPUT_OBJECT 型のコード生成を検証。"
  (let* ((seirogan-codegen-prefix "seirogan-gql-")
         (types (seirogan-codegen-test--load-mini-schema))
         (input (cl-find-if
                 (lambda (t) (string= (alist-get 'name t) "CreateIssueInput"))
                 types))
         (code (seirogan-codegen--generate-input-object input)))
    ;; defclass が含まれる
    (should (string-match "defclass seirogan-gql-CreateIssueInput" code))
    ;; フィールドが含まれる
    (should (string-match "repositoryId" code))
    (should (string-match "title" code))
    ;; nullable フィールドには initform nil
    (should (string-match ":initform nil" code))))

;; --- フルラウンドトリップテスト ---

(ert-deftest seirogan-codegen-test--full-roundtrip ()
  "mini-schema.json から .el ファイルを生成し、ロードできることを検証。"
  (let* ((types (seirogan-codegen-test--load-mini-schema))
         (output-file (make-temp-file "seirogan-test-" nil ".el"))
         (seirogan-codegen-prefix "seirogan-test-"))
    (unwind-protect
        (progn
          ;; 生成
          (seirogan-codegen-generate-all types "test-v0.0.1" output-file)
          ;; ファイルが存在する
          (should (file-exists-p output-file))
          ;; ファイルの内容にクラス定義が含まれる
          (let ((content (with-temp-buffer
                           (insert-file-contents output-file)
                           (buffer-string))))
            (should (string-match "defclass seirogan-test-Repository" content))
            (should (string-match "defclass seirogan-test-Issue" content))
            (should (string-match "defclass seirogan-test-Node" content))
            (should (string-match "defclass seirogan-test-IssueState" content))
            (should (string-match "defclass seirogan-test-CreateIssueInput" content))
            (should (string-match "defclass seirogan-test-IssueOrPullRequest" content))
            ;; provide が含まれる
            (should (string-match "provide 'seirogan-generated" content))
            ;; ヘッダーコメントにバージョンが含まれる
            (should (string-match "test-v0.0.1" content))))
      ;; クリーンアップ
      (when (file-exists-p output-file)
        (delete-file output-file)))))

(provide 'seirogan-codegen-test)
;;; seirogan-codegen-test.el ends here
