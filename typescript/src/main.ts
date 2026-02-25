#!/usr/bin/env node
// main.ts --- seirogan CLI エントリポイント
//
// GitHub GraphQL スキーマから TypeScript 型定義を自動生成する CLI ツール。

import { Command } from "commander";
import { select } from "@inquirer/prompts";
import { readFileSync, writeFileSync, mkdirSync, existsSync } from "node:fs";
import { dirname, resolve } from "node:path";

import { fetchTags, fetchSchema } from "./http.js";
import { parseSchema, filterIntrospection } from "./schema.js";
import { generateAll } from "./codegen.js";

const program = new Command();

program
  .name("seirogan")
  .description(
    "GitHub GraphQL スキーマから TypeScript 型定義を自動生成する",
  )
  .version("0.1.0")
  .option("-f, --file <path>", "ローカルのスキーマ JSON ファイルを使用する")
  .option(
    "-o, --output <path>",
    "出力ファイルパス（デフォルト: generated/schema.ts）",
  )
  .option(
    "--github-host <host>",
    "GitHub API ホスト名",
    "api.github.com",
  )
  .option(
    "--schema-repo <repo>",
    "スキーマリポジトリ（owner/repo 形式）",
    "octokit/graphql-schema",
  )
  .action(async (options) => {
    try {
      let jsonString: string;
      let tag: string;

      if (options.file) {
        // ローカルファイルからスキーマを読み込む
        jsonString = readFileSync(options.file, "utf-8");
        tag = `local:${options.file}`;
      } else {
        // GitHub からタグ一覧を取得
        const tags = await fetchTags(options.githubHost, options.schemaRepo);
        if (tags.length === 0) {
          throw new Error("タグが見つかりませんでした");
        }

        // 対話的にタグを選択（最初の20件を選択肢として表示）
        const displayTags = tags.slice(0, 20);
        const selectedTag = await select({
          message: "スキーマバージョンを選択:",
          choices: displayTags.map((t) => ({ name: t, value: t })),
        });

        // スキーマ JSON をダウンロード
        jsonString = await fetchSchema(options.schemaRepo, selectedTag);
        tag = selectedTag;
      }

      // スキーマをパース
      const allTypes = parseSchema(jsonString);

      // イントロスペクション型を除外
      const filtered = filterIntrospection(allTypes);

      console.error(`seirogan: ${filtered.length} 型を処理中...`);

      // コード生成
      const output = generateAll(filtered, tag);

      // 出力先の決定
      const outputPath = options.output ?? resolve("generated", "schema.ts");

      // 親ディレクトリの確認・作成
      const dir = dirname(outputPath);
      if (!existsSync(dir)) {
        mkdirSync(dir, { recursive: true });
      }

      // ファイルに書き出し
      writeFileSync(outputPath, output, "utf-8");

      console.error(
        `seirogan: 生成完了 → ${outputPath} (${output.length} bytes)`,
      );
    } catch (error) {
      if (error instanceof Error) {
        console.error(`エラー: ${error.message}`);
      } else {
        console.error("予期しないエラーが発生しました");
      }
      process.exit(1);
    }
  });

program.parse();
