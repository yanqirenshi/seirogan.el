// main.rs --- seirogan CLI エントリポイント
//
// GitHub GraphQL スキーマから Rust 型定義を自動生成する CLI ツール。

mod codegen;
mod http;
mod schema;
mod types;

use clap::Parser;
use std::fs;
use std::path::PathBuf;

/// GitHub GraphQL スキーマから Rust 型定義を自動生成する。
#[derive(Parser, Debug)]
#[command(name = "seirogan", version, about)]
struct Cli {
    /// ローカルのスキーマ JSON ファイルを使用する
    #[arg(short, long)]
    file: Option<PathBuf>,

    /// 出力ファイルパス（デフォルト: generated/schema.rs）
    #[arg(short, long)]
    output: Option<PathBuf>,

    /// GitHub API ホスト名
    #[arg(long, default_value = "api.github.com")]
    github_host: String,

    /// スキーマリポジトリ（owner/repo 形式）
    #[arg(long, default_value = "octokit/graphql-schema")]
    schema_repo: String,
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let cli = Cli::parse();

    let (json_string, tag) = if let Some(file_path) = &cli.file {
        // ローカルファイルからスキーマを読み込む
        let json = fs::read_to_string(file_path)
            .map_err(|e| format!("ファイルの読み込みに失敗しました: {}", e))?;
        let tag = format!("local:{}", file_path.display());
        (json, tag)
    } else {
        // GitHub からタグ一覧を取得
        let tags = http::fetch_tags(&cli.github_host, &cli.schema_repo)?;
        if tags.is_empty() {
            return Err("タグが見つかりませんでした".into());
        }

        // 対話的にタグを選択
        let selection = dialoguer::FuzzySelect::new()
            .with_prompt("スキーマバージョンを選択")
            .items(&tags)
            .default(0)
            .interact()?;

        let selected_tag = &tags[selection];

        // スキーマ JSON をダウンロード
        let json = http::fetch_schema(&cli.schema_repo, selected_tag)?;
        (json, selected_tag.clone())
    };

    // スキーマをパース
    let all_types = schema::parse_schema(&json_string)?;

    // イントロスペクション型を除外
    let filtered = schema::filter_introspection(all_types);

    eprintln!(
        "seirogan: {} 型を処理中...",
        filtered.len()
    );

    // コード生成
    let output = codegen::generate_all(&filtered, &tag);

    // 出力先の決定
    let output_path = cli.output.unwrap_or_else(|| {
        let dir = PathBuf::from("generated");
        if !dir.exists() {
            fs::create_dir_all(&dir).expect("出力ディレクトリの作成に失敗しました");
        }
        dir.join("schema.rs")
    });

    // 親ディレクトリの確認・作成
    if let Some(parent) = output_path.parent() {
        if !parent.exists() {
            fs::create_dir_all(parent)?;
        }
    }

    // ファイルに書き出し
    fs::write(&output_path, &output)?;

    eprintln!(
        "seirogan: 生成完了 → {} ({} bytes)",
        output_path.display(),
        output.len()
    );

    Ok(())
}
