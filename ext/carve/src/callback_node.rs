//! The document that carries one extension node to a host callback. The tree reader refuses a
//! reference without its target, so the document holds a stand-in for each target outside the node.
use ::carve::api::ast::{self, Node, SlotMut};
use ::carve::api::{self, ExtensionDeclaration, Tree, TreeReadOptions};
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};

/// The extension declarations of one document by name.
pub(super) type Declarations = BTreeMap<String, ExtensionDeclaration>;

pub(super) fn declarations(document: &ast::Document) -> Declarations {
    let rows = document.extensions.iter().flatten();
    rows.map(|row| (row.name.clone(), row.clone())).collect()
}

#[derive(Default)]
struct References {
    /// The names of the extension nodes and the keys of their data.
    extensions: BTreeSet<String>,
    resources: BTreeSet<String>,
    headers: BTreeSet<String>,
    own_headers: BTreeSet<String>,
}

impl References {
    fn collect(&mut self, node: &mut Node) {
        match node {
            Node::BlockExtension(item) => {
                self.extensions.insert(item.name.to_string());
                self.resources
                    .extend(item.resource_ids.iter().flatten().cloned());
                self.collect_payload(item.payload.as_deref());
            }
            Node::InlineExtension(item) => {
                self.extensions.insert(item.name.to_string());
                self.resources
                    .extend(item.resource_ids.iter().flatten().cloned());
                self.collect_payload(item.payload.as_deref());
            }
            Node::Image(item) => {
                self.resources
                    .extend(item.resource_id.iter().map(ToString::to_string));
            }
            Node::TableCell(item) => {
                self.headers
                    .extend(item.header_ids.iter().flatten().cloned());
                if item.header {
                    self.own_headers
                        .extend(item.attrs.as_ref().and_then(|attrs| attrs.id.clone()));
                }
            }
            _ => {}
        }
        self.collect_data(node.data());
        node.for_each_slot_mut(&mut |slot| match slot {
            SlotMut::List(children) => children
                .as_mut_slice()
                .iter_mut()
                .for_each(|child| self.collect(child)),
            SlotMut::One(child) => self.collect(child),
            SlotMut::Json(value, _) => self.collect_json(value),
            SlotMut::Metadata(metadata) => {
                if let Ok(value) = serde_json::to_value(metadata) {
                    self.collect_json(&value);
                }
            }
            SlotMut::Locator(locator) => locator
                .children
                .as_mut_slice()
                .iter_mut()
                .for_each(|child| self.collect(child)),
            _ => {}
        });
    }

    fn collect_data(&mut self, data: Option<&Value>) {
        let keys = data.and_then(Value::as_object).into_iter().flatten();
        self.extensions.extend(keys.map(|(key, _)| key.clone()));
    }

    fn collect_payload(&mut self, payload: Option<&[ast::ExtensionPayload]>) {
        for part in payload.into_iter().flatten() {
            self.collect_json(&part.value);
        }
    }

    fn collect_json(&mut self, value: &Value) {
        let strings = |value: &Value| -> Vec<String> {
            let items = value.as_array().into_iter().flatten();
            items
                .filter_map(Value::as_str)
                .map(str::to_string)
                .collect()
        };
        match value {
            Value::Array(items) => items.iter().for_each(|item| self.collect_json(item)),
            Value::Object(map) => {
                self.resources
                    .extend(value["resourceId"].as_str().map(str::to_string));
                self.resources.extend(strings(&value["resourceIds"]));
                self.headers.extend(strings(&value["headerIds"]));
                self.collect_data(map.get("data"));
                let kind = value["type"].as_str().unwrap_or_default();
                if matches!(kind, "block_extension" | "inline_extension") {
                    self.extensions
                        .extend(value["name"].as_str().map(str::to_string));
                }
                if kind == "table_cell" && value["header"] == true {
                    self.own_headers
                        .extend(value["attrs"]["id"].as_str().map(str::to_string));
                }
                // The reader takes these two as they are.
                map.iter()
                    .filter(|(key, _)| !matches!(key.as_str(), "data" | "props"))
                    .for_each(|(_, item)| self.collect_json(item));
            }
            _ => {}
        }
    }
}

fn header_table(ids: &[&String]) -> Node {
    let mut head = ast::TableHead::default();
    for id in ids {
        let mut text = ast::Text::default();
        text.value = "header".into();
        let mut paragraph = ast::CellParagraph::default();
        paragraph.children.push(Node::Text(Box::new(text)));
        let mut attrs = ast::Attrs::default();
        attrs.id = Some((*id).clone());
        let mut cell = ast::TableCell::default();
        cell.header = true;
        cell.attrs = Some(Box::new(attrs));
        cell.children.push(Node::CellParagraph(Box::new(paragraph)));
        // One row for each cell: the layout of a row costs more than its width.
        let mut row = ast::TableRow::default();
        row.children.push(Node::TableCell(Box::new(cell)));
        head.children.push(Node::TableRow(Box::new(row)));
    }
    let mut table = ast::Table::default();
    table.children.push(Node::TableHead(Box::new(head)));
    Node::Table(Box::new(table))
}

/// The JSON of the document, with the `known` declarations that the node uses. `node` is its first child, in a paragraph when it is `inline`.
pub(super) fn document_json(
    node: &Node,
    inline: bool,
    known: &Declarations,
    own: &ExtensionDeclaration,
) -> Result<String, api::Error> {
    let mut node = node.clone();
    let mut references = References::default();
    references.collect(&mut node);
    let used = references.extensions.iter();
    let mut declarations: Vec<_> = used.filter_map(|name| known.get(name)).cloned().collect();
    let is_own = |row: &ExtensionDeclaration| row.name == own.name && row.version == own.version;
    if !declarations.iter().any(is_own) {
        declarations.push(own.clone());
    }
    let mut document = ast::Document::default();
    document.ast_version = "3.0".into();
    document.extensions = Some(declarations.clone());
    if !references.resources.is_empty() {
        let digest = format!("sha256:{}", "0".repeat(64));
        let resource = |id| ast::Resource::new(id, "application/octet-stream", &digest);
        document.resources = Some(references.resources.into_iter().map(resource).collect());
    }
    if inline {
        let mut paragraph = ast::Paragraph::default();
        paragraph.children.push(node);
        node = Node::Paragraph(Box::new(paragraph));
    }
    document.children.push(node);
    let outside: Vec<_> = references
        .headers
        .difference(&references.own_headers)
        .collect();
    if !outside.is_empty() {
        document.children.push(header_table(&outside));
    }
    let mut options = TreeReadOptions::default();
    options.extensions = &declarations;
    Ok(api::encode_tree(&Tree::try_from_document(
        &document, &options,
    )?))
}
