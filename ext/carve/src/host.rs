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
use std::collections::BTreeMap;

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
}
impl Renderer for RubyRenderer {
    fn render(&self, node: &api::ast::Node, _cx: &RenderContext<'_>) -> Result<Output, api::Error> {
        let ruby = unsafe { Ruby::get_unchecked() };
        let callback = ruby.get_inner(self.callback);
        let mut document = api::ast::Document::default();
        document.ast_version = "3.0".into();
        document.extensions = Some(vec![self.declaration.clone()]);
        document.children.push(node.clone());
        let mut read = TreeReadOptions::default();
        read.extensions = std::slice::from_ref(&self.declaration);
        let tree = Tree::try_from_document(&document, &read).map_err(host_error)?;
        let encoded: Json = serde_json::from_str(&api::encode_tree(&tree)).map_err(host_error)?;
        let value = encoded["children"]
            .get(0)
            .ok_or_else(|| host_error("missing renderer node"))?;
        let arg = json_to_ruby(&ruby, value).map_err(host_error)?;
        let html: String = callback.funcall("call", (arg,)).map_err(host_error)?;
        Ok(Output::raw(html))
    }
}

struct RubyTransform(Opaque<Value>);
impl DocumentTransform for RubyTransform {
    fn transform(&self, view: Tree) -> Result<Tree, api::Error> {
        let ruby = unsafe { Ruby::get_unchecked() };
        let callback = ruby.get_inner(self.0);
        let value: Json = serde_json::from_str(&api::encode_tree(&view)).map_err(host_error)?;
        let arg = json_to_ruby(&ruby, &value).map_err(host_error)?;
        let result: Value = callback.funcall("call", (arg,)).map_err(host_error)?;
        let next = ruby_to_json(&ruby, result).map_err(host_error)?;
        api::decode_tree(&next.to_string(), &TreeReadOptions::default())
    }
}

fn register(
    host: &mut api::Carve,
    name: String,
    version: String,
    renderers: Vec<(Channel, RubyRenderer)>,
    transform: Option<RubyTransform>,
) -> Result<(), Error> {
    let ruby = unsafe { Ruby::get_unchecked() };
    let mut extension =
        Extension::new(ExtensionDeclaration::new(name, version)).with_trusted_raw(true);
    for (channel, renderer) in renderers {
        extension = extension.with_renderer(channel, renderer);
    }
    if let Some(transform) = transform {
        extension = extension.with_transform(transform);
    }
    host.register_extension(extension)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))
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
    let renderer_names: Vec<String> = renderer_names.to_vec()?;
    let renderer_callbacks: Vec<Value> = (0..renderer_callbacks.len())
        .map(|i| renderer_callbacks.entry(i as isize))
        .collect::<Result<_, _>>()?;
    let transform_callbacks: Vec<Value> = (0..transform_callbacks.len())
        .map(|i| transform_callbacks.entry(i as isize))
        .collect::<Result<_, _>>()?;
    let ruby = unsafe { Ruby::get_unchecked() };
    let roots: Vec<BoxValue<Value>> = renderer_callbacks
        .into_iter()
        .chain(transform_callbacks.iter().copied())
        .map(BoxValue::new)
        .collect();
    let options: Json = serde_json::from_str(&options_json)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
    let opts = super::host_options::read(&options)
        .map_err(|e| Error::new(ruby.exception_arg_error(), e))?;
    let mut host = api::Carve::new();
    if let Some(extensions) = options.get("extensions").and_then(Json::as_array) {
        for name in extensions.iter().filter_map(Json::as_str) {
            let selected = options
                .get("renderers")
                .and_then(Json::as_object)
                .and_then(|map| map.get(name))
                .and_then(Json::as_str)
                == Some("standard");
            host.enable_standard(
                name.parse::<StandardExtension>()
                    .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?,
                selected,
            )
            .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
        }
    }
    let mut grouped: BTreeMap<(String, String), Vec<(Channel, RubyRenderer)>> = BTreeMap::new();
    for (i, descriptor) in renderer_names.into_iter().enumerate() {
        let (name_version, channel) = descriptor
            .rsplit_once('\u{1f}')
            .ok_or_else(|| Error::new(ruby.exception_arg_error(), "invalid renderer descriptor"))?;
        let (name, version) = name_version
            .rsplit_once('\u{1f}')
            .ok_or_else(|| Error::new(ruby.exception_arg_error(), "invalid renderer descriptor"))?;
        let callback = Opaque::from(*roots[i].as_ref());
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
        grouped
            .entry((name.to_string(), version.to_string()))
            .or_default()
            .push((
                selected,
                RubyRenderer {
                    callback,
                    declaration: ExtensionDeclaration::new(name, version),
                },
            ));
    }
    for ((name, version), channels) in grouped {
        register(&mut host, name, version, channels, None)?;
    }
    let offset = roots.len() - transform_callbacks.len();
    for i in 0..transform_callbacks.len() {
        let callback = Opaque::from(*roots[offset + i].as_ref());
        register(
            &mut host,
            format!("host.transform.{i}"),
            "1".into(),
            Vec::new(),
            Some(RubyTransform(callback)),
        )?;
    }
    let rendered = if let Some(text) = tree_json {
        let tree = api::decode_tree(&text, &TreeReadOptions::default())
            .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
        host.render_tree_with_diagnostics(&tree, &opts)
    } else {
        host.render_with_diagnostics(source.as_str(), &opts)
    }
    .map_err(|e| Error::new(ruby.exception_arg_error(), e.to_string()))?;
    Ok(serde_json::json!({
        "html": rendered.html,
        "diagnostics": rendered.diagnostics,
        "suppressedDiagnostics": rendered.suppressed_diagnostics,
    })
    .to_string())
}
