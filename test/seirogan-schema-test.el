;;; seirogan-schema-test.el --- seirogan-schema のテスト -*- lexical-binding: t; -*-

;;; Commentary:

;; seirogan-schema モジュールの単体テスト。

;;; Code:

(require 'ert)
(require 'seirogan-schema)

;; --- テストヘルパー ---

(defvar seirogan-schema-test--fixture-dir
  (expand-file-name "fixtures"
                    (file-name-directory
                     (or load-file-name buffer-file-name)))
  "テストフィクスチャのディレクトリ。")

(defun seirogan-schema-test--load-mini-schema ()
  "mini-schema.json をロードしてパースする。"
  (let ((file (expand-file-name "mini-schema.json"
                                seirogan-schema-test--fixture-dir)))
    (with-temp-buffer
      (insert-file-contents file)
      (seirogan-schema-parse (buffer-string)))))

;; --- JSON パースのテスト ---

(ert-deftest seirogan-schema-test--parse ()
  "JSON パースが正しく動作することを検証。"
  (let ((types (seirogan-schema-test--load-mini-schema)))
    (should (listp types))
    (should (> (length types) 0))))

(ert-deftest seirogan-schema-test--parse-contains-expected-types ()
  "パース結果に期待する型が含まれることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (names (mapcar (lambda (t) (alist-get 'name t)) types)))
    (should (member "Repository" names))
    (should (member "Issue" names))
    (should (member "Node" names))
    (should (member "IssueState" names))
    (should (member "CreateIssueInput" names))))

;; --- フィルタリングのテスト ---

(ert-deftest seirogan-schema-test--filter-introspection ()
  "__ プレフィックス型が除外されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (names (mapcar (lambda (t) (alist-get 'name t)) filtered)))
    ;; __Schema, __Type は除外される
    (should-not (member "__Schema" names))
    (should-not (member "__Type" names))
    ;; 通常の型は残る
    (should (member "Repository" names))
    (should (member "Node" names))))

;; --- 型分類のテスト ---

(ert-deftest seirogan-schema-test--classify-types ()
  "型の分類が正しく行われることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (classified (seirogan-schema-classify-types filtered)))
    ;; 各 kind が存在する
    (should (assoc "SCALAR" classified))
    (should (assoc "ENUM" classified))
    (should (assoc "INTERFACE" classified))
    (should (assoc "OBJECT" classified))
    (should (assoc "UNION" classified))
    (should (assoc "INPUT_OBJECT" classified))
    ;; ENUM は2つ
    (should (= (length (cdr (assoc "ENUM" classified))) 2))
    ;; INTERFACE は2つ（Node, Labelable）
    (should (= (length (cdr (assoc "INTERFACE" classified))) 2))))

;; --- 型参照解決のテスト ---

(ert-deftest seirogan-schema-test--resolve-type-ref-non-null-scalar ()
  "NON_NULL > SCALAR の型参照が正しく解決されることを検証。"
  (let* ((type-obj '((kind . "NON_NULL")
                     (name . nil)
                     (ofType . ((kind . "SCALAR")
                                (name . "String")
                                (ofType . nil)))))
         (ref (seirogan-schema-resolve-type-ref type-obj)))
    (should (string= (seirogan-type-ref-name ref) "String"))
    (should (string= (seirogan-type-ref-kind ref) "SCALAR"))
    (should (null (seirogan-type-ref-nullable ref)))
    (should (null (seirogan-type-ref-list-p ref)))))

(ert-deftest seirogan-schema-test--resolve-type-ref-nullable-scalar ()
  "nullable SCALAR の型参照が正しく解決されることを検証。"
  (let* ((type-obj '((kind . "SCALAR")
                     (name . "String")
                     (ofType . nil)))
         (ref (seirogan-schema-resolve-type-ref type-obj)))
    (should (string= (seirogan-type-ref-name ref) "String"))
    (should (eq (seirogan-type-ref-nullable ref) t))))

(ert-deftest seirogan-schema-test--resolve-type-ref-list ()
  "LIST > NON_NULL > SCALAR の型参照が正しく解決されることを検証。"
  (let* ((type-obj '((kind . "LIST")
                     (name . nil)
                     (ofType . ((kind . "NON_NULL")
                                (name . nil)
                                (ofType . ((kind . "SCALAR")
                                           (name . "ID")
                                           (ofType . nil)))))))
         (ref (seirogan-schema-resolve-type-ref type-obj)))
    (should (string= (seirogan-type-ref-name ref) "ID"))
    (should (eq (seirogan-type-ref-list-p ref) t))
    ;; LIST 自体は nullable（NON_NULL でラップされていない）
    (should (eq (seirogan-type-ref-nullable ref) t))))

(ert-deftest seirogan-schema-test--resolve-type-ref-non-null-list ()
  "NON_NULL > LIST > NON_NULL > OBJECT の型参照が正しく解決されることを検証。"
  (let* ((type-obj '((kind . "NON_NULL")
                     (name . nil)
                     (ofType . ((kind . "LIST")
                                (name . nil)
                                (ofType . ((kind . "NON_NULL")
                                           (name . nil)
                                           (ofType . ((kind . "OBJECT")
                                                      (name . "Issue")
                                                      (ofType . nil)))))))))
         (ref (seirogan-schema-resolve-type-ref type-obj)))
    (should (string= (seirogan-type-ref-name ref) "Issue"))
    (should (string= (seirogan-type-ref-kind ref) "OBJECT"))
    (should (eq (seirogan-type-ref-list-p ref) t))
    ;; NON_NULL でラップされているので nullable ではない
    (should (null (seirogan-type-ref-nullable ref)))))

;; --- フィールド抽出のテスト ---

(ert-deftest seirogan-schema-test--extract-fields ()
  "OBJECT 型からフィールドが正しく抽出されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (repo (cl-find-if (lambda (t) (string= (alist-get 'name t) "Repository"))
                            types))
         (fields (seirogan-schema-extract-fields repo)))
    (should (listp fields))
    (should (> (length fields) 0))
    ;; id フィールドが存在する
    (should (cl-find-if (lambda (f) (string= (alist-get 'name f) "id"))
                         fields))))

(ert-deftest seirogan-schema-test--extract-interfaces ()
  "OBJECT 型のインターフェースが正しく抽出されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (issue (cl-find-if (lambda (t) (string= (alist-get 'name t) "Issue"))
                             types))
         (interfaces (seirogan-schema-extract-interfaces issue)))
    (should (member "Node" interfaces))
    (should (member "Labelable" interfaces))))

(ert-deftest seirogan-schema-test--extract-enum-values ()
  "ENUM 型から値が正しく抽出されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (issue-state (cl-find-if
                       (lambda (t) (string= (alist-get 'name t) "IssueState"))
                       types))
         (values (seirogan-schema-extract-enum-values issue-state))
         (value-names (mapcar (lambda (v) (alist-get 'name v)) values)))
    (should (member "OPEN" value-names))
    (should (member "CLOSED" value-names))))

(ert-deftest seirogan-schema-test--extract-possible-types ()
  "UNION 型から possibleTypes が正しく抽出されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (union (cl-find-if
                 (lambda (t) (string= (alist-get 'name t) "IssueOrPullRequest"))
                 types))
         (possible (seirogan-schema-extract-possible-types union)))
    (should (member "Issue" possible))
    (should (member "Repository" possible))))

(ert-deftest seirogan-schema-test--extract-input-fields ()
  "INPUT_OBJECT 型から inputFields が正しく抽出されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (input (cl-find-if
                 (lambda (t) (string= (alist-get 'name t) "CreateIssueInput"))
                 types))
         (fields (seirogan-schema-extract-input-fields input))
         (field-names (mapcar (lambda (f) (alist-get 'name f)) fields)))
    (should (member "repositoryId" field-names))
    (should (member "title" field-names))
    (should (member "body" field-names))))

;; --- UNION メンバーシップのテスト ---

(ert-deftest seirogan-schema-test--build-union-membership ()
  "UNION メンバーシップマップが正しく構築されることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (membership (seirogan-schema-build-union-membership filtered)))
    ;; Issue は IssueOrPullRequest の メンバー
    (should (member "IssueOrPullRequest"
                    (cdr (assoc "Issue" membership))))
    ;; Repository も IssueOrPullRequest のメンバー
    (should (member "IssueOrPullRequest"
                    (cdr (assoc "Repository" membership))))))

;; --- トポロジカルソートのテスト ---

(ert-deftest seirogan-schema-test--topological-sort ()
  "トポロジカルソートで INTERFACE が OBJECT より前にくることを検証。"
  (let* ((types (seirogan-schema-test--load-mini-schema))
         (filtered (seirogan-schema-filter-introspection types))
         (sorted (seirogan-schema-topological-sort filtered))
         (names (mapcar (lambda (t) (alist-get 'name t)) sorted))
         (node-pos (cl-position "Node" names :test #'string=))
         (repo-pos (cl-position "Repository" names :test #'string=)))
    ;; Node (INTERFACE) は Repository (OBJECT) より前
    (should (< node-pos repo-pos))))

(provide 'seirogan-schema-test)
;;; seirogan-schema-test.el ends here
