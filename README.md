# Carve for Ruby

Carve for Ruby 0.2.0 binds to the published `carve-lang` 0.2.0 Rust engine.

Building the source gem requires Rust 1.89 or newer.

```ruby
require "carve"

Carve.to_html("Hello *world*.")
Carve.parse("= Title")
Carve.lint("Text")
```

`Carve.to_html(source, heading_shift: 1)` renders every heading one level deeper (0 to 5, C2-H-208).

Raw HTML is escaped by default. To enable it for trusted source, pass `raw_html: true`; `safe: true` keeps it escaped. URL policy stays with the engine.

The source writer, HTML importer, Markdown, plain-text, and ANSI writers, and native extension host are available. See [the API reference](docs/reference.md) and [migration guide](docs/guide.md).

Ruby callables can render declared extension nodes and transform resolved documents:

```ruby
Carve.to_html("# Guide", transforms: [->(tree) { tree }])
Carve.render_with_host("", tree: tree, renderers: { "ex.note" => ->(node) { "<aside>Note</aside>" } })
```

Use `{ interactive: callable, static: callable }` to choose renderers by channel. Callback errors become engine diagnostics and retain the fallback or previous view.
