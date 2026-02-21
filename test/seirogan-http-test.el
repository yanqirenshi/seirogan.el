;;; seirogan-http-test.el --- seirogan-http のテスト -*- lexical-binding: t; -*-

;;; Commentary:

;; seirogan-http モジュールの単体テスト。
;; HTTP リクエストはモックで差し替えてテストする。

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'seirogan-http)

;; --- Link ヘッダーパースのテスト ---

(ert-deftest seirogan-http-test--parse-link-header-with-next ()
  "Link ヘッダーから次ページ URL が正しく抽出されることを検証。"
  (let ((header "<https://api.github.com/repos/octokit/graphql-schema/tags?page=2>; rel=\"next\", <https://api.github.com/repos/octokit/graphql-schema/tags?page=5>; rel=\"last\""))
    (should (string= (seirogan-http--parse-link-header header)
                     "https://api.github.com/repos/octokit/graphql-schema/tags?page=2"))))

(ert-deftest seirogan-http-test--parse-link-header-no-next ()
  "次ページがない Link ヘッダーで nil が返ることを検証。"
  (let ((header "<https://api.github.com/repos/octokit/graphql-schema/tags?page=1>; rel=\"prev\", <https://api.github.com/repos/octokit/graphql-schema/tags?page=5>; rel=\"last\""))
    (should (null (seirogan-http--parse-link-header header)))))

(ert-deftest seirogan-http-test--parse-link-header-nil ()
  "nil の Link ヘッダーで nil が返ることを検証。"
  (should (null (seirogan-http--parse-link-header nil))))

;; --- HTTP レスポンスパースのテスト ---

(ert-deftest seirogan-http-test--parse-response ()
  "HTTP レスポンスが正しくパースされることを検証。"
  (with-temp-buffer
    (insert "HTTP/1.1 200 OK\r\n")
    (insert "Content-Type: application/json\r\n")
    (insert "Link: <https://example.com?page=2>; rel=\"next\"\r\n")
    (insert "\r\n")
    (insert "{\"test\": true}")
    (let ((result (seirogan-http--parse-response)))
      ;; ステータスコード
      (should (= (car result) 200))
      ;; ヘッダー
      (should (string= (cdr (assoc "Content-Type" (cdr result)))
                       "application/json"))
      ;; ポイントがボディの先頭にある
      (should (string= (buffer-substring-no-properties (point) (point-max))
                       "{\"test\": true}")))))

;; --- ステータスコード検査のテスト ---

(ert-deftest seirogan-http-test--check-status-200 ()
  "200 ステータスでエラーが発生しないことを検証。"
  (should (null (seirogan-http--check-status 200 "https://example.com"))))

(ert-deftest seirogan-http-test--check-status-403 ()
  "403 ステータスでレート制限エラーが発生することを検証。"
  (should-error (seirogan-http--check-status 403 "https://example.com")
                :type 'user-error))

(ert-deftest seirogan-http-test--check-status-404 ()
  "404 ステータスでリソース未検出エラーが発生することを検証。"
  (should-error (seirogan-http--check-status 404 "https://example.com")
                :type 'user-error))

(ert-deftest seirogan-http-test--check-status-500 ()
  "500 ステータスでサーバーエラーが発生することを検証。"
  (should-error (seirogan-http--check-status 500 "https://example.com")
                :type 'user-error))

;; --- タグ一覧取得のモックテスト ---

(ert-deftest seirogan-http-test--fetch-tags-mock ()
  "タグ一覧取得がモックで正しく動作することを検証。"
  (cl-letf (((symbol-function 'url-retrieve-synchronously)
             (lambda (_url &rest _)
               (let ((buf (generate-new-buffer " *test-response*")))
                 (with-current-buffer buf
                   (insert "HTTP/1.1 200 OK\r\n")
                   (insert "Content-Type: application/json\r\n")
                   (insert "\r\n")
                   (insert "[{\"name\":\"v15.0.0\"},{\"name\":\"v14.0.0\"}]"))
                 buf)))
            ((symbol-function 'seirogan-http-get-token)
             (lambda () nil)))
    (let ((tags (seirogan-http-fetch-tags)))
      (should (equal tags '("v15.0.0" "v14.0.0"))))))

(provide 'seirogan-http-test)
;;; seirogan-http-test.el ends here
