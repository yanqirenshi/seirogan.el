;;; seirogan-codegen.el --- EIEIO defclass コード生成 -*- lexical-binding: t; -*-

;; Copyright (C) 2025 yanqi

;; Author: yanqi
;; Keywords: tools

;; This file is part of seirogan.

;;; Commentary:

;; GraphQL スキーマの型定義から EIEIO defclass フォームを生成し、
;; Emacs Lisp ファイルとして出力する。

;;; Code:

(require 'cl-lib)
(require 'eieio)
(require 'seirogan-types)
(require 'seirogan-schema)

;; --- カスタマイズ変数 ---

(defgroup seirogan-codegen nil
  "seirogan のコード生成設定。"
  :group 'seirogan
  :prefix "seirogan-codegen-")

(defcustom seirogan-codegen-prefix "seirogan-gql-"
  "生成するクラス名のプレフィックス。"
  :type 'string
  :group 'seirogan-codegen)

(defcustom seirogan-codegen-slot-naming 'camelCase
  "スロット名の命名規則。
`camelCase': GraphQL フィールド名をそのまま使用（例: createdAt）
`kebab-case': ハイフン区切りに変換（例: created-at）"
  :type '(choice (const :tag "camelCase（GraphQL そのまま）" camelCase)
                 (const :tag "kebab-case（ハイフン区切り）" kebab-case))
  :group 'seirogan-codegen)

(defcustom seirogan-codegen-include-deprecated t
  "非推奨フィールドを生成に含めるか。"
  :type 'boolean
  :group 'seirogan-codegen)

;; --- 警告ログ ---

(defvar seirogan-codegen--warnings nil
  "コード生成中に蓄積された警告メッセージのリスト。")

(defun seirogan-codegen--warn (format-string &rest args)
  "警告メッセージを蓄積し、*Messages* バッファにも出力する。"
  (let ((msg (apply #'format format-string args)))
    (push msg seirogan-codegen--warnings)
    (message "seirogan 警告: %s" msg)))

;; --- 命名変換 ---

(defun seirogan-codegen--class-name (graphql-name)
  "GraphQL 型名 GRAPHQL-NAME からクラス名シンボルを生成する。"
  (intern (concat seirogan-codegen-prefix graphql-name)))

(defun seirogan-codegen--slot-name (field-name)
  "GraphQL フィールド名 FIELD-NAME からスロット名シンボルを生成する。"
  (intern
   (pcase seirogan-codegen-slot-naming
     ('camelCase field-name)
     ('kebab-case
      (let ((case-fold-search nil))
        (downcase
         (replace-regexp-in-string
          "[a-z0-9][A-Z]"
          (lambda (match)
            (concat (substring match 0 1) "-" (substring match 1 2)))
          field-name)))))))

(defun seirogan-codegen--initarg-name (slot-name-sym)
  "スロット名シンボル SLOT-NAME-SYM から :initarg キーワードを生成する。"
  (intern (concat ":" (symbol-name slot-name-sym))))

;; --- docstring 生成 ---

(defun seirogan-codegen--escape-docstring (str)
  "STR 内の docstring に問題を起こす文字をエスケープする。"
  (when str
    (replace-regexp-in-string "\\\\" "\\\\\\\\" str)))

(defun seirogan-codegen--format-field-doc (field type-ref)
  "FIELD と TYPE-REF から docstring 文字列を生成する。"
  (let* ((desc (alist-get 'description field))
         (is-deprecated (alist-get 'isDeprecated field))
         (deprecation-reason (alist-get 'deprecationReason field))
         (args-doc (seirogan-schema-format-field-args field))
         (parts nil))
    ;; 非推奨警告
    (when is-deprecated
      (push (format "[非推奨: %s]" (or deprecation-reason "理由なし")) parts))
    ;; 説明
    (when (and desc (not (string-empty-p desc)))
      (push (seirogan-codegen--escape-docstring desc) parts))
    ;; 型情報
    (let ((type-info
           (format "型: %s%s%s"
                   (or (seirogan-type-ref-name type-ref) "不明")
                   (if (seirogan-type-ref-list-p type-ref) " リスト" "")
                   (if (seirogan-type-ref-nullable type-ref) " (nullable)" ""))))
      (push type-info parts))
    ;; 引数情報
    (when args-doc
      (push (format "引数:\n%s" args-doc) parts))
    (string-join (nreverse parts) "\n")))

;; --- スロット生成 ---

(defun seirogan-codegen--generate-slot (field)
  "FIELD alist から EIEIO スロット定義の S 式を生成する。
戻り値: (slot-name :initarg :slot-name :type type ...) のリスト。"
  (let* ((field-name (alist-get 'name field))
         (type-obj (alist-get 'type field))
         (type-ref (seirogan-schema-resolve-type-ref type-obj))
         (slot-sym (seirogan-codegen--slot-name field-name))
         (initarg (seirogan-codegen--initarg-name slot-sym))
         (slot-type (seirogan-types-resolve-slot-type
                     type-ref seirogan-codegen-prefix))
         (doc (seirogan-codegen--format-field-doc field type-ref))
         (result (list slot-sym
                       :initarg initarg
                       :type slot-type)))
    ;; nullable/list フィールドには :initform nil を追加
    (when (seirogan-types-needs-initform-p type-ref)
      (setq result (append result (list :initform nil))))
    ;; documentation
    (when doc
      (setq result (append result (list :documentation doc))))
    result))

(defun seirogan-codegen--generate-input-slot (input-field)
  "INPUT-FIELD alist から EIEIO スロット定義の S 式を生成する。
inputFields は args と同様の構造を持つ。"
  (let* ((field-name (alist-get 'name input-field))
         (type-obj (alist-get 'type input-field))
         (type-ref (seirogan-schema-resolve-type-ref type-obj))
         (desc (alist-get 'description input-field))
         (default-value (alist-get 'defaultValue input-field))
         (slot-sym (seirogan-codegen--slot-name field-name))
         (initarg (seirogan-codegen--initarg-name slot-sym))
         (slot-type (seirogan-types-resolve-slot-type
                     type-ref seirogan-codegen-prefix))
         (result (list slot-sym
                       :initarg initarg
                       :type slot-type)))
    ;; nullable フィールドには :initform nil を追加
    (when (seirogan-types-needs-initform-p type-ref)
      (setq result (append result (list :initform nil))))
    ;; documentation
    (let* ((type-info (format "型: %s%s%s"
                              (or (seirogan-type-ref-name type-ref) "不明")
                              (if (seirogan-type-ref-list-p type-ref) " リスト" "")
                              (if (seirogan-type-ref-nullable type-ref)
                                  " (nullable)" "")))
           (parts nil))
      (when (and desc (not (string-empty-p desc)))
        (push (seirogan-codegen--escape-docstring desc) parts))
      (push type-info parts)
      (when default-value
        (push (format "デフォルト値: %s" default-value) parts))
      (let ((doc (string-join (nreverse parts) "\n")))
        (setq result (append result (list :documentation doc)))))
    result))

;; --- 各型のコード生成 ---

(defun seirogan-codegen--generate-scalar-map (scalar-types)
  "SCALAR-TYPES から型マッピングの定数定義コードを生成する。"
  (let ((custom-scalars
         (cl-remove-if
          (lambda (type)
            (let ((name (alist-get 'name type)))
              (member name '("String" "Int" "Float" "Boolean" "ID"))))
          scalar-types)))
    (when custom-scalars
      (format "(defconst %sscalar-types\n  '(%s)\n  \"このスキーマで定義されたカスタムスカラー型の名前リスト。\")\n"
              seirogan-codegen-prefix
              (mapconcat (lambda (type)
                           (format "\"%s\"" (alist-get 'name type)))
                         custom-scalars
                         "\n    ")))))

(defun seirogan-codegen--generate-enum (type-def)
  "ENUM TYPE-DEF から defclass + defconst コードを生成する。"
  (let* ((name (alist-get 'name type-def))
         (desc (or (alist-get 'description type-def) ""))
         (class-name (seirogan-codegen--class-name name))
         (values (seirogan-schema-extract-enum-values type-def))
         (value-names (mapcar (lambda (v) (alist-get 'name v)) values)))
    (concat
     ;; 値リストの定数
     (format "(defconst %s-values\n  '(%s)\n  \"%s の有効な値リスト。\")\n\n"
             class-name
             (mapconcat #'identity value-names " ")
             name)
     ;; クラス定義
     (format "(defclass %s ()\n  ((value :initarg :value\n         :initform nil\n         :type (or null symbol)\n         :documentation \"ENUM 値。`%s-values' のいずれか。\"))\n  \"%s\")\n"
             class-name
             class-name
             (seirogan-codegen--escape-docstring desc)))))

(defun seirogan-codegen--generate-interface (type-def)
  "INTERFACE TYPE-DEF から defclass コードを生成する。"
  (let* ((name (alist-get 'name type-def))
         (desc (or (alist-get 'description type-def) ""))
         (fields (seirogan-schema-extract-fields type-def))
         (filtered-fields (if seirogan-codegen-include-deprecated
                              fields
                            (cl-remove-if
                             (lambda (f) (alist-get 'isDeprecated f))
                             fields)))
         (class-name (seirogan-codegen--class-name name))
         (slots (mapcar #'seirogan-codegen--generate-slot filtered-fields)))
    (seirogan-codegen--format-defclass class-name nil slots desc t)))

(defun seirogan-codegen--generate-union (type-def)
  "UNION TYPE-DEF から defclass + defconst コードを生成する。"
  (let* ((name (alist-get 'name type-def))
         (desc (or (alist-get 'description type-def) ""))
         (class-name (seirogan-codegen--class-name name))
         (possible (seirogan-schema-extract-possible-types type-def))
         (possible-classes (mapcar (lambda (n)
                                     (symbol-name
                                      (seirogan-codegen--class-name n)))
                                   possible)))
    (concat
     ;; 抽象基底クラス
     (format "(defclass %s ()\n  ()\n  :abstract t\n  \"%s\")\n\n"
             class-name
             (seirogan-codegen--escape-docstring desc))
     ;; possibleTypes 定数
     (format "(defconst %s-possible-types\n  '(%s)\n  \"%s に含まれる可能な型のリスト。\")\n"
             class-name
             (mapconcat #'identity possible-classes "\n    ")
             name))))

(defun seirogan-codegen--generate-object (type-def union-membership)
  "OBJECT TYPE-DEF から defclass コードを生成する。
UNION-MEMBERSHIP は UNION メンバーシップマップ。"
  (let* ((name (alist-get 'name type-def))
         (desc (or (alist-get 'description type-def) ""))
         (fields (seirogan-schema-extract-fields type-def))
         (filtered-fields (if seirogan-codegen-include-deprecated
                              fields
                            (cl-remove-if
                             (lambda (f) (alist-get 'isDeprecated f))
                             fields)))
         (interfaces (seirogan-schema-extract-interfaces type-def))
         (union-parents (cdr (assoc name union-membership)))
         ;; 親クラスリスト: interfaces + union 親
         (parent-classes
          (mapcar #'seirogan-codegen--class-name
                  (append (or interfaces nil)
                          (or union-parents nil))))
         (class-name (seirogan-codegen--class-name name))
         (slots (mapcar #'seirogan-codegen--generate-slot filtered-fields)))
    (seirogan-codegen--format-defclass class-name parent-classes slots desc nil)))

(defun seirogan-codegen--generate-input-object (type-def)
  "INPUT_OBJECT TYPE-DEF から defclass コードを生成する。"
  (let* ((name (alist-get 'name type-def))
         (desc (or (alist-get 'description type-def) ""))
         (input-fields (seirogan-schema-extract-input-fields type-def))
         (class-name (seirogan-codegen--class-name name))
         (slots (mapcar #'seirogan-codegen--generate-input-slot input-fields)))
    (seirogan-codegen--format-defclass class-name nil slots desc nil)))

;; --- defclass フォーマッタ ---

(defun seirogan-codegen--format-defclass (class-name parents slots docstring abstract-p)
  "defclass フォームを文字列として整形する。
CLASS-NAME: クラス名シンボル
PARENTS: 親クラスシンボルのリスト（nil 可）
SLOTS: スロット定義リストのリスト
DOCSTRING: クラスの docstring
ABSTRACT-P: :abstract t を付けるか"
  (with-temp-buffer
    (insert (format "(defclass %s (%s)\n"
                    class-name
                    (if parents
                        (mapconcat #'symbol-name parents " ")
                      "")))
    ;; スロット定義
    (insert "  (")
    (if (null slots)
        (insert ")")
      (let ((first t))
        (dolist (slot slots)
          (if first
              (setq first nil)
            (insert "\n   "))
          (insert (seirogan-codegen--format-slot slot)))
        (insert ")")))
    (insert "\n")
    ;; クラスオプション
    (when abstract-p
      (insert "  :abstract t\n"))
    ;; docstring
    (when (and docstring (not (string-empty-p docstring)))
      (insert (format "  \"%s\"" (seirogan-codegen--escape-docstring docstring))))
    (insert ")\n")
    (buffer-string)))

(defun seirogan-codegen--format-slot (slot)
  "SLOT 定義リストを文字列として整形する。"
  (let ((parts nil)
        (remaining slot))
    ;; スロット名
    (push (format "(%s" (car remaining)) parts)
    (setq remaining (cdr remaining))
    ;; プロパティ
    (while remaining
      (let ((key (car remaining))
            (val (cadr remaining)))
        (push (format "%s %s"
                      key
                      (cond
                       ;; :documentation は文字列
                       ((eq key :documentation)
                        (format "\"%s\""
                                (replace-regexp-in-string "\"" "\\\\\""
                                                          (or val ""))))
                       ;; :type はシンボルまたはリスト
                       ((eq key :type)
                        (if (listp val)
                            (format "'%S" val)
                          (format "'%s" val)))
                       ;; :initform
                       ((eq key :initform)
                        (if val (format "%S" val) "nil"))
                       ;; :initarg
                       ((eq key :initarg)
                        (format "%s" val))
                       ;; その他
                       (t (format "%S" val))))
              parts)
        (setq remaining (cddr remaining))))
    (concat (string-join (nreverse parts) "\n          ") ")")))

;; --- ファイル全体の生成 ---

(defun seirogan-codegen-generate-all (types tag output-file)
  "TYPES（型定義リスト）から EIEIO クラスを全て生成し OUTPUT-FILE に書き出す。
TAG はスキーマバージョン（コメントに含める）。"
  (setq seirogan-codegen--warnings nil)
  (let* ((filtered (seirogan-schema-filter-introspection types))
         (sorted (seirogan-schema-topological-sort filtered))
         (classified (seirogan-schema-classify-types filtered))
         (union-membership (seirogan-schema-build-union-membership filtered))
         (total (length sorted))
         (count 0)
         (reporter (make-progress-reporter "seirogan: クラスを生成中..." 0 total)))
    (with-temp-file output-file
      ;; ファイルヘッダー
      (insert (seirogan-codegen--generate-header tag total))
      ;; SCALAR マッピング
      (let ((scalars (cdr (assoc "SCALAR" classified))))
        (when scalars
          (insert "\n;;; --- スカラー型 ---\n\n")
          (let ((scalar-code (seirogan-codegen--generate-scalar-map scalars)))
            (when scalar-code
              (insert scalar-code "\n")))))
      ;; ENUM
      (let ((enums (cdr (assoc "ENUM" classified))))
        (when enums
          (insert "\n;;; --- ENUM 型 ---\n\n")
          (dolist (type-def enums)
            (setq count (1+ count))
            (progress-reporter-update reporter count)
            (condition-case err
                (insert (seirogan-codegen--generate-enum type-def) "\n")
              (error
               (seirogan-codegen--warn "ENUM %s の生成に失敗: %s"
                                        (alist-get 'name type-def)
                                        (error-message-string err)))))))
      ;; INTERFACE
      (let ((interfaces (cdr (assoc "INTERFACE" classified))))
        (when interfaces
          (insert "\n;;; --- INTERFACE 型 ---\n\n")
          (dolist (type-def interfaces)
            (setq count (1+ count))
            (progress-reporter-update reporter count)
            (condition-case err
                (insert (seirogan-codegen--generate-interface type-def) "\n")
              (error
               (seirogan-codegen--warn "INTERFACE %s の生成に失敗: %s"
                                        (alist-get 'name type-def)
                                        (error-message-string err)))))))
      ;; UNION
      (let ((unions (cdr (assoc "UNION" classified))))
        (when unions
          (insert "\n;;; --- UNION 型 ---\n\n")
          (dolist (type-def unions)
            (setq count (1+ count))
            (progress-reporter-update reporter count)
            (condition-case err
                (insert (seirogan-codegen--generate-union type-def) "\n")
              (error
               (seirogan-codegen--warn "UNION %s の生成に失敗: %s"
                                        (alist-get 'name type-def)
                                        (error-message-string err)))))))
      ;; OBJECT
      (let ((objects (cdr (assoc "OBJECT" classified))))
        (when objects
          (insert "\n;;; --- OBJECT 型 ---\n\n")
          (dolist (type-def objects)
            (setq count (1+ count))
            (progress-reporter-update reporter count)
            (condition-case err
                (insert (seirogan-codegen--generate-object
                         type-def union-membership)
                        "\n")
              (error
               (seirogan-codegen--warn "OBJECT %s の生成に失敗: %s"
                                        (alist-get 'name type-def)
                                        (error-message-string err)))))))
      ;; INPUT_OBJECT
      (let ((inputs (cdr (assoc "INPUT_OBJECT" classified))))
        (when inputs
          (insert "\n;;; --- INPUT_OBJECT 型 ---\n\n")
          (dolist (type-def inputs)
            (setq count (1+ count))
            (progress-reporter-update reporter count)
            (condition-case err
                (insert (seirogan-codegen--generate-input-object type-def) "\n")
              (error
               (seirogan-codegen--warn "INPUT_OBJECT %s の生成に失敗: %s"
                                        (alist-get 'name type-def)
                                        (error-message-string err)))))))
      ;; フッター
      (insert (seirogan-codegen--generate-footer)))
    (progress-reporter-done reporter)
    ;; 警告表示
    (when seirogan-codegen--warnings
      (seirogan-codegen--show-warnings))
    (message "seirogan: %d 個のクラスを生成しました → %s" total output-file)))

(defun seirogan-codegen--generate-header (tag total)
  "ファイルヘッダーコメントを生成する。
TAG: スキーマバージョン、TOTAL: 型の総数。"
  (format "\
;;; seirogan-generated.el --- GitHub GraphQL EIEIO クラス定義（自動生成） -*- lexical-binding: t; -*-

;; このファイルは seirogan.el により自動生成されました。手動で編集しないでください。
;; スキーマバージョン: %s
;; 生成日時: %s
;; 型の総数: %d

;;; Code:

(require 'eieio)

"
          tag
          (format-time-string "%Y-%m-%d %H:%M:%S")
          total))

(defun seirogan-codegen--generate-footer ()
  "ファイルフッターを生成する。"
  "\n(provide 'seirogan-generated)\n;;; seirogan-generated.el ends here\n")

(defun seirogan-codegen--show-warnings ()
  "蓄積された警告を *seirogan-warnings* バッファに表示する。"
  (let ((buf (get-buffer-create "*seirogan-warnings*")))
    (with-current-buffer buf
      (erase-buffer)
      (insert (format "seirogan コード生成の警告 (%d 件)\n"
                      (length seirogan-codegen--warnings))
              (make-string 50 ?=) "\n\n")
      (dolist (warning (nreverse seirogan-codegen--warnings))
        (insert "- " warning "\n")))
    (display-buffer buf)))

(provide 'seirogan-codegen)
;;; seirogan-codegen.el ends here
