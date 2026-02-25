// types.ts --- GraphQL スカラー型から TypeScript 型へのマッピング

/**
 * GraphQL 型参照を解決した結果を保持する。
 * NON_NULL/LIST のネストを再帰的に解決した後の情報。
 */
export interface TypeRef {
  /** 基底型の名前（例: "String", "Issue"） */
  name: string;
  /** 基底型の kind（例: "SCALAR", "OBJECT"） */
  kind: string;
  /** トップレベルが nullable かどうか */
  nullable: boolean;
  /** リスト型かどうか */
  list: boolean;
  /** リスト自体が nullable かどうか（list=false の場合は true） */
  listNullable: boolean;
}

/**
 * GraphQL スカラー型から TypeScript 型名へのマッピング。
 */
export const SCALAR_MAP: Record<string, string> = {
  String: "string",
  Int: "number",
  Float: "number",
  Boolean: "boolean",
  ID: "string",
  URI: "string",
  DateTime: "string",
  HTML: "string",
  GitObjectID: "string",
  GitSSHRemote: "string",
  GitTimestamp: "string",
  Base64String: "string",
  PreciseDateTime: "string",
  Date: "string",
  X509Certificate: "string",
  BigInt: "number",
};

/**
 * TypeRef から TypeScript の型文字列を生成する。
 * 例: "string", "string | null", "User[]", "User[] | null"
 */
export function resolveTsType(typeRef: TypeRef): string {
  let base: string;

  switch (typeRef.kind) {
    case "SCALAR":
      base = SCALAR_MAP[typeRef.name] ?? "string";
      break;
    case "ENUM":
      base = typeRef.name;
      break;
    default:
      base = typeRef.name;
      break;
  }

  if (typeRef.list) {
    const inner = `${base}[]`;
    if (typeRef.listNullable) {
      return `${inner} | null`;
    }
    return inner;
  }

  if (typeRef.nullable) {
    return `${base} | null`;
  }

  return base;
}
