// http.rs --- GitHub API との HTTP 通信

use thiserror::Error;

/// HTTP 通信に関連するエラー型。
#[derive(Error, Debug)]
pub enum HttpError {
    #[error("HTTP リクエストエラー: {0}")]
    Request(#[from] reqwest::Error),

    #[error("JSON パースエラー: {0}")]
    Json(#[from] serde_json::Error),

    #[error("HTTP エラー {status}: {url}")]
    Status { status: u16, url: String },

    #[error("レート制限に達しました (HTTP 403)。GITHUB_TOKEN 環境変数を設定してください。")]
    RateLimit,

    #[error("リソースが見つかりません (HTTP 404): {0}")]
    NotFound(String),
}

/// 環境変数から GitHub トークンを取得する。
pub fn get_token() -> Option<String> {
    std::env::var("GITHUB_TOKEN").ok()
}

/// HTTP GET リクエストを送信し、(body, headers) を返す。
fn request(url: &str, token: Option<&str>) -> Result<(String, reqwest::header::HeaderMap), HttpError> {
    let client = reqwest::blocking::Client::new();
    let mut req = client
        .get(url)
        .header("Accept", "application/vnd.github.v3+json")
        .header("User-Agent", "seirogan-rs");

    if let Some(t) = token {
        req = req.header("Authorization", format!("token {}", t));
    }

    let response = req.send()?;
    let status = response.status().as_u16();
    let headers = response.headers().clone();

    match status {
        200..=299 => {
            let body = response.text()?;
            Ok((body, headers))
        }
        403 => Err(HttpError::RateLimit),
        404 => Err(HttpError::NotFound(url.to_string())),
        _ => Err(HttpError::Status {
            status,
            url: url.to_string(),
        }),
    }
}

/// Link ヘッダーから次ページの URL を抽出する。
fn parse_link_header(link: &str) -> Option<String> {
    // <url>; rel="next" パターンを探す
    for part in link.split(',') {
        let part = part.trim();
        if part.contains("rel=\"next\"") {
            if let Some(start) = part.find('<') {
                if let Some(end) = part.find('>') {
                    return Some(part[start + 1..end].to_string());
                }
            }
        }
    }
    None
}

/// octokit/graphql-schema の全タグ名を取得する。
/// ページネーションを処理して全ページのタグを連結する。
pub fn fetch_tags(
    github_host: &str,
    schema_repo: &str,
) -> Result<Vec<String>, HttpError> {
    let token = get_token();
    let token_ref = token.as_deref();
    let mut url = format!(
        "https://{}/repos/{}/tags?per_page=100",
        github_host, schema_repo
    );
    let mut all_tags = Vec::new();
    let mut page_count = 0;

    eprintln!("seirogan: タグ一覧を取得中...");

    loop {
        page_count += 1;
        if page_count > 1 {
            eprintln!("seirogan: タグ一覧を取得中... (ページ {})", page_count);
        }

        let (body, headers) = request(&url, token_ref)?;
        let tags_json: Vec<serde_json::Value> = serde_json::from_str(&body)?;
        let tag_names: Vec<String> = tags_json
            .iter()
            .filter_map(|tag| tag.get("name").and_then(|n| n.as_str()))
            .map(String::from)
            .collect();

        all_tags.extend(tag_names);

        // 次ページの確認
        let next_url = headers
            .get("link")
            .and_then(|v| v.to_str().ok())
            .and_then(parse_link_header);

        match next_url {
            Some(next) => url = next,
            None => break,
        }
    }

    eprintln!("seirogan: {} 個のタグを取得しました", all_tags.len());
    Ok(all_tags)
}

/// 指定したタグのスキーマ JSON 文字列をダウンロードする。
pub fn fetch_schema(
    schema_repo: &str,
    tag: &str,
) -> Result<String, HttpError> {
    eprintln!("seirogan: スキーマをダウンロード中 ({})...", tag);
    let url = format!(
        "https://raw.githubusercontent.com/{}/{}/schema.json",
        schema_repo, tag
    );
    let token = get_token();
    let (body, _) = request(&url, token.as_deref())?;
    eprintln!(
        "seirogan: スキーマのダウンロードが完了しました ({} bytes)",
        body.len()
    );
    Ok(body)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_link_header_with_next() {
        let link = r#"<https://api.github.com/repos/octokit/graphql-schema/tags?page=2>; rel="next", <https://api.github.com/repos/octokit/graphql-schema/tags?page=5>; rel="last""#;
        let next = parse_link_header(link);
        assert_eq!(
            next,
            Some("https://api.github.com/repos/octokit/graphql-schema/tags?page=2".to_string())
        );
    }

    #[test]
    fn test_parse_link_header_without_next() {
        let link = r#"<https://api.github.com/repos/octokit/graphql-schema/tags?page=1>; rel="prev", <https://api.github.com/repos/octokit/graphql-schema/tags?page=5>; rel="last""#;
        let next = parse_link_header(link);
        assert!(next.is_none());
    }

    #[test]
    fn test_get_token_from_env() {
        // 環境変数が設定されていない場合は None
        // テスト環境では明示的なテストは難しいので、関数が動作することのみ確認
        let _ = get_token();
    }
}
