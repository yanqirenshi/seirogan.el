# seirogan

GitHub GraphQL API v4 のスキーマから各言語のネイティブ型定義を自動生成するツール群。

| 言語 | ディレクトリ | 生成物 |
|---|---|---|
| Emacs Lisp | ルート (`seirogan.el`) | EIEIO `defclass` |
| Rust | `seirogan-rs/` | `struct` / `enum` / `trait` |
| TypeScript | `seirogan-ts/` | `interface` / `enum` / `type` |

---

## Emacs Lisp 版 (seirogan.el)

GitHub GraphQL API v4 のスキーマから EIEIO クラスを自動生成する Emacs Lisp パッケージ。

## 概要

seirogan.el は [octokit/graphql-schema](https://github.com/octokit/graphql-schema) リポジトリで公開されている GitHub GraphQL API のイントロスペクション結果（`schema.json`）を入力として、Emacs の EIEIO (`defclass`) クラス定義を自動生成します。

GraphQL の全型に対応しています:

| GraphQL 型 | 生成される EIEIO 定義 |
|---|---|
| SCALAR | 型マッピング定数 |
| ENUM | `defclass` + 値リスト `defconst` |
| INTERFACE | `defclass` (`:abstract t`) |
| OBJECT | `defclass`（INTERFACE を親クラスとして継承） |
| UNION | `defclass` (`:abstract t`) + `possibleTypes` 定数 |
| INPUT_OBJECT | `defclass` |

## 必要環境

- Emacs 27.1 以上（ネイティブ JSON パーサーが必要）
- GitHub Personal Access Token（レート制限回避のため推奨）

## インストール

### use-package + MELPA（予定）

```elisp
(use-package seirogan
  :ensure t
  :custom
  (seirogan-output-directory "~/.emacs.d/seirogan-generated/")
  :commands (seirogan-generate seirogan-generate-from-file))
```

### 手動インストール

```bash
git clone https://github.com/yanqi/seirogan.el ~/.emacs.d/site-lisp/seirogan
```

```elisp
(add-to-list 'load-path "~/.emacs.d/site-lisp/seirogan")
(require 'seirogan)
```

## 認証設定

`~/.authinfo`（または `~/.authinfo.gpg`）に GitHub トークンを設定します:

```
machine api.github.com login <ユーザー名> password <トークン>
```

トークンがなくても動作しますが、GitHub API のレート制限（認証なし: 60回/時間）にかかりやすくなります。

## 使い方

### 基本的な使い方

```
M-x seirogan-generate
```

以下の手順で対話的にクラスを生成します:

1. `octokit/graphql-schema` のタグ一覧を取得
2. `completing-read` でスキーマバージョンを選択
3. `schema.json` をダウンロード
4. 全型を EIEIO `defclass` に変換して `.el` ファイルに出力

### ローカルファイルから生成

```
M-x seirogan-generate-from-file
```

ダウンロード済みの `schema.json` からオフラインで生成できます。

### 生成されたクラスの利用

```elisp
;; 生成ファイルをロード
(add-to-list 'load-path seirogan-output-directory)
(require 'seirogan-generated)

;; インスタンスを作成
(setq repo (make-instance 'seirogan-gql-Repository
                          :id "MDEwOlJlcG9zaXRvcnkx"
                          :name "hello-world"
                          :url "https://github.com/octocat/hello-world"))

;; スロットにアクセス
(oref repo name)       ;; => "hello-world"
(oref repo url)        ;; => "https://github.com/octocat/hello-world"
```

## カスタマイズ

`M-x customize-group RET seirogan RET` で全設定を確認できます。

### 主な変数

| 変数 | デフォルト値 | 説明 |
|---|---|---|
| `seirogan-output-directory` | `<パッケージ>/generated/` | 生成ファイルの出力先 |
| `seirogan-output-filename` | `"seirogan-generated.el"` | 出力ファイル名 |
| `seirogan-codegen-prefix` | `"seirogan-gql-"` | クラス名のプレフィックス |
| `seirogan-codegen-slot-naming` | `camelCase` | スロット名の命名規則 |
| `seirogan-codegen-include-deprecated` | `t` | 非推奨フィールドを含めるか |
| `seirogan-http-github-host` | `"api.github.com"` | GitHub API ホスト |
| `seirogan-http-schema-repo` | `"octokit/graphql-schema"` | スキーマリポジトリ |
| `seirogan-http-timeout` | `30` | HTTP タイムアウト（秒） |

### スロット命名規則

```elisp
;; camelCase（デフォルト）: GraphQL のフィールド名をそのまま使用
(oref issue createdAt)

;; kebab-case: Emacs Lisp 慣例のハイフン区切り
(setq seirogan-codegen-slot-naming 'kebab-case)
(oref issue created-at)
```

### GitHub Enterprise 対応

```elisp
(setq seirogan-http-github-host "github.example.com/api/v3")
```

## 生成されるコードの例

### OBJECT 型（Repository）

```elisp
(defclass seirogan-gql-Repository (seirogan-gql-Node
                                   seirogan-gql-RepositoryOwner)
  ((id :initarg :id
       :type 'string
       :documentation "The Node ID of the Repository object.
型: ID (nullable)")
   (name :initarg :name
         :type 'string
         :documentation "The name of the repository.
型: String")
   (description :initarg :description
                :initform nil
                :type '(or null string)
                :documentation "The description of the repository.
型: String (nullable)"))
  "A repository contains the content for a project.")
```

### ENUM 型

```elisp
(defconst seirogan-gql-IssueState-values
  '(OPEN CLOSED)
  "IssueState の有効な値リスト。")

(defclass seirogan-gql-IssueState ()
  ((value :initarg :value
          :initform nil
          :type (or null symbol)
          :documentation "ENUM 値。`seirogan-gql-IssueState-values' のいずれか。"))
  "The possible states of an issue.")
```

### UNION 型

```elisp
(defclass seirogan-gql-IssueOrPullRequest ()
  ()
  :abstract t
  "Used for return value of Repository.issueOrPullRequest.")

(defconst seirogan-gql-IssueOrPullRequest-possible-types
  '(seirogan-gql-Issue seirogan-gql-PullRequest)
  "IssueOrPullRequest に含まれる可能な型のリスト。")
```

## ファイル構成

```
seirogan.el/
├── seirogan.el           ... メインエントリポイント
├── seirogan-http.el      ... HTTP 通信・認証
├── seirogan-schema.el    ... スキーマ解析・型参照解決
├── seirogan-types.el     ... 型マッピング定義
├── seirogan-codegen.el   ... EIEIO コード生成
├── test/
│   ├── seirogan-*-test.el
│   └── fixtures/
│       └── mini-schema.json
└── generated/            ... 出力先（.gitignore 対象）
```

## テスト

```bash
emacs --batch -L . -L test -l ert \
  -l seirogan-types-test \
  -l seirogan-schema-test \
  -l seirogan-codegen-test \
  -l seirogan-http-test \
  -f ert-run-tests-batch-and-exit
```

Emacs 内から:

```
M-x ert RET "seirogan" RET
```

---

## Rust 版 (seirogan-rs)

GitHub GraphQL スキーマから Rust の型定義（`struct` / `enum` / `trait`）を自動生成する CLI ツール。

### 変換ルール

| GraphQL 型 | Rust 出力 |
|---|---|
| SCALAR | 型エイリアス `type DateTime = String;` |
| ENUM | `enum` + `impl Display` |
| INTERFACE | `trait` |
| OBJECT | `struct` + trait 実装 |
| UNION | `enum`（タグ付きユニオン、`Box<T>`） |
| INPUT_OBJECT | `struct` |

### 使い方

```bash
cd seirogan-rs

# 対話的にスキーマバージョンを選択して生成
cargo run

# ローカルファイルから生成
cargo run -- --file ../test/fixtures/mini-schema.json

# 出力先を指定
cargo run -- --file ../test/fixtures/mini-schema.json --output my_types.rs
```

### テスト

```bash
cd seirogan-rs
cargo test
```

### 認証

環境変数 `GITHUB_TOKEN` に GitHub Personal Access Token を設定してください。

```bash
export GITHUB_TOKEN=ghp_xxxxxxxxxxxxxxxxxxxx
```

---

## TypeScript 版 (seirogan-ts)

GitHub GraphQL スキーマから TypeScript の型定義（`interface` / `enum` / `type`）を自動生成する CLI ツール。

### 変換ルール

| GraphQL 型 | TypeScript 出力 |
|---|---|
| SCALAR | 型エイリアス `type DateTime = string;` |
| ENUM | `enum IssueState { Open = "OPEN", ... }` |
| INTERFACE | `interface` |
| OBJECT | `interface`（`extends` で継承） |
| UNION | `type A = B \| C;`（union type） |
| INPUT_OBJECT | `interface` |

### 使い方

```bash
cd seirogan-ts
npm install

# 対話的にスキーマバージョンを選択して生成
npx tsx src/main.ts

# ローカルファイルから生成
npx tsx src/main.ts --file ../test/fixtures/mini-schema.json

# 出力先を指定
npx tsx src/main.ts --file ../test/fixtures/mini-schema.json --output my_types.ts
```

### テスト

```bash
cd seirogan-ts
npm test
```

### 認証

環境変数 `GITHUB_TOKEN` に GitHub Personal Access Token を設定してください。

```bash
export GITHUB_TOKEN=ghp_xxxxxxxxxxxxxxxxxxxx
```

---

## 共通情報

### スキーマソース

3 つのバージョンとも、[octokit/graphql-schema](https://github.com/octokit/graphql-schema) リポジトリの `schema.json` を使用しています。REST API でタグ一覧を取得し、対話的にバージョンを選択してからスキーマ JSON をダウンロードします。

### テストフィクスチャ

`test/fixtures/mini-schema.json` を 3 言語で共有しています。SCALAR、ENUM、INTERFACE、UNION、OBJECT、INPUT_OBJECT の全 6 種を含むミニマルなスキーマです。

## ライセンス

GPL-3.0
