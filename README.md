# Carve for Ruby

Carve for Ruby lets Ruby applications parse, lint, and render Carve documents with the Rust engine. See the [Carve documentation](https://markup-carve.github.io/carve/) for the language.

## Install

```sh
gem install carve-lang
```

Requires Ruby 3.2 or newer. Building from source requires Rust 1.89 or newer. The gem uses the published `carve-lang` 0.2.0 Rust engine.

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

## License

[MIT](LICENSE).
