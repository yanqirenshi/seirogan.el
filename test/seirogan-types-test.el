;;; seirogan-types-test.el --- seirogan-types のテスト -*- lexical-binding: t; -*-

;;; Commentary:

;; seirogan-types モジュールの単体テスト。

;;; Code:

(require 'ert)
(require 'seirogan-types)

;; --- スカラー型マッピングのテスト ---

(ert-deftest seirogan-types-test--scalar-map-string ()
  "String スカラー型が string にマッピングされることを検証。"
  (should (eq (cdr (assoc "String" seirogan-types-scalar-map))
              'string)))

(ert-deftest seirogan-types-test--scalar-map-int ()
  "Int スカラー型が integer にマッピングされることを検証。"
  (should (eq (cdr (assoc "Int" seirogan-types-scalar-map))
              'integer)))

(ert-deftest seirogan-types-test--scalar-map-boolean ()
  "Boolean スカラー型が boolean にマッピングされることを検証。"
  (should (eq (cdr (assoc "Boolean" seirogan-types-scalar-map))
              'boolean)))

(ert-deftest seirogan-types-test--scalar-map-id ()
  "ID スカラー型が string にマッピングされることを検証。"
  (should (eq (cdr (assoc "ID" seirogan-types-scalar-map))
              'string)))

(ert-deftest seirogan-types-test--scalar-map-datetime ()
  "DateTime カスタムスカラー型が string にマッピングされることを検証。"
  (should (eq (cdr (assoc "DateTime" seirogan-types-scalar-map))
              'string)))

;; --- type-ref 構造体のテスト ---

(ert-deftest seirogan-types-test--type-ref-create ()
  "type-ref 構造体が正しく作成されることを検証。"
  (let ((ref (seirogan-type-ref-create
              :name "String"
              :kind "SCALAR"
              :nullable nil
              :list-p nil
              :list-nullable t)))
    (should (string= (seirogan-type-ref-name ref) "String"))
    (should (string= (seirogan-type-ref-kind ref) "SCALAR"))
    (should (null (seirogan-type-ref-nullable ref)))
    (should (null (seirogan-type-ref-list-p ref)))))

;; --- 型解決のテスト ---

(ert-deftest seirogan-types-test--resolve-non-null-scalar ()
  "NON_NULL SCALAR の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "String" :kind "SCALAR" :nullable nil)))
    (should (eq (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                'string))))

(ert-deftest seirogan-types-test--resolve-nullable-scalar ()
  "nullable SCALAR の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "String" :kind "SCALAR" :nullable t)))
    (should (equal (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                   '(or null string)))))

(ert-deftest seirogan-types-test--resolve-list-type ()
  "LIST 型の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "String" :kind "SCALAR" :nullable nil :list-p t)))
    (should (eq (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                'list))))

(ert-deftest seirogan-types-test--resolve-nullable-list ()
  "nullable LIST 型の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "String" :kind "SCALAR" :nullable t :list-p t)))
    (should (equal (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                   '(or null list)))))

(ert-deftest seirogan-types-test--resolve-enum ()
  "ENUM 型の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "IssueState" :kind "ENUM" :nullable nil)))
    (should (eq (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                'symbol))))

(ert-deftest seirogan-types-test--resolve-object ()
  "OBJECT 型の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "Repository" :kind "OBJECT" :nullable nil)))
    (should (eq (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                'seirogan-gql-Repository))))

(ert-deftest seirogan-types-test--resolve-nullable-object ()
  "nullable OBJECT 型の型解決を検証。"
  (let ((ref (seirogan-type-ref-create
              :name "Repository" :kind "OBJECT" :nullable t)))
    (should (equal (seirogan-types-resolve-slot-type ref "seirogan-gql-")
                   '(or null seirogan-gql-Repository)))))

;; --- initform 判定のテスト ---

(ert-deftest seirogan-types-test--needs-initform-nullable ()
  "nullable フィールドは initform を必要とすることを検証。"
  (let ((ref (seirogan-type-ref-create :name "String" :kind "SCALAR" :nullable t)))
    (should (seirogan-types-needs-initform-p ref))))

(ert-deftest seirogan-types-test--needs-initform-list ()
  "list フィールドは initform を必要とすることを検証。"
  (let ((ref (seirogan-type-ref-create :name "String" :kind "SCALAR" :list-p t)))
    (should (seirogan-types-needs-initform-p ref))))

(ert-deftest seirogan-types-test--no-initform-non-null ()
  "non-null フィールドは initform を必要としないことを検証。"
  (let ((ref (seirogan-type-ref-create :name "String" :kind "SCALAR" :nullable nil)))
    (should-not (seirogan-types-needs-initform-p ref))))

(provide 'seirogan-types-test)
;;; seirogan-types-test.el ends here
