// schema.test.ts --- schema モジュールのテスト

import { describe, it, expect } from "vitest";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import {
  parseSchema,
  filterIntrospection,
  classifyTypes,
  resolveTypeRef,
  extractFields,
  extractInterfaces,
  extractEnumValues,
  extractPossibleTypes,
  buildUnionMembership,
  topologicalSort,
} from "../src/schema.js";

function loadMiniSchema() {
  const jsonStr = readFileSync(
    resolve(__dirname, "../../elisp/test/fixtures/mini-schema.json"),
    "utf-8",
  );
  return parseSchema(jsonStr);
}

describe("parseSchema", () => {
  it("mini-schema.json をパースできる", () => {
    const types = loadMiniSchema();
    expect(types.length).toBeGreaterThan(0);
  });

  it("data.__schema.types 形式をパースできる", () => {
    const json = JSON.stringify({
      data: { __schema: { types: [{ kind: "SCALAR", name: "String" }] } },
    });
    const types = parseSchema(json);
    expect(types).toHaveLength(1);
  });

  it("不正な JSON でエラーを投げる", () => {
    expect(() => parseSchema("invalid json")).toThrow();
  });

  it("型定義がない JSON でエラーを投げる", () => {
    expect(() => parseSchema('{"foo": "bar"}')).toThrow(
      "スキーマから型定義が見つかりません",
    );
  });
});

describe("filterIntrospection", () => {
  it("__ プレフィックスの型を除外する", () => {
    const types = loadMiniSchema();
    const filtered = filterIntrospection(types);
    expect(filtered.length).toBeLessThan(types.length);
    for (const t of filtered) {
      expect(t.name).not.toMatch(/^__/);
    }
  });
});

describe("classifyTypes", () => {
  it("kind ごとに分類できる", () => {
    const types = loadMiniSchema();
    const filtered = filterIntrospection(types);
    const classified = classifyTypes(filtered);
    expect(classified["SCALAR"]).toBeDefined();
    expect(classified["ENUM"]).toBeDefined();
    expect(classified["INTERFACE"]).toBeDefined();
    expect(classified["UNION"]).toBeDefined();
    expect(classified["OBJECT"]).toBeDefined();
    expect(classified["INPUT_OBJECT"]).toBeDefined();
  });
});

describe("resolveTypeRef", () => {
  it("NON_NULL > SCALAR(ID) を解決する", () => {
    const tr = resolveTypeRef({
      kind: "NON_NULL",
      name: null,
      ofType: { kind: "SCALAR", name: "ID", ofType: null },
    });
    expect(tr.name).toBe("ID");
    expect(tr.kind).toBe("SCALAR");
    expect(tr.nullable).toBe(false);
    expect(tr.list).toBe(false);
  });

  it("nullable SCALAR(String) を解決する", () => {
    const tr = resolveTypeRef({
      kind: "SCALAR",
      name: "String",
      ofType: null,
    });
    expect(tr.name).toBe("String");
    expect(tr.nullable).toBe(true);
    expect(tr.list).toBe(false);
  });

  it("LIST > NON_NULL > OBJECT(User) を解決する", () => {
    const tr = resolveTypeRef({
      kind: "LIST",
      name: null,
      ofType: {
        kind: "NON_NULL",
        name: null,
        ofType: { kind: "OBJECT", name: "User", ofType: null },
      },
    });
    expect(tr.name).toBe("User");
    expect(tr.kind).toBe("OBJECT");
    expect(tr.list).toBe(true);
    expect(tr.listNullable).toBe(true); // LIST 自体は nullable
  });

  it("NON_NULL > LIST > NON_NULL > SCALAR(String) を解決する", () => {
    const tr = resolveTypeRef({
      kind: "NON_NULL",
      name: null,
      ofType: {
        kind: "LIST",
        name: null,
        ofType: {
          kind: "NON_NULL",
          name: null,
          ofType: { kind: "SCALAR", name: "String", ofType: null },
        },
      },
    });
    expect(tr.name).toBe("String");
    expect(tr.list).toBe(true);
    expect(tr.listNullable).toBe(false); // NON_NULL > LIST
  });
});

describe("extractInterfaces", () => {
  it("Issue から Node と Labelable を抽出する", () => {
    const types = loadMiniSchema();
    const filtered = filterIntrospection(types);
    const issue = filtered.find((t) => t.name === "Issue")!;
    const interfaces = extractInterfaces(issue);
    expect(interfaces).toContain("Node");
    expect(interfaces).toContain("Labelable");
  });
});

describe("extractEnumValues", () => {
  it("IssueState から OPEN と CLOSED を抽出する", () => {
    const types = loadMiniSchema();
    const filtered = filterIntrospection(types);
    const issueState = filtered.find((t) => t.name === "IssueState")!;
    const values = extractEnumValues(issueState);
    expect(values).toHaveLength(2);
    expect(values.map((v) => v.name)).toContain("OPEN");
    expect(values.map((v) => v.name)).toContain("CLOSED");
  });
});

describe("buildUnionMembership", () => {
  it("UNION メンバーシップを構築できる", () => {
    const types = loadMiniSchema();
    const filtered = filterIntrospection(types);
    const membership = buildUnionMembership(filtered);
    expect(membership["Issue"]).toContain("IssueOrPullRequest");
  });
});

describe("topologicalSort", () => {
  it("SCALAR が OBJECT より前に来る", () => {
    const types = loadMiniSchema();
    const filtered = filterIntrospection(types);
    const sorted = topologicalSort(filtered);
    const firstScalar = sorted.findIndex((t) => t.kind === "SCALAR");
    const firstObject = sorted.findIndex((t) => t.kind === "OBJECT");
    expect(firstScalar).toBeLessThan(firstObject);
  });
});
