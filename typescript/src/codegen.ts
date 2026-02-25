// codegen.ts --- TypeScript コード生成ロジック

import type { GraphQLType, GraphQLField, GraphQLInputField } from "./schema.js";
import {
  extractFields,
  extractInputFields,
  extractInterfaces,
  extractEnumValues,
  extractPossibleTypes,
  resolveTypeRef,
  buildUnionMembership,
  topologicalSort,
} from "./schema.js";
import { resolveTsType, SCALAR_MAP } from "./types.js";

/**
 * 全型から TypeScript コードを生成する。
 */
export function generateAll(types: GraphQLType[], tag: string): string {
  const lines: string[] = [];

  // ファイルヘッダー
  lines.push("// このファイルは seirogan によって自動生成されました。");
  lines.push(`// スキーマバージョン: ${tag}`);
  lines.push("// 手動で編集しないでください。");
  lines.push("");

  // トポロジカルソート
  const sorted = topologicalSort(types);

  // UNION メンバーシップマップ
  const _unionMembership = buildUnionMembership(types);

  for (const typeDef of sorted) {
    const kind = typeDef.kind;

    switch (kind) {
      case "SCALAR":
        generateScalar(lines, typeDef);
        break;
      case "ENUM":
        generateEnum(lines, typeDef);
        break;
      case "INTERFACE":
        generateInterface(lines, typeDef);
        break;
      case "UNION":
        generateUnion(lines, typeDef);
        break;
      case "OBJECT":
        generateObject(lines, typeDef);
        break;
      case "INPUT_OBJECT":
        generateInputObject(lines, typeDef);
        break;
      default:
        lines.push(`// 未対応の型: ${typeDef.name} (kind=${kind})`);
        break;
    }
  }

  return lines.join("\n");
}

/**
 * SCALAR 型のコード生成。
 * カスタムスカラーのみ型エイリアスとして出力する。
 */
function generateScalar(lines: string[], typeDef: GraphQLType): void {
  const name = typeDef.name ?? "";
  const desc = typeDef.description;

  // 標準スカラー型はエイリアス不要
  const standard = ["String", "Int", "Float", "Boolean", "ID"];
  if (standard.includes(name)) {
    return;
  }

  const tsType = SCALAR_MAP[name] ?? "string";
  if (desc) {
    lines.push(`/** ${desc} */`);
  }
  lines.push(`export type ${name} = ${tsType};`);
  lines.push("");
}

/**
 * ENUM 型のコード生成。
 */
function generateEnum(lines: string[], typeDef: GraphQLType): void {
  const name = typeDef.name ?? "";
  const desc = typeDef.description;
  const values = extractEnumValues(typeDef);

  if (desc) {
    lines.push(`/** ${desc} */`);
  }
  lines.push(`export enum ${name} {`);

  for (const val of values) {
    if (val.description) {
      lines.push(`  /** ${val.description} */`);
    }
    if (val.isDeprecated) {
      const reason = val.deprecationReason
        ? ` ${val.deprecationReason}`
        : "";
      lines.push(`  /** @deprecated${reason} */`);
    }
    // PascalCase のバリアント名を生成
    const variantName = enumVariantName(val.name);
    lines.push(`  ${variantName} = "${val.name}",`);
  }

  lines.push("}");
  lines.push("");
}

/**
 * ENUM のバリアント名を生成する。
 * SCREAMING_SNAKE_CASE → PascalCase に変換。
 */
function enumVariantName(name: string): string {
  return name
    .split("_")
    .map((part) => part.charAt(0).toUpperCase() + part.slice(1).toLowerCase())
    .join("");
}

/**
 * INTERFACE 型のコード生成。
 */
function generateInterface(lines: string[], typeDef: GraphQLType): void {
  const name = typeDef.name ?? "";
  const desc = typeDef.description;
  const fields = extractFields(typeDef);

  if (desc) {
    lines.push(`/** ${desc} */`);
  }
  lines.push(`export interface ${name} {`);

  for (const field of fields) {
    generateFieldLine(lines, field);
  }

  lines.push("}");
  lines.push("");
}

/**
 * UNION 型のコード生成。
 * TypeScript では union type として表現する。
 */
function generateUnion(lines: string[], typeDef: GraphQLType): void {
  const name = typeDef.name ?? "";
  const desc = typeDef.description;
  const possibleTypes = extractPossibleTypes(typeDef);

  if (desc) {
    lines.push(`/** ${desc} */`);
  }
  lines.push(`export type ${name} = ${possibleTypes.join(" | ")};`);
  lines.push("");
}

/**
 * OBJECT 型のコード生成。
 * interface として生成し、implements するインターフェースは extends で表現。
 */
function generateObject(lines: string[], typeDef: GraphQLType): void {
  const name = typeDef.name ?? "";
  const desc = typeDef.description;
  const fields = extractFields(typeDef);
  const interfaces = extractInterfaces(typeDef);

  if (desc) {
    lines.push(`/** ${desc} */`);
  }

  let declaration = `export interface ${name}`;
  if (interfaces.length > 0) {
    declaration += ` extends ${interfaces.join(", ")}`;
  }
  lines.push(`${declaration} {`);

  for (const field of fields) {
    generateFieldLine(lines, field);
  }

  lines.push("}");
  lines.push("");
}

/**
 * INPUT_OBJECT 型のコード生成。
 */
function generateInputObject(lines: string[], typeDef: GraphQLType): void {
  const name = typeDef.name ?? "";
  const desc = typeDef.description;
  const fields = extractInputFields(typeDef);

  if (desc) {
    lines.push(`/** ${desc} */`);
  }
  lines.push(`export interface ${name} {`);

  for (const field of fields) {
    generateInputFieldLine(lines, field);
  }

  lines.push("}");
  lines.push("");
}

/**
 * フィールドの TypeScript コードを生成する（OBJECT/INTERFACE 用）。
 */
function generateFieldLine(lines: string[], field: GraphQLField): void {
  const typeRef = resolveTypeRef(field.type);
  const tsType = resolveTsType(typeRef);

  if (field.description) {
    lines.push(`  /** ${field.description} */`);
  }
  if (field.isDeprecated) {
    const reason = field.deprecationReason
      ? ` ${field.deprecationReason}`
      : "";
    lines.push(`  /** @deprecated${reason} */`);
  }
  lines.push(`  ${field.name}: ${tsType};`);
}

/**
 * 入力フィールドの TypeScript コードを生成する（INPUT_OBJECT 用）。
 */
function generateInputFieldLine(
  lines: string[],
  field: GraphQLInputField,
): void {
  const typeRef = resolveTypeRef(field.type);
  const tsType = resolveTsType(typeRef);

  if (field.description) {
    lines.push(`  /** ${field.description} */`);
  }
  lines.push(`  ${field.name}: ${tsType};`);
}
