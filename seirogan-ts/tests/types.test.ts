// types.test.ts --- types モジュールのテスト

import { describe, it, expect } from "vitest";
import { resolveTsType, SCALAR_MAP, type TypeRef } from "../src/types.js";

describe("SCALAR_MAP", () => {
  it("基本的なスカラー型のマッピングが正しい", () => {
    expect(SCALAR_MAP["String"]).toBe("string");
    expect(SCALAR_MAP["Int"]).toBe("number");
    expect(SCALAR_MAP["Float"]).toBe("number");
    expect(SCALAR_MAP["Boolean"]).toBe("boolean");
    expect(SCALAR_MAP["ID"]).toBe("string");
  });

  it("GitHub カスタムスカラーのマッピングが正しい", () => {
    expect(SCALAR_MAP["DateTime"]).toBe("string");
    expect(SCALAR_MAP["URI"]).toBe("string");
    expect(SCALAR_MAP["HTML"]).toBe("string");
    expect(SCALAR_MAP["BigInt"]).toBe("number");
  });
});

describe("resolveTsType", () => {
  it("non-null スカラー型を解決する", () => {
    const tr: TypeRef = {
      name: "String",
      kind: "SCALAR",
      nullable: false,
      list: false,
      listNullable: true,
    };
    expect(resolveTsType(tr)).toBe("string");
  });

  it("nullable スカラー型を解決する", () => {
    const tr: TypeRef = {
      name: "String",
      kind: "SCALAR",
      nullable: true,
      list: false,
      listNullable: true,
    };
    expect(resolveTsType(tr)).toBe("string | null");
  });

  it("リスト型を解決する", () => {
    const tr: TypeRef = {
      name: "User",
      kind: "OBJECT",
      nullable: false,
      list: true,
      listNullable: false,
    };
    expect(resolveTsType(tr)).toBe("User[]");
  });

  it("nullable リスト型を解決する", () => {
    const tr: TypeRef = {
      name: "User",
      kind: "OBJECT",
      nullable: true,
      list: true,
      listNullable: true,
    };
    expect(resolveTsType(tr)).toBe("User[] | null");
  });

  it("ENUM 型を解決する", () => {
    const tr: TypeRef = {
      name: "IssueState",
      kind: "ENUM",
      nullable: false,
      list: false,
      listNullable: true,
    };
    expect(resolveTsType(tr)).toBe("IssueState");
  });

  it("Int スカラーを number に変換する", () => {
    const tr: TypeRef = {
      name: "Int",
      kind: "SCALAR",
      nullable: false,
      list: false,
      listNullable: true,
    };
    expect(resolveTsType(tr)).toBe("number");
  });
});
