// codegen.rs --- Rust コード生成ロジック

use heck::ToSnakeCase;
use serde_json::Value;
use std::collections::HashMap;
use std::fmt::Write;

use crate::schema;
use crate::types::{self, TypeRef};

/// 全型からRustコードを生成する。
/// types: フィルタ済みの型定義リスト
/// tag: スキーマバージョンのタグ名
pub fn generate_all(types: &[Value], tag: &str) -> String {
    let mut output = String::new();

    // ファイルヘッダー
    writeln!(output, "// このファイルは seirogan によって自動生成されました。").unwrap();
    writeln!(output, "// スキーマバージョン: {}", tag).unwrap();
    writeln!(output, "// 手動で編集しないでください。").unwrap();
    writeln!(output).unwrap();
    writeln!(output, "#![allow(dead_code)]").unwrap();
    writeln!(output, "#![allow(non_camel_case_types)]").unwrap();
    writeln!(output).unwrap();
    writeln!(output, "use serde::{{Deserialize, Serialize}};").unwrap();
    writeln!(output, "use std::fmt;").unwrap();
    writeln!(output).unwrap();

    // トポロジカルソート
    let sorted = schema::topological_sort(types.to_vec());

    // UNION メンバーシップマップを構築
    let union_membership = schema::build_union_membership(types);

    // INTERFACE のフィールド情報を収集（trait 生成用）
    let interface_fields = collect_interface_fields(types);

    for type_def in &sorted {
        let kind = type_def.get("kind").and_then(|k| k.as_str()).unwrap_or("");
        let name = type_def
            .get("name")
            .and_then(|n| n.as_str())
            .unwrap_or("");

        match kind {
            "SCALAR" => generate_scalar(&mut output, type_def),
            "ENUM" => generate_enum(&mut output, type_def),
            "INTERFACE" => generate_interface(&mut output, type_def),
            "UNION" => generate_union(&mut output, type_def),
            "OBJECT" => generate_object(
                &mut output,
                type_def,
                &union_membership,
                &interface_fields,
            ),
            "INPUT_OBJECT" => generate_input_object(&mut output, type_def),
            _ => {
                writeln!(output, "// 未対応の型: {} (kind={})", name, kind).unwrap();
            }
        }
    }

    output
}

/// INTERFACE のフィールド情報を収集する。
fn collect_interface_fields(types: &[Value]) -> HashMap<String, Vec<(String, TypeRef)>> {
    let mut result = HashMap::new();
    for t in types {
        let kind = t.get("kind").and_then(|k| k.as_str()).unwrap_or("");
        if kind == "INTERFACE" {
            let name = t
                .get("name")
                .and_then(|n| n.as_str())
                .unwrap_or("")
                .to_string();
            let fields: Vec<(String, TypeRef)> = schema::extract_fields(t)
                .iter()
                .map(|f| {
                    let field_name = f
                        .get("name")
                        .and_then(|n| n.as_str())
                        .unwrap_or("")
                        .to_string();
                    let type_ref = schema::resolve_type_ref(
                        f.get("type").unwrap_or(&Value::Null),
                    );
                    (field_name, type_ref)
                })
                .collect();
            result.insert(name, fields);
        }
    }
    result
}

/// SCALAR 型のコード生成。
/// カスタムスカラーは型エイリアスとして出力する。
fn generate_scalar(output: &mut String, type_def: &Value) {
    let name = type_def
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let desc = type_def
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");

    let scalars = types::scalar_map();
    // 標準スカラー型（String, Int, Boolean 等）はエイリアス不要
    let standard = ["String", "Int", "Float", "Boolean", "ID"];
    if standard.contains(&name) {
        return;
    }

    // カスタムスカラーのみ型エイリアスを生成
    let rust_type = scalars.get(name).unwrap_or(&"String");
    if !desc.is_empty() {
        writeln!(output, "/// {}", desc).unwrap();
    }
    writeln!(output, "pub type {} = {};", name, rust_type).unwrap();
    writeln!(output).unwrap();
}

/// ENUM 型のコード生成。
fn generate_enum(output: &mut String, type_def: &Value) {
    let name = type_def
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let desc = type_def
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");
    let values = schema::extract_enum_values(type_def);

    if !desc.is_empty() {
        writeln!(output, "/// {}", desc).unwrap();
    }
    writeln!(
        output,
        "#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]"
    )
    .unwrap();
    writeln!(output, "pub enum {} {{", name).unwrap();

    for val in &values {
        let val_name = val
            .get("name")
            .and_then(|n| n.as_str())
            .unwrap_or("");
        let val_desc = val
            .get("description")
            .and_then(|d| d.as_str())
            .unwrap_or("");
        let is_deprecated = val
            .get("isDeprecated")
            .and_then(|d| d.as_bool())
            .unwrap_or(false);
        let deprecation_reason = val
            .get("deprecationReason")
            .and_then(|r| r.as_str())
            .unwrap_or("");

        if !val_desc.is_empty() {
            writeln!(output, "    /// {}", val_desc).unwrap();
        }
        if is_deprecated {
            if !deprecation_reason.is_empty() {
                writeln!(
                    output,
                    "    #[deprecated(note = \"{}\")]",
                    deprecation_reason.replace('"', "\\\"")
                )
                .unwrap();
            } else {
                writeln!(output, "    #[deprecated]").unwrap();
            }
        }
        // Rust の列挙子名は PascalCase にする
        let variant_name = enum_variant_name(val_name);
        writeln!(
            output,
            "    #[serde(rename = \"{}\")]",
            val_name
        )
        .unwrap();
        writeln!(output, "    {},", variant_name).unwrap();
    }

    writeln!(output, "}}").unwrap();
    writeln!(output).unwrap();

    // Display 実装
    writeln!(output, "impl fmt::Display for {} {{", name).unwrap();
    writeln!(
        output,
        "    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {{"
    )
    .unwrap();
    writeln!(output, "        match self {{").unwrap();
    for val in &values {
        let val_name = val
            .get("name")
            .and_then(|n| n.as_str())
            .unwrap_or("");
        let variant_name = enum_variant_name(val_name);
        writeln!(
            output,
            "            {}::{} => write!(f, \"{}\"),",
            name, variant_name, val_name
        )
        .unwrap();
    }
    writeln!(output, "        }}").unwrap();
    writeln!(output, "    }}").unwrap();
    writeln!(output, "}}").unwrap();
    writeln!(output).unwrap();
}

/// ENUM のバリアント名を生成する。
/// SCREAMING_SNAKE_CASE → PascalCase に変換。
fn enum_variant_name(name: &str) -> String {
    name.split('_')
        .map(|part| {
            let mut chars = part.chars();
            match chars.next() {
                None => String::new(),
                Some(first) => {
                    let mut s = first.to_uppercase().to_string();
                    s.extend(chars.map(|c| c.to_lowercase().next().unwrap_or(c)));
                    s
                }
            }
        })
        .collect()
}

/// INTERFACE 型のコード生成。
/// Rust では trait として表現する。
fn generate_interface(output: &mut String, type_def: &Value) {
    let name = type_def
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let desc = type_def
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");
    let fields = schema::extract_fields(type_def);

    if !desc.is_empty() {
        writeln!(output, "/// {}", desc).unwrap();
    }
    writeln!(output, "pub trait {} {{", name).unwrap();

    for field in &fields {
        let field_name = field
            .get("name")
            .and_then(|n| n.as_str())
            .unwrap_or("");
        let field_desc = field
            .get("description")
            .and_then(|d| d.as_str())
            .unwrap_or("");
        let type_ref = schema::resolve_type_ref(
            field.get("type").unwrap_or(&Value::Null),
        );
        let rust_type = types::resolve_rust_type(&type_ref);

        if !field_desc.is_empty() {
            writeln!(output, "    /// {}", field_desc).unwrap();
        }
        let method_name = field_name.to_snake_case();
        // 返り値が String の場合は &str を返す
        let return_type = if rust_type == "String" {
            "&str".to_string()
        } else if rust_type.starts_with("Option<") && rust_type.contains("String") {
            rust_type.replace("String", "&str")
        } else {
            format!("&{}", rust_type)
        };
        writeln!(
            output,
            "    fn {}(&self) -> {};",
            method_name, return_type
        )
        .unwrap();
    }

    writeln!(output, "}}").unwrap();
    writeln!(output).unwrap();
}

/// UNION 型のコード生成。
/// Rust では enum（タグ付きユニオン）として表現する。
fn generate_union(output: &mut String, type_def: &Value) {
    let name = type_def
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let desc = type_def
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");
    let possible_types = schema::extract_possible_types(type_def);

    if !desc.is_empty() {
        writeln!(output, "/// {}", desc).unwrap();
    }
    writeln!(
        output,
        "#[derive(Debug, Clone, Serialize, Deserialize)]"
    )
    .unwrap();
    writeln!(output, "#[serde(untagged)]").unwrap();
    writeln!(output, "pub enum {} {{", name).unwrap();

    for member in &possible_types {
        writeln!(output, "    {}(Box<{}>),", member, member).unwrap();
    }

    writeln!(output, "}}").unwrap();
    writeln!(output).unwrap();
}

/// OBJECT 型のコード生成。
/// struct + trait 実装を生成する。
fn generate_object(
    output: &mut String,
    type_def: &Value,
    _union_membership: &HashMap<String, Vec<String>>,
    interface_fields: &HashMap<String, Vec<(String, TypeRef)>>,
) {
    let name = type_def
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let desc = type_def
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");
    let fields = schema::extract_fields(type_def);
    let interfaces = schema::extract_interfaces(type_def);

    // struct 生成
    if !desc.is_empty() {
        writeln!(output, "/// {}", desc).unwrap();
    }
    writeln!(
        output,
        "#[derive(Debug, Clone, Serialize, Deserialize)]"
    )
    .unwrap();
    writeln!(output, "pub struct {} {{", name).unwrap();

    for field in &fields {
        generate_struct_field(output, field);
    }

    writeln!(output, "}}").unwrap();
    writeln!(output).unwrap();

    // trait 実装の生成
    // struct が実際に持つフィールド名を収集
    let struct_field_names: Vec<String> = fields
        .iter()
        .filter_map(|f| f.get("name").and_then(|n| n.as_str()))
        .map(|s| s.to_snake_case())
        .collect();

    for iface_name in &interfaces {
        if let Some(iface_fields) = interface_fields.get(iface_name) {
            // struct が interface の全フィールドを持つ場合のみ impl を生成
            let all_fields_present = iface_fields.iter().all(|(field_name, _)| {
                struct_field_names.contains(&field_name.to_snake_case())
            });
            if !all_fields_present {
                continue;
            }

            writeln!(output, "impl {} for {} {{", iface_name, name).unwrap();
            for (field_name, type_ref) in iface_fields {
                let rust_type = types::resolve_rust_type(type_ref);
                let method_name = field_name.to_snake_case();
                let snake_field = field_name.to_snake_case();

                let return_type = if rust_type == "String" {
                    "&str".to_string()
                } else if rust_type.starts_with("Option<") && rust_type.contains("String") {
                    rust_type.replace("String", "&str")
                } else {
                    format!("&{}", rust_type)
                };

                if rust_type == "String" {
                    writeln!(
                        output,
                        "    fn {}(&self) -> {} {{ &self.{} }}",
                        method_name, return_type, snake_field
                    )
                    .unwrap();
                } else if return_type.starts_with("Option<") && return_type.contains("&str") {
                    writeln!(
                        output,
                        "    fn {}(&self) -> {} {{ self.{}.as_deref() }}",
                        method_name, return_type, snake_field
                    )
                    .unwrap();
                } else {
                    writeln!(
                        output,
                        "    fn {}(&self) -> {} {{ &self.{} }}",
                        method_name, return_type, snake_field
                    )
                    .unwrap();
                }
            }
            writeln!(output, "}}").unwrap();
            writeln!(output).unwrap();
        }
    }
}

/// struct のフィールドを生成する。
fn generate_struct_field(output: &mut String, field: &Value) {
    let field_name = field
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let field_desc = field
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");
    let is_deprecated = field
        .get("isDeprecated")
        .and_then(|d| d.as_bool())
        .unwrap_or(false);
    let deprecation_reason = field
        .get("deprecationReason")
        .and_then(|r| r.as_str())
        .unwrap_or("");
    let type_ref = schema::resolve_type_ref(
        field.get("type").unwrap_or(&Value::Null),
    );
    let rust_type = types::resolve_rust_type(&type_ref);

    if !field_desc.is_empty() {
        writeln!(output, "    /// {}", field_desc).unwrap();
    }
    if is_deprecated {
        if !deprecation_reason.is_empty() {
            writeln!(
                output,
                "    #[deprecated(note = \"{}\")]",
                deprecation_reason.replace('"', "\\\"")
            )
            .unwrap();
        } else {
            writeln!(output, "    #[deprecated]").unwrap();
        }
    }

    let snake_name = field_name.to_snake_case();
    // Rust の予約語を回避
    let rust_field_name = escape_rust_keyword(&snake_name);

    // camelCase → snake_case の変換が発生する場合は serde rename を付ける
    if field_name != rust_field_name {
        writeln!(
            output,
            "    #[serde(rename = \"{}\")]",
            field_name
        )
        .unwrap();
    }

    writeln!(output, "    pub {}: {},", rust_field_name, rust_type).unwrap();
}

/// INPUT_OBJECT 型のコード生成。
fn generate_input_object(output: &mut String, type_def: &Value) {
    let name = type_def
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let desc = type_def
        .get("description")
        .and_then(|d| d.as_str())
        .unwrap_or("");
    let fields = schema::extract_input_fields(type_def);

    if !desc.is_empty() {
        writeln!(output, "/// {}", desc).unwrap();
    }
    writeln!(
        output,
        "#[derive(Debug, Clone, Serialize, Deserialize)]"
    )
    .unwrap();
    writeln!(output, "pub struct {} {{", name).unwrap();

    for field in &fields {
        generate_struct_field(output, field);
    }

    writeln!(output, "}}").unwrap();
    writeln!(output).unwrap();
}

/// Rust の予約語をエスケープする。
fn escape_rust_keyword(name: &str) -> String {
    let keywords = [
        "as", "break", "const", "continue", "crate", "else", "enum", "extern", "false", "fn",
        "for", "if", "impl", "in", "let", "loop", "match", "mod", "move", "mut", "pub", "ref",
        "return", "self", "Self", "static", "struct", "super", "trait", "true", "type", "unsafe",
        "use", "where", "while", "async", "await", "dyn", "abstract", "become", "box", "do",
        "final", "macro", "override", "priv", "typeof", "unsized", "virtual", "yield",
    ];
    if keywords.contains(&name) {
        format!("r#{}", name)
    } else {
        name.to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::schema;

    fn load_and_filter() -> Vec<Value> {
        let json_str = include_str!("../../elisp/test/fixtures/mini-schema.json");
        let types = schema::parse_schema(json_str).unwrap();
        schema::filter_introspection(types)
    }

    #[test]
    fn test_enum_variant_name() {
        assert_eq!(enum_variant_name("OPEN"), "Open");
        assert_eq!(enum_variant_name("CLOSED"), "Closed");
        assert_eq!(enum_variant_name("ASC"), "Asc");
        assert_eq!(enum_variant_name("DESC"), "Desc");
    }

    #[test]
    fn test_escape_rust_keyword() {
        assert_eq!(escape_rust_keyword("type"), "r#type");
        assert_eq!(escape_rust_keyword("name"), "name");
        assert_eq!(escape_rust_keyword("r#ref"), "r#ref"); // すでにエスケープ済み
    }

    #[test]
    fn test_generate_enum() {
        let types = load_and_filter();
        let issue_state = types
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("IssueState"))
            .unwrap();
        let mut output = String::new();
        generate_enum(&mut output, issue_state);
        assert!(output.contains("pub enum IssueState"));
        assert!(output.contains("Open"));
        assert!(output.contains("Closed"));
        assert!(output.contains("#[serde(rename = \"OPEN\")]"));
        assert!(output.contains("impl fmt::Display for IssueState"));
    }

    #[test]
    fn test_generate_interface() {
        let types = load_and_filter();
        let node = types
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("Node"))
            .unwrap();
        let mut output = String::new();
        generate_interface(&mut output, node);
        assert!(output.contains("pub trait Node"));
        assert!(output.contains("fn id(&self)"));
    }

    #[test]
    fn test_generate_object() {
        let types = load_and_filter();
        let union_membership = schema::build_union_membership(&types);
        let interface_fields = collect_interface_fields(&types);
        let repo = types
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("Repository"))
            .unwrap();
        let mut output = String::new();
        generate_object(&mut output, repo, &union_membership, &interface_fields);
        assert!(output.contains("pub struct Repository"));
        assert!(output.contains("pub id: String"));
        assert!(output.contains("pub name: String"));
        assert!(output.contains("#[deprecated"));
        assert!(output.contains("impl Node for Repository"));
    }

    #[test]
    fn test_generate_union() {
        let types = load_and_filter();
        let union_type = types
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("IssueOrPullRequest"))
            .unwrap();
        let mut output = String::new();
        generate_union(&mut output, union_type);
        assert!(output.contains("pub enum IssueOrPullRequest"));
        assert!(output.contains("Issue(Box<Issue>)"));
    }

    #[test]
    fn test_generate_input_object() {
        let types = load_and_filter();
        let input = types
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("CreateIssueInput"))
            .unwrap();
        let mut output = String::new();
        generate_input_object(&mut output, input);
        assert!(output.contains("pub struct CreateIssueInput"));
        assert!(output.contains("pub title: String"));
        assert!(output.contains("pub body: Option<String>"));
    }

    #[test]
    fn test_generate_all() {
        let types = load_and_filter();
        let output = generate_all(&types, "test-v1.0");
        assert!(output.contains("スキーマバージョン: test-v1.0"));
        assert!(output.contains("pub enum IssueState"));
        assert!(output.contains("pub trait Node"));
        assert!(output.contains("pub enum IssueOrPullRequest"));
        assert!(output.contains("pub struct Repository"));
        assert!(output.contains("pub struct Issue"));
        assert!(output.contains("pub struct CreateIssueInput"));
    }
}
