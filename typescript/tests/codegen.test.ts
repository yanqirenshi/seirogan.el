// codegen.test.ts --- codegen モジュールのテスト

import { describe, it, expect } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { parseSchema, filterIntrospection } from "../src/schema.js";
import { generateAll } from "../src/codegen.js";

function loadAndFilter() {
  const jsonStr = readFileSync(
    resolve(__dirname, "../../elisp/test/fixtures/mini-schema.json"),
    "utf-8",
  );
  const types = parseSchema(jsonStr);
  return filterIntrospection(types);
}

describe("generateAll", () => {
  it("ヘッダーにスキーマバージョンを含む", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test-v1.0");
    expect(output).toContain("スキーマバージョン: test-v1.0");
  });

  it("ENUM を生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("export enum IssueState");
    expect(output).toContain('Open = "OPEN"');
    expect(output).toContain('Closed = "CLOSED"');
  });

  it("INTERFACE を生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("export interface Node");
    expect(output).toContain("id: string");
  });

  it("UNION を生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("export type IssueOrPullRequest =");
    expect(output).toContain("Issue | Repository");
  });

  it("OBJECT を生成する（extends 付き）", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("export interface Repository extends Node");
    expect(output).toContain(
      "export interface Issue extends Node, Labelable",
    );
  });

  it("OBJECT のフィールドを生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    // Repository のフィールド
    expect(output).toContain("name: string;");
    expect(output).toContain("description: string | null;");
    expect(output).toContain("stargazerCount: number;");
  });

  it("deprecated フィールドに @deprecated を付ける", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("@deprecated");
    expect(output).toContain("Use newField instead.");
  });

  it("INPUT_OBJECT を生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("export interface CreateIssueInput");
    expect(output).toContain("title: string;");
    expect(output).toContain("body: string | null;");
  });

  it("カスタムスカラーの型エイリアスを生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    expect(output).toContain("export type DateTime = string;");
    expect(output).toContain("export type URI = string;");
  });

  it("リスト型フィールドを正しく生成する", () => {
    const types = loadAndFilter();
    const output = generateAll(types, "test");
    // Issue.assignees は LIST > NON_NULL > OBJECT(User) → User[] | null
    expect(output).toContain("assignees: User[] | null;");
  });
});
