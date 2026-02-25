// types.rs --- GraphQL スカラー型から Rust 型へのマッピング

use std::collections::HashMap;

/// GraphQL 型参照を解決した結果を保持する構造体。
/// NON_NULL/LIST のネストを再帰的に解決した後の情報。
#[derive(Debug, Clone, PartialEq)]
pub struct TypeRef {
    /// 基底型の名前（例: "String", "Issue"）
    pub name: String,
    /// 基底型の kind（例: "SCALAR", "OBJECT"）
    pub kind: String,
    /// トップレベルが nullable かどうか
    pub nullable: bool,
    /// リスト型かどうか
    pub list: bool,
    /// リスト自体が nullable かどうか（list=false の場合は true）
    pub list_nullable: bool,
}

/// GraphQL スカラー型から Rust 型名へのマッピングを返す。
pub fn scalar_map() -> HashMap<&'static str, &'static str> {
    let mut m = HashMap::new();
    m.insert("String", "String");
    m.insert("Int", "i32");
    m.insert("Float", "f64");
    m.insert("Boolean", "bool");
    m.insert("ID", "String");
    m.insert("URI", "String");
    m.insert("DateTime", "String");
    m.insert("HTML", "String");
    m.insert("GitObjectID", "String");
    m.insert("GitSSHRemote", "String");
    m.insert("GitTimestamp", "String");
    m.insert("Base64String", "String");
    m.insert("PreciseDateTime", "String");
    m.insert("Date", "String");
    m.insert("X509Certificate", "String");
    m.insert("BigInt", "i64");
    m
}

/// TypeRef から Rust の型文字列を生成する。
/// 例: "Option<String>", "Vec<Issue>", "Option<Vec<String>>" など。
pub fn resolve_rust_type(type_ref: &TypeRef) -> String {
    let scalars = scalar_map();
    let base = match type_ref.kind.as_str() {
        "SCALAR" => scalars
            .get(type_ref.name.as_str())
            .unwrap_or(&"String")
            .to_string(),
        "ENUM" => type_ref.name.clone(),
        _ => type_ref.name.clone(),
    };

    if type_ref.list {
        let inner = format!("Vec<{}>", base);
        if type_ref.list_nullable {
            format!("Option<{}>", inner)
        } else {
            inner
        }
    } else if type_ref.nullable {
        format!("Option<{}>", base)
    } else {
        base
    }
}

/// TypeRef に応じた Rust のデフォルト値文字列を返す。
#[allow(dead_code)]
pub fn default_value(type_ref: &TypeRef) -> &'static str {
    if type_ref.nullable || type_ref.list {
        "None"
    } else {
        let scalars = scalar_map();
        match type_ref.kind.as_str() {
            "SCALAR" => {
                let rust_type = scalars.get(type_ref.name.as_str()).unwrap_or(&"String");
                match *rust_type {
                    "String" => "String::new()",
                    "i32" | "i64" => "0",
                    "f64" => "0.0",
                    "bool" => "false",
                    _ => "String::new()",
                }
            }
            _ => "Default::default()",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_scalar_map_contains_basic_types() {
        let m = scalar_map();
        assert_eq!(m.get("String"), Some(&"String"));
        assert_eq!(m.get("Int"), Some(&"i32"));
        assert_eq!(m.get("Float"), Some(&"f64"));
        assert_eq!(m.get("Boolean"), Some(&"bool"));
        assert_eq!(m.get("ID"), Some(&"String"));
    }

    #[test]
    fn test_resolve_simple_scalar() {
        let tr = TypeRef {
            name: "String".into(),
            kind: "SCALAR".into(),
            nullable: false,
            list: false,
            list_nullable: true,
        };
        assert_eq!(resolve_rust_type(&tr), "String");
    }

    #[test]
    fn test_resolve_nullable_scalar() {
        let tr = TypeRef {
            name: "String".into(),
            kind: "SCALAR".into(),
            nullable: true,
            list: false,
            list_nullable: true,
        };
        assert_eq!(resolve_rust_type(&tr), "Option<String>");
    }

    #[test]
    fn test_resolve_list_type() {
        let tr = TypeRef {
            name: "User".into(),
            kind: "OBJECT".into(),
            nullable: false,
            list: true,
            list_nullable: false,
        };
        assert_eq!(resolve_rust_type(&tr), "Vec<User>");
    }

    #[test]
    fn test_resolve_nullable_list_type() {
        let tr = TypeRef {
            name: "User".into(),
            kind: "OBJECT".into(),
            nullable: true,
            list: true,
            list_nullable: true,
        };
        assert_eq!(resolve_rust_type(&tr), "Option<Vec<User>>");
    }

    #[test]
    fn test_resolve_enum_type() {
        let tr = TypeRef {
            name: "IssueState".into(),
            kind: "ENUM".into(),
            nullable: false,
            list: false,
            list_nullable: true,
        };
        assert_eq!(resolve_rust_type(&tr), "IssueState");
    }
}
