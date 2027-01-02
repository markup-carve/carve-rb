//! Render options for native callbacks, using the public Rust engine options.
use ::carve::api::{self, HeadingIds, Mode, Profile, SoftBreak, UrlPolicy};
use ::carve::api::{CodeBlockRenderer, Social};
use serde_json::Value;
use std::collections::BTreeMap;
use std::path::Path;

fn text<'a>(key: &str, value: &'a Value) -> Result<&'a str, String> {
    value.as_str().ok_or_else(|| format!("{key} must be text"))
}
fn flag(key: &str, value: &Value) -> Result<bool, String> {
    value
        .as_bool()
        .ok_or_else(|| format!("{key} must be a boolean"))
}
fn strings(key: &str, value: &Value) -> Result<Vec<String>, String> {
    value
        .as_array()
        .ok_or_else(|| format!("{key} must be a list"))?
        .iter()
        .map(|item| text(key, item).map(str::to_string))
        .collect()
}
fn string_map(key: &str, value: &Value) -> Result<BTreeMap<String, String>, String> {
    value
        .as_object()
        .ok_or_else(|| format!("{key} must be an object"))?
        .iter()
        .map(|(name, item)| Ok((name.clone(), text(key, item)?.to_string())))
        .collect()
}

pub(crate) fn read(value: &Value) -> Result<api::RenderOptions, String> {
    let mut out = api::RenderOptions::default();
    let map = value.as_object().ok_or("options must be an object")?;
    for (key, item) in map {
        match key.as_str() {
            "mode" => {
                out.mode = match text(key, item)? {
                    "interactive" => Mode::Interactive,
                    "static" => Mode::Static,
                    _ => return Err("mode must be interactive or static".into()),
                }
            }
            "headingIds" => {
                out.heading_ids = text(key, item)?
                    .parse::<HeadingIds>()
                    .map_err(|e| e.to_string())?
            }
            "profile" => {
                out.profile = text(key, item)?
                    .parse::<Profile>()
                    .map_err(|e| e.to_string())?
            }
            "softBreak" => {
                out.soft_break = text(key, item)?
                    .parse::<SoftBreak>()
                    .map_err(|e| e.to_string())?
            }
            "sections" => out.sections = flag(key, item)?,
            "idPrefix" => out.id_prefix = text(key, item)?.to_string(),
            "xrefDisplay" => out.xref_display = flag(key, item)?,
            "rawHtml" => out.raw_html = flag(key, item)?,
            "sourceLines" => out.source_lines = flag(key, item)?,
            "smartTypography" => out.smart_typography = flag(key, item)?,
            "roundtrip" => out.roundtrip = flag(key, item)?,
            "strictLosses" => out.strict_losses = flag(key, item)?,
            "symbols" => out.symbols = string_map(key, item)?,
            "labels" => {
                for (name, value) in string_map(key, item)? {
                    out.labels.set(&name, value).map_err(|e| e.to_string())?;
                }
            }
            "allowLosses" => {
                out.allow_losses = strings(key, item)?
                    .iter()
                    .map(|code| {
                        api::DiagnosticCode::from_catalog(code)
                            .ok_or_else(|| format!("unknown loss code {code}"))
                    })
                    .collect::<Result<Vec<_>, _>>()?;
            }
            "maxLosses" => {
                out.max_losses = item
                    .as_u64()
                    .and_then(|n| usize::try_from(n).ok())
                    .ok_or("maxLosses must be a count")?
            }
            "headingShift" => {
                out.heading_shift = item
                    .as_u64()
                    .filter(|n| *n <= 5)
                    .and_then(|n| u8::try_from(n).ok())
                    .ok_or("headingShift must be a count from 0 to 5")?
            }
            "urlPolicy" => {
                let policy = item.as_object().ok_or("urlPolicy must be an object")?;
                // An empty object is the default deny list, as in the engine's JSON options.
                out.url_policy = match (policy.get("deny"), policy.get("allow"), policy.len()) {
                    (None, None, 0) => UrlPolicy::default(),
                    (Some(deny), None, 1) => UrlPolicy::Deny(strings(key, deny)?),
                    (None, Some(allow), 1) => UrlPolicy::Allow(strings(key, allow)?),
                    _ => {
                        return Err(
                            "urlPolicy must be empty or have exactly one of allow or deny".into(),
                        )
                    }
                };
            }
            "social" => {
                let social = string_map(key, item)?;
                for name in social.keys() {
                    if !matches!(name.as_str(), "mentionUrl" | "tagUrl") {
                        return Err(format!("unknown social field {name}"));
                    }
                }
                let mut config = Social::default();
                config.mention_url = social.get("mentionUrl").cloned();
                config.tag_url = social.get("tagUrl").cloned();
                out.social = Some(config);
            }
            "includes" => {
                if item.is_null() {
                    out.includes = None;
                    continue;
                }
                let includes = item.as_object().ok_or("includes must be an object")?;
                let root = text(
                    "includes.root",
                    includes.get("root").ok_or("includes.root is required")?,
                )?;
                let allow_absolute = includes
                    .get("allowAbsolute")
                    .map_or(Ok(true), |v| flag("includes.allowAbsolute", v))?;
                let resolver = ::carve::api::fs::resolver_with(Path::new(root), allow_absolute)
                    .map_err(|e| format!("include root: {e:?}"))?;
                let mut resolved = api::Includes::new(resolver);
                for (name, value) in includes {
                    match name.as_str() {
                        "root" | "allowAbsolute" => {}
                        "file" => resolved.file = Some(text("includes.file", value)?.to_string()),
                        "depth" => {
                            resolved.depth = value
                                .as_u64()
                                .and_then(|n| usize::try_from(n).ok())
                                .ok_or("includes.depth must be a count")?
                        }
                        "bytes" => {
                            resolved.bytes = value
                                .as_u64()
                                .and_then(|n| usize::try_from(n).ok())
                                .ok_or("includes.bytes must be a count")?
                        }
                        "count" => {
                            resolved.count = value
                                .as_u64()
                                .and_then(|n| usize::try_from(n).ok())
                                .ok_or("includes.count must be a count")?
                        }
                        _ => return Err(format!("unknown includes field {name}")),
                    }
                }
                out.includes = Some(resolved);
            }
            "codeBlockRenderer" => {
                if item.is_null() {
                    out.code_block_renderer = None;
                    continue;
                }
                let config = item
                    .as_object()
                    .ok_or("codeBlockRenderer must be an object")?;
                for name in config.keys() {
                    if !matches!(name.as_str(), "syntax" | "result") {
                        return Err(format!("unknown codeBlockRenderer field {name}"));
                    }
                }
                let syntax = config
                    .get("syntax")
                    .filter(|v| !v.is_null())
                    .map(|v| text("codeBlockRenderer.syntax", v).map(str::to_string))
                    .transpose()?;
                let result = config
                    .get("result")
                    .filter(|v| !v.is_null())
                    .map(|v| text("codeBlockRenderer.result", v).map(str::to_string))
                    .transpose()?;
                out.code_block_renderer = Some(CodeBlockRenderer::new(move |request| {
                    let own = request.node.syntax.as_deref();
                    if syntax.is_some() && syntax.as_deref() != own {
                        return None;
                    }
                    // One pass per literal part, so inserted code is never read as a template.
                    result.as_ref().map(|html| {
                        html.split("{default}")
                            .map(|part| part.replace("{syntax}", own.unwrap_or("")))
                            .collect::<Vec<_>>()
                            .join(request.default_html)
                    })
                }));
            }
            "extensions" | "renderers" => {}
            _ => return Err(format!("native host does not read option {key}")),
        }
    }
    Ok(out)
}
