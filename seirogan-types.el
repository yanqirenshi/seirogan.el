;;; seirogan-types.el --- GraphQL 型から Emacs Lisp 型へのマッピング -*- lexical-binding: t; -*-

;; Copyright (C) 2025 yanqi

;; Author: yanqi
;; Keywords: tools

;; This file is part of seirogan.

;;; Commentary:

;; GraphQL スカラー型と Emacs Lisp 型の間のマッピングを定義する。
;; EIEIO スロットの :type 指定子を生成するための変換ロジックを提供する。

;;; Code:

(require 'cl-lib)

;; --- 型参照構造体 ---

(cl-defstruct (seirogan-type-ref
               (:constructor seirogan-type-ref-create)
               (:copier nil))
  "GraphQL 型参照を表す構造体。
ネストした NON_NULL/LIST ラッパーを解決した結果を保持する。"
  (name nil :type (or null string))
  (kind nil :type (or null string))
  (nullable t :type boolean)
  (list-p nil :type boolean)
  (list-nullable t :type boolean))

;; --- スカラー型マッピング ---

(defconst seirogan-types-scalar-map
  '(("String"         . string)
    ("Int"            . integer)
    ("Float"          . float)
    ("Boolean"        . boolean)
    ("ID"             . string)
    ("URI"            . string)
    ("DateTime"       . string)
    ("HTML"           . string)
    ("GitObjectID"    . string)
    ("GitSSHRemote"   . string)
    ("GitTimestamp"   . string)
    ("Base64String"   . string)
    ("PreciseDateTime" . string)
    ("Date"           . string)
    ("X509Certificate" . string)
    ("BigInt"         . integer))
  "GraphQL スカラー型から Emacs Lisp 型へのマッピング。
GitHub GraphQL API で使用されるカスタムスカラー型を含む。")

;; --- 型変換関数 ---

(defun seirogan-types-resolve-slot-type (type-ref prefix)
  "TYPE-REF 構造体から EIEIO の :type 指定子を生成する。
PREFIX はクラス名のプレフィックス（例: \"seirogan-\"）。"
  (let* ((name (seirogan-type-ref-name type-ref))
         (kind (seirogan-type-ref-kind type-ref))
         (list-p (seirogan-type-ref-list-p type-ref))
         (nullable (seirogan-type-ref-nullable type-ref))
         (base-type
          (pcase kind
            ("SCALAR"
             (or (cdr (assoc name seirogan-types-scalar-map))
                 'string))
            ("ENUM" 'symbol)
            (_
             (intern (concat prefix name))))))
    (cond
     ;; リスト型の場合
     (list-p
      (if nullable
          '(or null list)
        'list))
     ;; nullable の場合
     (nullable
      `(or null ,base-type))
     ;; non-null の場合
     (t base-type))))

(defun seirogan-types-default-value (type-ref)
  "TYPE-REF 構造体に応じたデフォルト値を返す。
nullable フィールドは nil、non-null フィールドは型に応じた値を返す。"
  (if (or (seirogan-type-ref-nullable type-ref)
          (seirogan-type-ref-list-p type-ref))
      nil
    (let* ((name (seirogan-type-ref-name type-ref))
           (kind (seirogan-type-ref-kind type-ref))
           (elisp-type (cdr (assoc name seirogan-types-scalar-map))))
      (pcase kind
        ("SCALAR"
         (pcase elisp-type
           ('string "")
           ('integer 0)
           ('float 0.0)
           ('boolean nil)
           (_ "")))
        ("ENUM" nil)
        (_ nil)))))

(defun seirogan-types-needs-initform-p (type-ref)
  "TYPE-REF が :initform を必要とするか判定する。
nullable フィールドと list フィールドは :initform nil を持つ。"
  (or (seirogan-type-ref-nullable type-ref)
      (seirogan-type-ref-list-p type-ref)))

(provide 'seirogan-types)
;;; seirogan-types.el ends here
