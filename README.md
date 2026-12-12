# Carve for Ruby

[![CI](https://img.shields.io/github/actions/workflow/status/markup-carve/carve-rb/ci.yml?branch=main&label=CI)](https://github.com/markup-carve/carve-rb/actions/workflows/ci.yml)
[![Gem](https://img.shields.io/gem/v/carve-lang)](https://rubygems.org/gems/carve-lang)
[![License](https://img.shields.io/github/license/markup-carve/carve-rb)](LICENSE)

Carve for Ruby lets Ruby applications parse, lint, and render Carve documents with the Rust engine. See the [Carve documentation](https://markup-carve.github.io/carve/) for the language.

## Install

```sh
gem install carve-lang
```

Requires Ruby 3.2 or newer. Building from source requires Rust 1.89 or newer. The gem builds on the Carve 0.2.1 Rust engine pinned in `ext/carve/Cargo.toml`.

## Usage

```ruby
require "carve"

Carve.to_html("Hello *world*.")
Carve.parse("= Title")
Carve.lint("Text")
```

## Documentation

- [Carve documentation](https://markup-carve.github.io/carve/)
- [Ruby API reference](docs/reference.md)
- [Migration guide](docs/guide.md)
- [Documentation index](docs/README.md)
