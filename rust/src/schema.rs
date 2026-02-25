// schema.rs --- GraphQL スキーマの JSON パースと型解析

use serde_json::Value;
use std::collections::HashMap;

use crate::types::TypeRef;

/// スキーマ JSON 文字列をパースして型定義の配列を返す。
/// schema.json のトップレベル構造は以下のいずれか:
///   {"data": {"__schema": {"types": [...]}}}
///   {"__schema": {"types": [...]}}
///   {"types": [...]}（octokit 形式）
pub fn parse_schema(json_str: &str) -> Result<Vec<Value>, String> {
    let parsed: Value =
        serde_json::from_str(json_str).map_err(|e| format!("JSON パースエラー: {}", e))?;

    // 複数のスキーマ形式に対応
    let types = parsed
        .pointer("/data/__schema/types")
        .or_else(|| parsed.pointer("/__schema/types"))
        .or_else(|| parsed.pointer("/types"))
        .ok_or_else(|| "スキーマから型定義が見つかりません".to_string())?;

    types
        .as_array()
        .cloned()
        .ok_or_else(|| "types が配列ではありません".to_string())
}

/// GraphQL イントロスペクション内部型（__ プレフィックス）を除外する。
pub fn filter_introspection(types: Vec<Value>) -> Vec<Value> {
    types
        .into_iter()
        .filter(|t| {
            let name = t.get("name").and_then(|n| n.as_str()).unwrap_or("");
            !name.starts_with("__")
        })
        .collect()
}

/// 型を kind ごとに分類する。
pub fn classify_types(types: &[Value]) -> HashMap<String, Vec<&Value>> {
    let mut result: HashMap<String, Vec<&Value>> = HashMap::new();
    for t in types {
        if let Some(kind) = t.get("kind").and_then(|k| k.as_str()) {
            result.entry(kind.to_string()).or_default().push(t);
        }
    }
    result
}

/// 型参照オブジェクトを再帰的に解決して TypeRef を返す。
pub fn resolve_type_ref(type_obj: &Value) -> TypeRef {
    resolve_type_ref_inner(type_obj, true, false, true)
}

/// 型参照を再帰的に解決する内部関数。
/// nullable はリスト全体（または非リストのフィールド自体）の null 許容性を表す。
fn resolve_type_ref_inner(
    type_obj: &Value,
    nullable: bool,
    list: bool,
    list_nullable: bool,
) -> TypeRef {
    let kind = type_obj
        .get("kind")
        .and_then(|k| k.as_str())
        .unwrap_or("");
    let name = type_obj
        .get("name")
        .and_then(|n| n.as_str())
        .unwrap_or("");
    let of_type = type_obj.get("ofType");

    match kind {
        "NON_NULL" => {
            if let Some(inner) = of_type {
                if list {
                    // リスト内の要素が NON_NULL → リスト全体の nullable は変えない
                    resolve_type_ref_inner(inner, nullable, list, list_nullable)
                } else {
                    // トップレベルの NON_NULL → nullable を false に
                    resolve_type_ref_inner(inner, false, list, false)
                }
            } else {
                // ofType がない場合のフォールバック
                TypeRef {
                    name: name.to_string(),
                    kind: kind.to_string(),
                    nullable,
                    list,
                    list_nullable: if list { list_nullable } else { true },
                }
            }
        }
        "LIST" => {
            if let Some(inner) = of_type {
                // LIST に入る → 現在の nullable がリスト自体の nullable になる
                resolve_type_ref_inner(inner, nullable, true, nullable)
            } else {
                TypeRef {
                    name: name.to_string(),
                    kind: kind.to_string(),
                    nullable,
                    list: true,
                    list_nullable: nullable,
                }
            }
        }
        _ => {
            // 基底型に到達
            TypeRef {
                name: name.to_string(),
                kind: kind.to_string(),
                nullable,
                list,
                list_nullable: if list { list_nullable } else { true },
            }
        }
    }
}

/// 型定義からフィールド一覧を抽出する（OBJECT/INTERFACE 用）。
pub fn extract_fields(type_def: &Value) -> Vec<&Value> {
    type_def
        .get("fields")
        .and_then(|f| f.as_array())
        .map(|arr| arr.iter().collect())
        .unwrap_or_default()
}

/// INPUT_OBJECT 型定義から inputFields を抽出する。
pub fn extract_input_fields(type_def: &Value) -> Vec<&Value> {
    type_def
        .get("inputFields")
        .and_then(|f| f.as_array())
        .map(|arr| arr.iter().collect())
        .unwrap_or_default()
}

/// OBJECT 型定義が実装するインターフェース名のリストを返す。
pub fn extract_interfaces(type_def: &Value) -> Vec<String> {
    type_def
        .get("interfaces")
        .and_then(|i| i.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|iface| iface.get("name").and_then(|n| n.as_str()))
                .map(String::from)
                .collect()
        })
        .unwrap_or_default()
}

/// ENUM 型定義から enumValues を抽出する。
pub fn extract_enum_values(type_def: &Value) -> Vec<&Value> {
    type_def
        .get("enumValues")
        .and_then(|v| v.as_array())
        .map(|arr| arr.iter().collect())
        .unwrap_or_default()
}

/// UNION/INTERFACE 型定義から possibleTypes の名前リストを返す。
pub fn extract_possible_types(type_def: &Value) -> Vec<String> {
    type_def
        .get("possibleTypes")
        .and_then(|p| p.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|pt| pt.get("name").and_then(|n| n.as_str()))
                .map(String::from)
                .collect()
        })
        .unwrap_or_default()
}

/// UNION メンバーシップマップを構築する。
/// 各 OBJECT 型がどの UNION に属するかの逆引きマップ。
pub fn build_union_membership(types: &[Value]) -> HashMap<String, Vec<String>> {
    let mut membership: HashMap<String, Vec<String>> = HashMap::new();
    for t in types {
        let kind = t.get("kind").and_then(|k| k.as_str()).unwrap_or("");
        if kind == "UNION" {
            let union_name = t
                .get("name")
                .and_then(|n| n.as_str())
                .unwrap_or("")
                .to_string();
            for member_name in extract_possible_types(t) {
                membership
                    .entry(member_name)
                    .or_default()
                    .push(union_name.clone());
            }
        }
    }
    membership
}

/// 型をトポロジカルソートする。
/// SCALAR → ENUM → INTERFACE → UNION → OBJECT → INPUT_OBJECT の順で返す。
pub fn topological_sort(types: Vec<Value>) -> Vec<Value> {
    let classified = classify_types(&types);
    let order = [
        "SCALAR",
        "ENUM",
        "INTERFACE",
        "UNION",
        "OBJECT",
        "INPUT_OBJECT",
    ];

    let mut result = Vec::new();
    for kind in &order {
        if let Some(items) = classified.get(*kind) {
            for item in items {
                result.push((*item).clone());
            }
        }
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;

    fn load_mini_schema() -> Vec<Value> {
        let json_str = include_str!("../../elisp/test/fixtures/mini-schema.json");
        parse_schema(json_str).unwrap()
    }

    #[test]
    fn test_parse_schema() {
        let types = load_mini_schema();
        assert!(types.len() > 0);
    }

    #[test]
    fn test_filter_introspection() {
        let types = load_mini_schema();
        let filtered = filter_introspection(types.clone());
        // __Schema と __Type が除外されるはず
        assert!(filtered.len() < types.len());
        for t in &filtered {
            let name = t.get("name").and_then(|n| n.as_str()).unwrap_or("");
            assert!(!name.starts_with("__"));
        }
    }

    #[test]
    fn test_classify_types() {
        let types = load_mini_schema();
        let filtered = filter_introspection(types);
        let classified = classify_types(&filtered);
        assert!(classified.contains_key("SCALAR"));
        assert!(classified.contains_key("ENUM"));
        assert!(classified.contains_key("INTERFACE"));
        assert!(classified.contains_key("UNION"));
        assert!(classified.contains_key("OBJECT"));
        assert!(classified.contains_key("INPUT_OBJECT"));
    }

    #[test]
    fn test_resolve_non_null_scalar() {
        // NON_NULL > SCALAR(ID)
        let type_obj: Value = serde_json::from_str(
            r#"{"kind": "NON_NULL", "name": null, "ofType": {"kind": "SCALAR", "name": "ID", "ofType": null}}"#,
        ).unwrap();
        let tr = resolve_type_ref(&type_obj);
        assert_eq!(tr.name, "ID");
        assert_eq!(tr.kind, "SCALAR");
        assert!(!tr.nullable);
        assert!(!tr.list);
    }

    #[test]
    fn test_resolve_nullable_scalar() {
        // SCALAR(String) — nullable
        let type_obj: Value =
            serde_json::from_str(r#"{"kind": "SCALAR", "name": "String", "ofType": null}"#)
                .unwrap();
        let tr = resolve_type_ref(&type_obj);
        assert_eq!(tr.name, "String");
        assert!(tr.nullable);
        assert!(!tr.list);
    }

    #[test]
    fn test_resolve_list_non_null() {
        // LIST > NON_NULL > OBJECT(User)
        let type_obj: Value = serde_json::from_str(
            r#"{"kind": "LIST", "name": null, "ofType": {"kind": "NON_NULL", "name": null, "ofType": {"kind": "OBJECT", "name": "User", "ofType": null}}}"#,
        ).unwrap();
        let tr = resolve_type_ref(&type_obj);
        assert_eq!(tr.name, "User");
        assert_eq!(tr.kind, "OBJECT");
        assert!(tr.list);
        assert!(tr.list_nullable); // LIST 自体は nullable
    }

    #[test]
    fn test_resolve_non_null_list_non_null() {
        // NON_NULL > LIST > NON_NULL > SCALAR(String)
        let type_obj: Value = serde_json::from_str(
            r#"{"kind": "NON_NULL", "name": null, "ofType": {"kind": "LIST", "name": null, "ofType": {"kind": "NON_NULL", "name": null, "ofType": {"kind": "SCALAR", "name": "String", "ofType": null}}}}"#,
        ).unwrap();
        let tr = resolve_type_ref(&type_obj);
        assert_eq!(tr.name, "String");
        assert!(tr.list);
        assert!(!tr.list_nullable); // NON_NULL > LIST なのでリスト自体は non-null
    }

    #[test]
    fn test_extract_interfaces() {
        let types = load_mini_schema();
        let filtered = filter_introspection(types);
        // Issue は Node と Labelable を実装
        let issue = filtered
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("Issue"))
            .unwrap();
        let interfaces = extract_interfaces(issue);
        assert!(interfaces.contains(&"Node".to_string()));
        assert!(interfaces.contains(&"Labelable".to_string()));
    }

    #[test]
    fn test_extract_enum_values() {
        let types = load_mini_schema();
        let filtered = filter_introspection(types);
        let issue_state = filtered
            .iter()
            .find(|t| t.get("name").and_then(|n| n.as_str()) == Some("IssueState"))
            .unwrap();
        let values = extract_enum_values(issue_state);
        assert_eq!(values.len(), 2);
    }

    #[test]
    fn test_union_membership() {
        let types = load_mini_schema();
        let filtered = filter_introspection(types);
        let membership = build_union_membership(&filtered);
        // Issue は IssueOrPullRequest の member
        assert!(membership.contains_key("Issue"));
        assert!(membership["Issue"].contains(&"IssueOrPullRequest".to_string()));
    }

    #[test]
    fn test_topological_sort() {
        let types = load_mini_schema();
        let filtered = filter_introspection(types);
        let sorted = topological_sort(filtered);

        // SCALAR が OBJECT より前に来ることを確認
        let first_scalar = sorted
            .iter()
            .position(|t| t.get("kind").and_then(|k| k.as_str()) == Some("SCALAR"))
            .unwrap();
        let first_object = sorted
            .iter()
            .position(|t| t.get("kind").and_then(|k| k.as_str()) == Some("OBJECT"))
            .unwrap();
        assert!(first_scalar < first_object);
    }
}
