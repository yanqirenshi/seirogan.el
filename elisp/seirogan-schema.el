;;; seirogan-schema.el --- GraphQL スキーマの解析 -*- lexical-binding: t; -*-

;; Copyright (C) 2025 yanqi

;; Author: yanqi
;; Keywords: tools

;; This file is part of seirogan.

;;; Commentary:

;; GitHub GraphQL API のイントロスペクション結果（schema.json）をパースし、
;; 型定義を構造化データとして抽出・分類する。
;; ネストした型参照（NON_NULL, LIST）の再帰的解決も行う。

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'seirogan-types)

;; --- JSON パース ---

(defun seirogan-schema-parse (json-string)
  "JSON-STRING をパースして型定義の配列を返す。
schema.json のトップレベル構造は
  {\"data\": {\"__schema\": {\"types\": [...]}}}
または octokit/graphql-schema の場合は直接イントロスペクション結果の場合がある。
戻り値: 型定義の alist のリスト。"
  (let* ((parsed (json-parse-string json-string
                                     :object-type 'alist
                                     :array-type 'list
                                     :null-object nil
                                     :false-object nil))
         ;; schema.json は直接イントロスペクション結果の場合がある
         ;; { "data": { "__schema": { "types": [...] } } }
         ;; または { "__schema": { "types": [...] } }
         ;; または { "types": [...] } (octokit 形式)
         (schema (or (alist-get '__schema (alist-get 'data parsed))
                     (alist-get '__schema parsed)
                     parsed))
         (types (alist-get 'types schema)))
    (unless types
      (user-error "seirogan: スキーマから型定義が見つかりません"))
    types))

;; --- フィルタリング ---

(defun seirogan-schema-filter-introspection (types)
  "TYPES リストから GraphQL イントロスペクション内部型を除外する。
`__' プレフィックスを持つ型（__Schema, __Type, __Field など）を除外する。
戻り値: フィルタ済みの型定義リスト。"
  (cl-remove-if
   (lambda (type)
     (let ((name (alist-get 'name type)))
       (and name (string-prefix-p "__" name))))
   types))

;; --- 型分類 ---

(defun seirogan-schema-classify-types (types)
  "TYPES リストを kind ごとに分類する。
戻り値: ((\"OBJECT\" . (type1 type2 ...))
         (\"INTERFACE\" . (type1 type2 ...))
         (\"ENUM\" . (...))
         (\"UNION\" . (...))
         (\"INPUT_OBJECT\" . (...))
         (\"SCALAR\" . (...))) の alist。"
  (let ((result nil))
    (dolist (type types)
      (let* ((kind (alist-get 'kind type))
             (existing (assoc kind result)))
        (if existing
            (setcdr existing (append (cdr existing) (list type)))
          (push (cons kind (list type)) result))))
    (nreverse result)))

;; --- 型参照解決 ---

(defun seirogan-schema-resolve-type-ref (type-obj)
  "TYPE-OBJ（型参照の alist）を再帰的に解決する。
GraphQL の型参照は NON_NULL / LIST でネストする:
  {\"kind\": \"NON_NULL\", \"ofType\": {\"kind\": \"SCALAR\", \"name\": \"String\"}}
  {\"kind\": \"LIST\", \"ofType\": {\"kind\": \"NON_NULL\", \"ofType\": ...}}

戻り値: `seirogan-type-ref' 構造体。"
  (seirogan-schema--resolve-type-ref-inner type-obj t nil t))

(defun seirogan-schema--resolve-type-ref-inner (type-obj nullable list-p list-nullable)
  "型参照を再帰的に解決する内部関数。
TYPE-OBJ は型参照 alist、NULLABLE はトップレベルの nullable 状態、
LIST-P はリスト型かどうか、LIST-NULLABLE はリスト自体の nullable 状態。
nullable はリスト全体（または非リストのフィールド自体）の null 許容性を表す。"
  (let ((kind (alist-get 'kind type-obj))
        (name (alist-get 'name type-obj))
        (of-type (alist-get 'ofType type-obj)))
    (pcase kind
      ("NON_NULL"
       (if list-p
           ;; リスト内の要素が NON_NULL → リスト全体の nullable は変えない
           (seirogan-schema--resolve-type-ref-inner of-type nullable list-p list-nullable)
         ;; トップレベルの NON_NULL → nullable を false に
         (seirogan-schema--resolve-type-ref-inner of-type nil list-p nil)))
      ("LIST"
       ;; LIST に入る → 現在の nullable がリスト自体の nullable になる
       (seirogan-schema--resolve-type-ref-inner of-type nullable t nullable))
      (_
       ;; 基底型に到達
       (seirogan-type-ref-create
        :name name
        :kind kind
        :nullable nullable
        :list-p list-p
        :list-nullable (if list-p list-nullable t))))))

;; --- フィールド抽出 ---

(defun seirogan-schema-extract-fields (type-def)
  "TYPE-DEF（OBJECT/INTERFACE 型定義）からフィールド一覧を抽出する。
戻り値: フィールド alist のリスト。各フィールドは
  ((name . \"fieldName\") (type . ...) (args . [...]) (description . \"...\")
   (isDeprecated . t/nil) (deprecationReason . \"...\"))
の形式。"
  (let ((fields (alist-get 'fields type-def)))
    (or fields nil)))

(defun seirogan-schema-extract-input-fields (type-def)
  "TYPE-DEF（INPUT_OBJECT 型定義）から inputFields を抽出する。
戻り値: inputField alist のリスト。"
  (let ((fields (alist-get 'inputFields type-def)))
    (or fields nil)))

(defun seirogan-schema-extract-interfaces (type-def)
  "TYPE-DEF（OBJECT 型定義）が実装するインターフェース名のリストを返す。"
  (let ((interfaces (alist-get 'interfaces type-def)))
    (when interfaces
      (mapcar (lambda (iface) (alist-get 'name iface))
              interfaces))))

(defun seirogan-schema-extract-enum-values (type-def)
  "TYPE-DEF（ENUM 型定義）から enumValues を抽出する。
戻り値: ((name . \"VALUE1\") (description . \"...\") (isDeprecated . t/nil)) のリスト。"
  (let ((values (alist-get 'enumValues type-def)))
    (or values nil)))

(defun seirogan-schema-extract-possible-types (type-def)
  "TYPE-DEF（UNION/INTERFACE 型定義）から possibleTypes の名前リストを返す。"
  (let ((possible (alist-get 'possibleTypes type-def)))
    (when possible
      (mapcar (lambda (pt) (alist-get 'name pt))
              possible))))

;; --- 依存関係グラフ ---

(defun seirogan-schema-build-union-membership (types)
  "TYPES から UNION メンバーシップマップを構築する。
戻り値: ((\"Issue\" . (\"IssueOrPullRequest\" \"ProjectCardItem\" ...))
         (\"PullRequest\" . (\"IssueOrPullRequest\" ...))
         ...) の alist。
各 OBJECT 型がどの UNION に属するかを逆引きできる。"
  (let ((membership nil))
    (dolist (type types)
      (when (string= (alist-get 'kind type) "UNION")
        (let ((union-name (alist-get 'name type))
              (possible (seirogan-schema-extract-possible-types type)))
          (dolist (member-name possible)
            (let ((existing (assoc member-name membership)))
              (if existing
                  (setcdr existing (append (cdr existing) (list union-name)))
                (push (cons member-name (list union-name)) membership)))))))
    membership))

(defun seirogan-schema-topological-sort (types)
  "TYPES を EIEIO defclass の定義順にソートする。
親クラス（INTERFACE, UNION）が子クラス（OBJECT）より先に定義されるようにする。
戻り値: ソート済みの型定義リスト。

出力順序: SCALAR → ENUM → INTERFACE → UNION → OBJECT → INPUT_OBJECT"
  (let ((classified (seirogan-schema-classify-types types)))
    (append
     (cdr (assoc "SCALAR" classified))
     (cdr (assoc "ENUM" classified))
     (cdr (assoc "INTERFACE" classified))
     (cdr (assoc "UNION" classified))
     (cdr (assoc "OBJECT" classified))
     (cdr (assoc "INPUT_OBJECT" classified)))))

;; --- フィールド引数のフォーマット ---

(defun seirogan-schema-format-field-args (field)
  "FIELD のフィールド引数情報を文字列として整形する。
引数がない場合は nil を返す。"
  (let ((args (alist-get 'args field)))
    (when (and args (> (length args) 0))
      (mapconcat
       (lambda (arg)
         (let ((name (alist-get 'name arg))
               (type-ref (seirogan-schema-resolve-type-ref
                          (alist-get 'type arg)))
               (desc (alist-get 'description arg)))
           (format "%s (%s%s)%s"
                   name
                   (or (seirogan-type-ref-name type-ref) "?")
                   (if (seirogan-type-ref-list-p type-ref) " リスト" "")
                   (if desc (format " - %s" desc) ""))))
       args
       "\n"))))

(provide 'seirogan-schema)
;;; seirogan-schema.el ends here
