//! Ruby callbacks for the native Carve 0.2 extension host.
use ::carve::api::{
    self, Channel, DocumentTransform, Extension, ExtensionDeclaration, Output, RenderContext,
    Renderer, StandardExtension, Tree, TreeReadOptions,
};
use magnus::{
    prelude::*,
    value::{BoxValue, Opaque},
    Error, RArray, Ruby, Value,
};
use serde_json::Value as Json;
use std::collections::{BTreeMap, BTreeSet};
use std::sync::{Arc, Mutex};

fn host_error(message: impl ToString) -> api::Error {
    api::Error::option("host", message.to_string())
}

fn json_module(ruby: &Ruby) -> Result<Value, Error> {
    ruby.eval("JSON")
}

fn json_to_ruby(ruby: &Ruby, value: &Json) -> Result<Value, Error> {
    json_module(ruby)?.funcall("parse", (value.to_string(),))
}

fn ruby_to_json(ruby: &Ruby, value: Value) -> Result<Json, Error> {
    let text: String = json_module(ruby)?.funcall("generate", (value,))?;
    serde_json::from_str(&text).map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))
}

struct RubyRenderer {
    callback: Opaque<Value>,
    declaration: ExtensionDeclaration,
    context: Arc<Mutex<CallbackContext>>,
}

#[derive(Default)]
struct CallbackContext {
    snapshots: Vec<CallbackMetadata>,
}

struct CallbackMetadata {
    declarations: BTreeMap<(String, String), ExtensionDeclaration>,
    resources: BTreeMap<String, api::ast::Resource>,
}

impl CallbackMetadata {
    fn new(document: &api::ast::Document) -> Self {
        Self {
            declarations: document
                .extensions
                .iter()
                .flatten()
                .map(|item| ((item.name.clone(), item.version.clone()), item.clone()))
                .collect(),
            resources: document
                .resources
                .iter()
                .flatten()
                .map(|item| (item.id.clone(), item.clone()))
                .collect(),
        }
    }
}

#[derive(Default)]
struct NodeRefs {
    extensions: BTreeSet<(String, String)>,
    resources: BTreeSet<String>,
    headers: BTreeSet<String>,
    local_headers: BTreeSet<String>,
}

impl NodeRefs {
    fn collect(&mut self, node: &mut api::ast::Node) {
        use api::ast::{Node, SlotMut};
        match node {
            Node::BlockExtension(item) => {
                self.extensions
                    .insert((item.name.to_string(), item.version.to_string()));
                self.resources
                    .extend(item.resource_ids.iter().flatten().cloned());
            }
            Node::InlineExtension(item) => {
                self.extensions.insert((
                    item.name.to_string(),
                    item.version.as_deref().unwrap_or("1").to_string(),
                ));
                self.resources
                    .extend(item.resource_ids.iter().flatten().cloned());
            }
            Node::Image(item) => {
                self.resources
                    .extend(item.resource_id.iter().map(ToString::to_string));
            }
            Node::TableCell(item) => {
                self.headers
                    .extend(item.header_ids.iter().flatten().cloned());
                if item.header {
                    self.local_headers
                        .extend(item.attrs.as_ref().and_then(|attrs| attrs.id.clone()));
                }
            }
            _ => {}
        }
        node.for_each_slot_mut(&mut |slot| match slot {
            SlotMut::List(children) => {
                for child in children.as_mut_slice() {
                    self.collect(child);
                }
            }
            SlotMut::One(child) => self.collect(child),
            SlotMut::Json(value, _) => self.collect_json(value),
            SlotMut::Metadata(meta) => {
                if let Ok(value) = serde_json::to_value(meta) {
                    self.collect_json(&value);
                }
            }
            SlotMut::Locator(locator) => {
                for child in locator.children.as_mut_slice() {
                    self.collect(child);
                }
            }
            _ => {}
        });
    }

    fn collect_json(&mut self, value: &Json) {
        match value {
            Json::Array(items) => items.iter().for_each(|item| self.collect_json(item)),
            Json::Object(map) => {
                if matches!(
                    map.get("type").and_then(Json::as_str),
                    Some("block_extension" | "inline_extension")
                ) {
                    if let (Some(name), Some(version)) = (
                        map.get("name").and_then(Json::as_str),
                        map.get("version").and_then(Json::as_str),
                    ) {
                        self.extensions.insert((name.into(), version.into()));
                    }
                }
                if let Some(id) = map.get("resourceId").and_then(Json::as_str) {
                    self.resources.insert(id.into());
                }
                self.resources.extend(
                    map.get("resourceIds")
                        .and_then(Json::as_array)
                        .into_iter()
                        .flatten()
                        .filter_map(Json::as_str)
                        .map(str::to_string),
                );
                self.headers.extend(
                    map.get("headerIds")
                        .and_then(Json::as_array)
                        .into_iter()
                        .flatten()
                        .filter_map(Json::as_str)
                        .map(str::to_string),
                );
                if map.get("type").and_then(Json::as_str) == Some("table_cell")
                    && map.get("header").and_then(Json::as_bool) == Some(true)
                {
                    if let Some(id) = map
                        .get("attrs")
                        .and_then(|attrs| attrs.get("id"))
                        .and_then(Json::as_str)
                    {
                        self.local_headers.insert(id.into());
                    }
                }
                map.values().for_each(|item| self.collect_json(item));
            }
            _ => {}
        }
    }
}

impl CallbackContext {
    fn node_json(
        &self,
        node: &api::ast::Node,
        fallback: &ExtensionDeclaration,
    ) -> Result<Json, api::Error> {
        let mut last_error = None;
        for metadata in self.snapshots.iter().rev() {
            match renderer_node_json(node, fallback, metadata) {
                Ok(value) => return Ok(value),
                Err(error) => last_error = Some(error),
            }
        }
        Err(last_error.unwrap_or_else(|| host_error("no callback metadata")))
    }
}
fn renderer_node_json(
    node: &api::ast::Node,
    fallback: &ExtensionDeclaration,
    metadata: &CallbackMetadata,
) -> Result<Json, api::Error> {
    let mut document = api::ast::Document::default();
    document.ast_version = "3.0".into();
    let mut owned = node.clone();
    let mut refs = NodeRefs::default();
    refs.collect(&mut owned);
    refs.extensions
        .insert((fallback.name.clone(), fallback.version.clone()));
    let declarations: Vec<_> = refs
        .extensions
        .iter()
        .map(|key| {
            metadata.declarations.get(key).cloned().unwrap_or_else(|| {
                if key == &(fallback.name.clone(), fallback.version.clone()) {
                    fallback.clone()
                } else {
                    ExtensionDeclaration::new(&key.0, &key.1)
                }
            })
        })
        .collect();
    document.extensions = Some(declarations.clone());
    document.resources = Some(
        refs.resources
            .iter()
            .filter_map(|id| metadata.resources.get(id).cloned())
            .collect(),
    );
    let inline = matches!(node, api::ast::Node::InlineExtension(_));
    if inline {
        let mut paragraph = api::ast::Paragraph::default();
        paragraph.children.push(owned);
        document
            .children
            .push(api::ast::Node::Paragraph(Box::new(paragraph)));
    } else {
        document.children.push(owned);
    }
    add_external_headers(&mut document, &refs);
    let mut read = TreeReadOptions::default();
    read.extensions = &declarations;
    let tree = Tree::try_from_document(&document, &read)?;
    let encoded: Json = serde_json::from_str(&api::encode_tree(&tree)).map_err(host_error)?;
    let child = encoded["children"]
        .get(0)
        .ok_or_else(|| host_error("missing renderer node"))?;
    let value = if inline {
        child["children"]
            .get(0)
            .ok_or_else(|| host_error("missing inline renderer node"))?
    } else {
        child
    };
    Ok(value.clone())
}

fn add_external_headers(document: &mut api::ast::Document, refs: &NodeRefs) {
    let missing: Vec<_> = refs.headers.difference(&refs.local_headers).collect();
    if missing.is_empty() {
        return;
    }
    let mut row = api::ast::TableRow::default();
    for id in missing {
        let mut cell = api::ast::TableCell::default();
        cell.header = true;
        let mut attrs = api::ast::Attrs::default();
        attrs.id = Some(id.clone());
        cell.attrs = Some(Box::new(attrs));
        let mut paragraph = api::ast::CellParagraph::default();
        let mut text = api::ast::Text::default();
        text.value = "header".into();
        paragraph
            .children
            .push(api::ast::Node::Text(Box::new(text)));
        cell.children
            .push(api::ast::Node::CellParagraph(Box::new(paragraph)));
        row.children.push(api::ast::Node::TableCell(Box::new(cell)));
    }
    let mut head = api::ast::TableHead::default();
    head.children.push(api::ast::Node::TableRow(Box::new(row)));
    let mut table = api::ast::Table::default();
    table
        .children
        .push(api::ast::Node::TableHead(Box::new(head)));
    document
        .children
        .push(api::ast::Node::Table(Box::new(table)));
}

impl Renderer for RubyRenderer {
    fn render(&self, node: &api::ast::Node, _cx: &RenderContext<'_>) -> Result<Output, api::Error> {
        let ruby = unsafe { Ruby::get_unchecked() };
        let callback = ruby.get_inner(self.callback);
        let context = self.context.lock().map_err(host_error)?;
        let value = context.node_json(node, &self.declaration)?;
        drop(context);
        let arg = json_to_ruby(&ruby, &value).map_err(host_error)?;
        let html: String = callback.funcall("call", (arg,)).map_err(host_error)?;
        Ok(Output::raw(html))
    }
}

struct RubyTransform {
    callback: Opaque<Value>,
    context: Arc<Mutex<CallbackContext>>,
}
impl DocumentTransform for RubyTransform {
    fn transform(&self, view: Tree) -> Result<Tree, api::Error> {
        let ruby = unsafe { Ruby::get_unchecked() };
        let callback = ruby.get_inner(self.callback);
        let value: Json = serde_json::from_str(&api::encode_tree(&view)).map_err(host_error)?;
        let arg = json_to_ruby(&ruby, &value).map_err(host_error)?;
        let result: Value = callback.funcall("call", (arg,)).map_err(host_error)?;
        let next = ruby_to_json(&ruby, result).map_err(host_error)?;
        let tree = api::decode_tree(&next.to_string(), &TreeReadOptions::default())?;
        let mut context = self.context.lock().map_err(host_error)?;
        context
            .snapshots
            .push(CallbackMetadata::new(tree.document()));
        Ok(tree)
    }
}

fn register(
    host: &mut api::Carve,
    declaration: ExtensionDeclaration,
    renderers: Vec<(Channel, RubyRenderer)>,
    transform: Option<RubyTransform>,
) -> Result<(), Error> {
    let ruby = unsafe { Ruby::get_unchecked() };
    let mut extension = Extension::new(declaration).with_trusted_raw(true);
    for (channel, renderer) in renderers {
        extension = extension.with_renderer(channel, renderer);
    }
    if let Some(transform) = transform {
        extension = extension.with_transform(transform);
    }
    host.register_extension(extension)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))
}

struct HostCallbacks {
    renderer_names: Vec<String>,
    roots: Vec<BoxValue<Value>>,
    transform_count: usize,
    declared: BTreeMap<(String, String), ExtensionDeclaration>,
    context: Arc<Mutex<CallbackContext>>,
}

impl HostCallbacks {
    fn new(
        tree_json: Option<&str>,
        renderer_names: RArray,
        renderer_callbacks: RArray,
        transform_callbacks: RArray,
    ) -> Result<Self, Error> {
        let renderer_names = renderer_names.to_vec()?;
        let renderers: Vec<Value> = (0..renderer_callbacks.len())
            .map(|i| renderer_callbacks.entry(i as isize))
            .collect::<Result<_, _>>()?;
        let transforms: Vec<Value> = (0..transform_callbacks.len())
            .map(|i| transform_callbacks.entry(i as isize))
            .collect::<Result<_, _>>()?;
        let transform_count = transforms.len();
        let roots = renderers
            .into_iter()
            .chain(transforms)
            .map(BoxValue::new)
            .collect();
        let tree = tree_json.and_then(|text| serde_json::from_str::<Json>(text).ok());
        let document = tree
            .as_ref()
            .and_then(|value| value.get("document"))
            .or(tree.as_ref());
        let declared: BTreeMap<(String, String), ExtensionDeclaration> = tree
            .as_ref()
            .and_then(|value| value.get("extensions"))
            .or_else(|| document.and_then(|value| value.get("extensions")))
            .cloned()
            .and_then(|value| serde_json::from_value::<Vec<ExtensionDeclaration>>(value).ok())
            .unwrap_or_default()
            .into_iter()
            .map(|item| ((item.name.clone(), item.version.clone()), item))
            .collect();
        let resources = document
            .as_ref()
            .and_then(|value| value.get("resources").cloned())
            .and_then(|value| serde_json::from_value::<Vec<api::ast::Resource>>(value).ok());
        let context = Arc::new(Mutex::new(CallbackContext {
            snapshots: vec![CallbackMetadata {
                declarations: declared.clone(),
                resources: resources
                    .unwrap_or_default()
                    .into_iter()
                    .map(|item| (item.id.clone(), item))
                    .collect(),
            }],
        }));
        Ok(Self {
            renderer_names,
            roots,
            transform_count,
            declared,
            context,
        })
    }

    fn declaration(&self, name: &str, version: &str) -> ExtensionDeclaration {
        self.declared
            .get(&(name.to_string(), version.to_string()))
            .cloned()
            .unwrap_or_else(|| ExtensionDeclaration::new(name, version))
    }

    fn register_renderers(&self, host: &mut api::Carve, ruby: &Ruby) -> Result<(), Error> {
        let mut grouped: BTreeMap<(String, String), Vec<(Channel, RubyRenderer)>> = BTreeMap::new();
        for (i, descriptor) in self.renderer_names.iter().enumerate() {
            let (name_version, channel) = descriptor.rsplit_once('\u{1f}').ok_or_else(|| {
                Error::new(ruby.exception_arg_error(), "invalid renderer descriptor")
            })?;
            let (name, version) = name_version.rsplit_once('\u{1f}').ok_or_else(|| {
                Error::new(ruby.exception_arg_error(), "invalid renderer descriptor")
            })?;
            let selected = match channel {
                "interactive" => Channel::Interactive,
                "static" => Channel::BuildTime,
                _ => {
                    return Err(Error::new(
                        ruby.exception_arg_error(),
                        "invalid renderer channel",
                    ))
                }
            };
            let callback = Opaque::from(*self.roots[i].as_ref());
            grouped
                .entry((name.to_string(), version.to_string()))
                .or_default()
                .push((
                    selected,
                    RubyRenderer {
                        callback,
                        declaration: self.declaration(name, version),
                        context: Arc::clone(&self.context),
                    },
                ));
        }
        for ((name, version), renderers) in grouped {
            register(host, self.declaration(&name, &version), renderers, None)?;
        }
        Ok(())
    }

    fn register_transforms(&self, host: &mut api::Carve) -> Result<(), Error> {
        let offset = self.roots.len() - self.transform_count;
        for i in 0..self.transform_count {
            let callback = Opaque::from(*self.roots[offset + i].as_ref());
            register(
                host,
                ExtensionDeclaration::new(format!("host.transform.{i}"), "1"),
                Vec::new(),
                Some(RubyTransform {
                    callback,
                    context: Arc::clone(&self.context),
                }),
            )?;
        }
        Ok(())
    }
}

fn enable_standard_extensions(
    host: &mut api::Carve,
    options: &Json,
    ruby: &Ruby,
) -> Result<(), Error> {
    if let Some(extensions) = options.get("extensions").and_then(Json::as_array) {
        for name in extensions.iter().filter_map(Json::as_str) {
            let selected = options
                .get("renderers")
                .and_then(Json::as_object)
                .and_then(|map| map.get(name))
                .and_then(Json::as_str)
                == Some("standard");
            let standard = name
                .parse::<StandardExtension>()
                .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
            host.enable_standard(standard, selected)
                .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
        }
    }
    Ok(())
}

/// Each BoxValue roots its callable for the complete synchronous render.
/// Opaque handles in the trait wrappers are accessed only with Ruby's GVL.
pub(super) fn render_host(
    source: String,
    tree_json: Option<String>,
    options_json: String,
    renderer_names: RArray,
    renderer_callbacks: RArray,
    transform_callbacks: RArray,
) -> Result<String, Error> {
    let ruby = unsafe { Ruby::get_unchecked() };
    let callbacks = HostCallbacks::new(
        tree_json.as_deref(),
        renderer_names,
        renderer_callbacks,
        transform_callbacks,
    )?;
    let options: Json = serde_json::from_str(&options_json)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
    let opts = super::host_options::read(&options)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e))?;
    let mut host = api::Carve::new();
    enable_standard_extensions(&mut host, &options, &ruby)?;
    callbacks.register_renderers(&mut host, &ruby)?;
    callbacks.register_transforms(&mut host)?;
    let rendered = if let Some(text) = tree_json {
        let tree = api::decode_tree(&text, &TreeReadOptions::default())
            .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
        host.render_tree_with_diagnostics(&tree, &opts)
    } else {
        let parsed = host
            .parse_with_diagnostics(source.as_str(), &opts.parse_options())
            .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
        callbacks
            .context
            .lock()
            .map_err(|e| Error::new(ruby.exception_runtime_error(), e.to_string()))?
            .snapshots
            .push(CallbackMetadata::new(parsed.tree.document()));
        let mut rendered = host
            .render_tree_with_diagnostics(&parsed.tree, &opts)
            .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
        let mut diagnostics = parsed.diagnostics;
        diagnostics.append(&mut rendered.diagnostics);
        rendered.diagnostics = diagnostics;
        rendered.suppressed_diagnostics += parsed.suppressed_diagnostics;
        Ok(rendered)
    }
    .map_err(|e: api::Error| Error::new(ruby.exception_arg_error(), e.to_string()))?;
    Ok(serde_json::json!({
        "html": rendered.html,
        "diagnostics": rendered.diagnostics,
        "suppressedDiagnostics": rendered.suppressed_diagnostics,
    })
    .to_string())
}
