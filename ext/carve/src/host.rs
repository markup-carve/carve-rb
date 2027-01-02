//! Ruby callbacks for the native Carve 0.2 extension host.
use super::callback_node::{self, Declarations};
use ::carve::api::{
    self, extensions, Channel, DocumentTransform, Extension, ExtensionDeclaration, Output,
    RenderContext, Renderer, StandardExtension, Tree, TreeReadOptions,
};
use magnus::{
    kwargs,
    prelude::*,
    value::{BoxValue, Opaque},
    Error, RArray, Ruby, Value,
};
use serde_json::Value as Json;
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

fn host_error(message: impl ToString) -> api::Error {
    api::Error::option("host", message.to_string())
}

fn json_module(ruby: &Ruby) -> Result<Value, Error> {
    ruby.eval("JSON")
}

// Trees cross as text: a tree nests past the default limits of Ruby's JSON (100)
// and serde_json (128), and the engine checks the depth itself.
fn json_to_ruby(ruby: &Ruby, text: &str) -> Result<Value, Error> {
    json_module(ruby)?.funcall("parse", (text, kwargs!("max_nesting" => false)))
}

fn ruby_to_json(ruby: &Ruby, value: Value) -> Result<String, Error> {
    json_module(ruby)?.funcall("generate", (value, kwargs!("max_nesting" => false)))
}

struct RubyRenderer {
    callback: Opaque<Value>,
    declaration: ExtensionDeclaration,
    context: Arc<Mutex<CallbackContext>>,
    cache: Mutex<Option<CachedNode>>,
}

struct CachedNode {
    snapshot_count: usize,
    node: api::ast::Node,
    json: String,
}

/// What the callbacks of one render share.
struct CallbackContext {
    /// The declarations of the supplied tree and of each transformed one. The engine can still
    /// refuse a transformed tree, and then renders the one before it.
    snapshots: Vec<Declarations>,
    /// Name and version of the extensions registered through `renderers`.
    registered: Vec<(String, String)>,
}

impl CallbackContext {
    fn node_json(
        &self,
        node: &api::ast::Node,
        own: &ExtensionDeclaration,
    ) -> Result<String, api::Error> {
        let mut json = Err(host_error("no declarations"));
        for known in self.snapshots.iter().rev() {
            json = callback_node::document_json(node, is_inline(node), known, own);
            if json.is_ok() {
                break;
            }
        }
        json
    }

    /// The `declared` extensions that have a registration, with the slots of the document.
    fn known(&self, declared: &[ExtensionDeclaration]) -> Vec<ExtensionDeclaration> {
        let registered = |row: &&ExtensionDeclaration| {
            self.registered
                .iter()
                .any(|(name, version)| *name == row.name && *version == row.version)
        };
        declared.iter().filter(registered).cloned().collect()
    }
}

fn member(ruby: &Ruby, tree: Value, name: &str) -> Result<Value, Error> {
    let found: RArray = tree.funcall("values_at", (name, ruby.to_symbol(name)))?;
    let found: RArray = found.funcall("compact", ())?;
    found.funcall("fetch", (0,))
}

/// The declarations of a tree or envelope a callback returned.
fn declarations(ruby: &Ruby, tree: Value) -> Vec<ExtensionDeclaration> {
    member(ruby, tree, "extensions")
        .or_else(|_| member(ruby, member(ruby, tree, "document")?, "extensions"))
        .and_then(|rows| ruby_to_json(ruby, rows))
        .ok()
        .and_then(|json| serde_json::from_str(&json).ok())
        .unwrap_or_default()
}

fn is_inline(node: &api::ast::Node) -> bool {
    matches!(node, api::ast::Node::InlineExtension(_))
}

fn node_of(document: Value, inline: bool) -> Result<Value, Error> {
    if inline {
        document.funcall("dig", ("children", 0, "children", 0))
    } else {
        document.funcall("dig", ("children", 0))
    }
}

impl Renderer for RubyRenderer {
    fn render(&self, node: &api::ast::Node, _cx: &RenderContext<'_>) -> Result<Output, api::Error> {
        let ruby = unsafe { Ruby::get_unchecked() };
        let callback = ruby.get_inner(self.callback);
        let context = self.context.lock().map_err(host_error)?;
        let mut cache = self.cache.lock().map_err(host_error)?;
        let snapshot_count = context.snapshots.len();
        let value = match cache.as_ref() {
            Some(entry) if entry.snapshot_count == snapshot_count && entry.node == *node => {
                entry.json.clone()
            }
            _ => {
                let json = context.node_json(node, &self.declaration)?;
                *cache = Some(CachedNode {
                    snapshot_count,
                    node: node.clone(),
                    json: json.clone(),
                });
                json
            }
        };
        drop(cache);
        drop(context);
        let arg = json_to_ruby(&ruby, &value)
            .and_then(|document| node_of(document, is_inline(node)))
            .map_err(host_error)?;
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
        let arg = json_to_ruby(&ruby, &api::encode_tree(&view)).map_err(host_error)?;
        let result: Value = callback.funcall("call", (arg,)).map_err(host_error)?;
        let next = ruby_to_json(&ruby, result).map_err(host_error)?;
        let mut context = self.context.lock().map_err(host_error)?;
        let known = context.known(&declarations(&ruby, result));
        let mut read = TreeReadOptions::default();
        read.extensions = &known;
        let tree = api::decode_tree(&next, &read)?;
        let declared = callback_node::declarations(tree.document());
        context.snapshots.push(declared);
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
    declared: Declarations,
    context: Arc<Mutex<CallbackContext>>,
}

impl HostCallbacks {
    fn new(
        renderer_names: RArray,
        renderer_callbacks: RArray,
        transform_callbacks: RArray,
    ) -> Result<Self, Error> {
        let renderer_names: Vec<String> = renderer_names.to_vec()?;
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
        let registered = renderer_names
            .iter()
            .filter_map(|descriptor: &String| {
                let mut parts = descriptor.split('\u{1f}');
                Some((parts.next()?.to_string(), parts.next()?.to_string()))
            })
            .collect();
        let context = Arc::new(Mutex::new(CallbackContext {
            snapshots: vec![Declarations::new()],
            registered,
        }));
        Ok(Self {
            renderer_names,
            roots,
            transform_count,
            declared: Declarations::new(),
            context,
        })
    }

    /// Reads the supplied tree before anything registers, so the reader reports its errors.
    fn read_tree(
        &mut self,
        text: &str,
        declared: &[ExtensionDeclaration],
    ) -> Result<Tree, api::Error> {
        let mut context = self.context.lock().map_err(host_error)?;
        let known = context.known(declared);
        let mut read = TreeReadOptions::default();
        read.extensions = &known;
        let tree = api::decode_tree(text, &read)?;
        self.declared = callback_node::declarations(tree.document());
        context.snapshots = vec![self.declared.clone()];
        Ok(tree)
    }

    fn declaration(&self, name: &str, version: &str) -> ExtensionDeclaration {
        self.declared
            .get(name)
            .filter(|row| row.version == version)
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
                        cache: Mutex::new(None),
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

fn smart_quotes(standard: &Json) -> extensions::SmartQuotesOptions {
    let glyph = |name: &str| standard[name].as_str().map(str::to_string);
    let mut options = extensions::SmartQuotesOptions::default();
    options.locale = glyph("locale");
    options.open_double_quote = glyph("openDoubleQuote");
    options.close_double_quote = glyph("closeDoubleQuote");
    options.open_single_quote = glyph("openSingleQuote");
    options.close_single_quote = glyph("closeSingleQuote");
    options
}

const CITE: &str = "carve.cite";

/// The bundle of `carve.references` with the renderer of `carve.cite` only.
/// `enable_standard` cannot give that renderer to a bundle it registered.
fn references_with_cite_renderer() -> extensions::Bundle {
    let citations = || extensions::citations(extensions::CitationsOptions::default());
    let mut bundle = citations();
    // The bundle declares `carve.cite` first, then `carve.references`.
    bundle.extensions.truncate(1);
    let bare = citations().without_renderers();
    bundle
        .extensions
        .extend(bare.extensions.into_iter().skip(1));
    bundle
}

/// Registers what the checked `options` select, with the settings of each standard renderer.
fn enable_standard_extensions(host: &mut api::Carve, options: &Json) -> Result<(), api::Error> {
    let enabled: Vec<&str> = options["extensions"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Json::as_str)
        .collect();
    let empty = serde_json::Map::new();
    let renderers = options["renderers"].as_object().unwrap_or(&empty);
    for name in &enabled {
        let selection = renderers.get(*name);
        let settings = selection.map_or(&Json::Null, |selection| &selection["standard"]);
        let aria = settings["mode"] == "aria";
        match *name {
            // A member of `carve.tabs`, with no bundle of its own.
            "carve.tab" => {}
            "carve.smartQuotes" if settings.is_object() => {
                host.register(extensions::smart_quotes(smart_quotes(settings)))?;
            }
            "carve.codeGroup" if aria => {
                let mut options = extensions::CodeGroupOptions::default();
                options.mode = extensions::CodeGroupMode::Aria;
                host.register(extensions::code_group(options))?;
            }
            "carve.references" if selection.is_none() && renderers.contains_key(CITE) => {
                host.register(references_with_cite_renderer())?;
            }
            _ => {
                let mut standard = api::StandardOptions::new().with_renderer(selection.is_some());
                if aria {
                    standard = standard.with_tabs_mode(extensions::TabsMode::Aria);
                }
                host.enable_standard(name.parse::<StandardExtension>()?, standard)?;
            }
        }
    }
    // C2-X-072: a selection may name a member that an enabled extension brought.
    // `carve.references` brings `carve.cite` with its renderer already.
    let references = enabled.contains(&"carve.references");
    for name in renderers.keys() {
        if !enabled.contains(&name.as_str()) && !(references && name == CITE) {
            let standard = api::StandardOptions::new().with_renderer(true);
            host.enable_standard(name.parse::<StandardExtension>()?, standard)?;
        }
    }
    Ok(())
}

/// The response of the JSON boundary for an engine error (C2-T-080).
fn error_response(error: &api::Error) -> String {
    let mut row = serde_json::json!({
        "name": error.spec_name(),
        "category": error.category().as_str(),
        "status": error.category().status(),
        "message": error.to_string(),
    });
    if let Some(path) = error.path() {
        row["path"] = path.into();
    }
    if let Some(reason) = error.reason() {
        row["reason"] = reason.into();
    }
    match error {
        api::Error::Option { option, .. } => row["option"] = option.as_str().into(),
        api::Error::Input { profile, limit, .. } => {
            row["profile"] = profile.as_str().into();
            row["limit"] = (*limit).into();
        }
        api::Error::Render { diagnostics, .. } => {
            row["diagnostics"] = serde_json::json!(diagnostics);
        }
        _ => {}
    }
    serde_json::json!({ "error": row }).to_string()
}

/// Each BoxValue roots its callable for the complete synchronous render.
/// Opaque handles in the trait wrappers are accessed only with Ruby's GVL.
/// `tree` is the JSON of a tree and of its extension declarations.
/// `refuse_losses` returns the HTML alone, so a loss under `strictLosses` is an error.
pub(super) fn render_host(
    source: Vec<u8>,
    tree: Option<(String, String)>,
    options_json: String,
    renderer_names: RArray,
    renderer_callbacks: RArray,
    transform_callbacks: RArray,
    refuse_losses: bool,
) -> Result<String, Error> {
    let ruby = unsafe { Ruby::get_unchecked() };
    let argument_error = |why: String| Error::new(ruby.exception_arg_error(), why);
    let options: Json =
        serde_json::from_str(&options_json).map_err(|e| argument_error(e.to_string()))?;
    // The engine checks the options, so this call refuses what `render` refuses.
    let check = serde_json::json!({"call": "render", "source": "", "options": options});
    let checked = api::json::call(&check.to_string());
    if serde_json::from_str::<Json>(&checked).is_ok_and(|reply| reply["error"].is_object()) {
        return Ok(checked);
    }
    let opts = super::host_options::read(&options).map_err(argument_error)?;
    let mut callbacks =
        HostCallbacks::new(renderer_names, renderer_callbacks, transform_callbacks)?;
    let read = tree.map(|(text, declared)| {
        // A malformed declaration gets its error from the tree reader.
        let declared: Vec<_> = serde_json::from_str(&declared).unwrap_or_default();
        callbacks.read_tree(&text, &declared)
    });
    let tree = match read.transpose() {
        Ok(tree) => tree,
        Err(error) => return Ok(error_response(&error)),
    };
    let mut host = api::Carve::new();
    if let Err(error) = enable_standard_extensions(&mut host, &options) {
        return Ok(error_response(&error));
    }
    callbacks.register_renderers(&mut host, &ruby)?;
    callbacks.register_transforms(&mut host)?;
    let render = || {
        if refuse_losses {
            let html = match &tree {
                Some(tree) => host.render_tree(tree, &opts),
                None => host.render(&source, &opts),
            }?;
            return Ok(serde_json::json!({ "html": html }));
        }
        let rendered = match &tree {
            Some(tree) => host.render_tree_with_diagnostics(tree, &opts),
            None => host.render_with_diagnostics(&source, &opts),
        }?;
        Ok(serde_json::json!({
            "html": rendered.html,
            "diagnostics": rendered.diagnostics,
            "suppressedDiagnostics": rendered.suppressed_diagnostics,
        }))
    };
    Ok(render().map_or_else(
        |error: api::Error| error_response(&error),
        |ok| ok.to_string(),
    ))
}
