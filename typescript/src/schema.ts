// schema.ts --- GraphQL スキーマの JSON パースと型解析

import type { TypeRef } from "./types.js";

/** GraphQL 型定義の JSON 構造 */
export interface GraphQLType {
  kind: string;
  name: string | null;
  description: string | null;
  fields: GraphQLField[] | null;
  inputFields: GraphQLInputField[] | null;
  interfaces: { kind?: string; name: string }[] | null;
  enumValues: GraphQLEnumValue[] | null;
  possibleTypes: { name: string }[] | null;
}

/** フィールド定義 */
export interface GraphQLField {
  name: string;
  description: string | null;
  args: GraphQLArgument[];
  type: GraphQLTypeRef;
  isDeprecated: boolean;
  deprecationReason: string | null;
}

/** 入力フィールド定義 */
export interface GraphQLInputField {
  name: string;
  description: string | null;
  type: GraphQLTypeRef;
  defaultValue: string | null;
}

/** 引数定義 */
export interface GraphQLArgument {
  name: string;
  description: string | null;
  type: GraphQLTypeRef;
  defaultValue: string | null;
}

/** 列挙値定義 */
export interface GraphQLEnumValue {
  name: string;
  description: string | null;
  isDeprecated: boolean;
  deprecationReason: string | null;
}

/** 型参照（JSON 内のネスト構造） */
export interface GraphQLTypeRef {
  kind: string;
  name: string | null;
  ofType: GraphQLTypeRef | null;
}

/**
 * スキーマ JSON 文字列をパースして型定義の配列を返す。
 * 以下の形式に対応:
 *   {"data": {"__schema": {"types": [...]}}}
 *   {"__schema": {"types": [...]}}
 *   {"types": [...]}（octokit 形式）
 */
export function parseSchema(jsonString: string): GraphQLType[] {
  const parsed = JSON.parse(jsonString);

  const types =
    parsed?.data?.__schema?.types ??
    parsed?.__schema?.types ??
    parsed?.types;

  if (!Array.isArray(types)) {
    throw new Error("seirogan: スキーマから型定義が見つかりません");
  }

  return types as GraphQLType[];
}

/**
 * GraphQL イントロスペクション内部型（__ プレフィックス）を除外する。
 */
export function filterIntrospection(types: GraphQLType[]): GraphQLType[] {
  return types.filter((t) => !t.name?.startsWith("__"));
}

/**
 * 型を kind ごとに分類する。
 */
export function classifyTypes(
  types: GraphQLType[],
): Record<string, GraphQLType[]> {
  const result: Record<string, GraphQLType[]> = {};
  for (const t of types) {
    if (!result[t.kind]) {
      result[t.kind] = [];
    }
    result[t.kind].push(t);
  }
  return result;
}

/**
 * 型参照オブジェクトを再帰的に解決して TypeRef を返す。
 */
export function resolveTypeRef(typeObj: GraphQLTypeRef): TypeRef {
  return resolveTypeRefInner(typeObj, true, false, true);
}

/**
 * 型参照を再帰的に解決する内部関数。
 */
function resolveTypeRefInner(
  typeObj: GraphQLTypeRef,
  nullable: boolean,
  list: boolean,
  listNullable: boolean,
): TypeRef {
  const { kind, name, ofType } = typeObj;

  switch (kind) {
    case "NON_NULL":
      if (ofType) {
        if (list) {
          // リスト内の要素が NON_NULL → リスト全体の nullable は変えない
          return resolveTypeRefInner(ofType, nullable, list, listNullable);
        }
        // トップレベルの NON_NULL → nullable を false に
        return resolveTypeRefInner(ofType, false, list, false);
      }
      break;
    case "LIST":
      if (ofType) {
        // LIST に入る → 現在の nullable がリスト自体の nullable になる
        return resolveTypeRefInner(ofType, nullable, true, nullable);
      }
      break;
  }

  // 基底型に到達
  return {
    name: name ?? "",
    kind,
    nullable,
    list,
    listNullable: list ? listNullable : true,
  };
}

/**
 * 型定義からフィールド一覧を抽出する（OBJECT/INTERFACE 用）。
 */
export function extractFields(typeDef: GraphQLType): GraphQLField[] {
  return typeDef.fields ?? [];
}

/**
 * INPUT_OBJECT 型定義から inputFields を抽出する。
 */
export function extractInputFields(
  typeDef: GraphQLType,
): GraphQLInputField[] {
  return typeDef.inputFields ?? [];
}

/**
 * OBJECT 型定義が実装するインターフェース名のリストを返す。
 */
export function extractInterfaces(typeDef: GraphQLType): string[] {
  return (typeDef.interfaces ?? []).map((i) => i.name);
}

/**
 * ENUM 型定義から enumValues を抽出する。
 */
export function extractEnumValues(typeDef: GraphQLType): GraphQLEnumValue[] {
  return typeDef.enumValues ?? [];
}

/**
 * UNION/INTERFACE 型定義から possibleTypes の名前リストを返す。
 */
export function extractPossibleTypes(typeDef: GraphQLType): string[] {
  return (typeDef.possibleTypes ?? []).map((pt) => pt.name);
}

/**
 * UNION メンバーシップマップを構築する。
 * 各 OBJECT 型がどの UNION に属するかの逆引きマップ。
 */
export function buildUnionMembership(
  types: GraphQLType[],
): Record<string, string[]> {
  const membership: Record<string, string[]> = {};
  for (const t of types) {
    if (t.kind === "UNION" && t.name) {
      const possibleTypes = extractPossibleTypes(t);
      for (const memberName of possibleTypes) {
        if (!membership[memberName]) {
          membership[memberName] = [];
        }
        membership[memberName].push(t.name);
      }
    }
  }
  return membership;
}

/**
 * 型をトポロジカルソートする。
 * SCALAR → ENUM → INTERFACE → UNION → OBJECT → INPUT_OBJECT の順で返す。
 */
export function topologicalSort(types: GraphQLType[]): GraphQLType[] {
  const classified = classifyTypes(types);
  const order = [
    "SCALAR",
    "ENUM",
    "INTERFACE",
    "UNION",
    "OBJECT",
    "INPUT_OBJECT",
  ];

  const result: GraphQLType[] = [];
  for (const kind of order) {
    if (classified[kind]) {
      result.push(...classified[kind]);
    }
  }
  return result;
}
