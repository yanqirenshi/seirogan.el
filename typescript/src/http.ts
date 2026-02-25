// http.ts --- GitHub API との HTTP 通信

/**
 * 環境変数から GitHub トークンを取得する。
 */
export function getToken(): string | undefined {
  return process.env.GITHUB_TOKEN;
}

/**
 * HTTP GET リクエストを送信する。
 */
async function request(
  url: string,
  token?: string,
): Promise<{ body: string; headers: Headers }> {
  const headers: Record<string, string> = {
    Accept: "application/vnd.github.v3+json",
    "User-Agent": "seirogan-ts",
  };

  if (token) {
    headers["Authorization"] = `token ${token}`;
  }

  const response = await fetch(url, { headers });

  if (response.status === 403) {
    throw new Error(
      "seirogan: レート制限に達しました (HTTP 403)。GITHUB_TOKEN 環境変数を設定してください。",
    );
  }
  if (response.status === 404) {
    throw new Error(
      `seirogan: リソースが見つかりません (HTTP 404): ${url}`,
    );
  }
  if (!response.ok) {
    throw new Error(
      `seirogan: HTTP エラー ${response.status}: ${url}`,
    );
  }

  const body = await response.text();
  return { body, headers: response.headers };
}

/**
 * Link ヘッダーから次ページの URL を抽出する。
 */
function parseLinkHeader(link: string): string | null {
  for (const part of link.split(",")) {
    const trimmed = part.trim();
    if (trimmed.includes('rel="next"')) {
      const match = trimmed.match(/<([^>]+)>/);
      if (match) {
        return match[1];
      }
    }
  }
  return null;
}

/**
 * octokit/graphql-schema の全タグ名を取得する。
 * ページネーションを処理して全ページのタグを連結する。
 */
export async function fetchTags(
  githubHost: string,
  schemaRepo: string,
): Promise<string[]> {
  const token = getToken();
  let url: string | null =
    `https://${githubHost}/repos/${schemaRepo}/tags?per_page=100`;
  const allTags: string[] = [];
  let pageCount = 0;

  console.error("seirogan: タグ一覧を取得中...");

  while (url) {
    pageCount++;
    if (pageCount > 1) {
      console.error(`seirogan: タグ一覧を取得中... (ページ ${pageCount})`);
    }

    const { body, headers } = await request(url, token);
    const tagsJson = JSON.parse(body) as { name: string }[];
    const tagNames = tagsJson.map((tag) => tag.name);
    allTags.push(...tagNames);

    const link = headers.get("link");
    url = link ? parseLinkHeader(link) : null;
  }

  console.error(`seirogan: ${allTags.length} 個のタグを取得しました`);
  return allTags;
}

/**
 * 指定したタグのスキーマ JSON 文字列をダウンロードする。
 */
export async function fetchSchema(
  schemaRepo: string,
  tag: string,
): Promise<string> {
  console.error(`seirogan: スキーマをダウンロード中 (${tag})...`);
  const url = `https://raw.githubusercontent.com/${schemaRepo}/${tag}/schema.json`;
  const token = getToken();
  const { body } = await request(url, token);
  console.error(
    `seirogan: スキーマのダウンロードが完了しました (${body.length} bytes)`,
  );
  return body;
}

// テスト用にエクスポート
export { parseLinkHeader };
