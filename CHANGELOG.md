# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.4] - 2026-12-31

The gem builds on carve-rs 0.2.5, which can turn tables into charts and caps includes at 1,000 per document. Options and names from Ruby reach the engine unchanged, and source read with `File.binread` keeps its non-ASCII text.

### Breaking

- One expansion reads at most 1,000 includes, refused ones counted too. Past the cap an include stays unexpanded and `include-budget` reports it, so split a document that needs more (markup-carve/carve-rs#6330).
- `rules:` of `Carve.lint` accepts lint codes only; a parse or render-loss code raises `Carve::EngineError`. Remove such codes (markup-carve/carve-rs#6069).
- `Carve.write` raises `Carve::EngineError` for an option its target does not read, such as `align_tables:` for HTML. Remove the option the error names (markup-carve/carve-rs#6091).
- Enabling `carve.spoiler` or `carve.spoilerBlock` now enables both, and one without a renderer shows its content without the spoiler wrapper. Select the `standard` renderer for both (markup-carve/carve-rs#6097).

### Fixes

- Binary and US-ASCII strings, such as the result of `File.binread`, are read as UTF-8. They used to lose every non-ASCII character (#325).
- Names you choose stay as written: symbols such as `foo_bar`, extension data, slot names and metadata fields in trees and tree patches (#325).
- Markdown, plain-text and ANSI exports with includes apply `url_policy:`, and `warnings` lists the include diagnostics for every target (#325).
- `Carve.to_html` with `strict_losses: true` raises for a loss when you pass a callable renderer or a transform. It used to return an empty string (#326).
- With a callable or a transform, a standard renderer for an extension that is not enabled raises, as it does without callbacks (#325).
- Deeply nested documents, such as 50 block quotes, no longer fail in writers, tree calls and callbacks (#325).
- `Carve::EXTENSIONS` also lists `carve.fencedRender.dot`, `carve.fencedRender.puml`, `carve.term` and `carve.indexTerm`, which the engine already enabled by name (#329).
- The gem contains the `docs/` files its README links to (#325).

### Improvements

- Built on carve-rs 0.2.5: writing, importing and exporting keep more of a document and report what they cannot keep. Re-check pinned HTML with a straight quote behind a colon or an equals sign, and pinned `Carve.to_carve` output (#330).
- The `carve.tableChart` extension with its standard renderer writes Chart.js data for a bar, line or pie chart from a pipe table and keeps the table below it. Your page loads Chart.js (#330).
- `max_count:` lowers the include cap for `Carve.lint` and the include calls (#330).
- `Carve.lint` reports the separator row of a pasted Markdown table with the new default rule `markdown-table-separator-row` (#330).
- `Carve.lint` and `Carve.write` read `extensions:`, and `Carve.parse_with_includes` accepts `positions:` (#325).
- Tree patches convert each key to a string once (#328).

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.2.3...v0.2.4

## [0.2.3] - 2026-12-19

The Ruby gem builds on Carve 0.2.3: code and div openers take attributes, style lint checks are opt-in, and the native extension picks up a serde_json security fix.

### Fixes

- Rendering with Ruby transforms or renderers accepts `url_policy: {}` as the default deny list, as plain rendering does (#320).
- The native extension uses serde_json 1.0.157, which fixes RUSTSEC-2026-0649, RUSTSEC-2026-0650 and RUSTSEC-2026-0659 (#320).
- Diagnostics point at the exact source position, HTML import keeps code spans and stanzas inside quotes and list items, and the writer keeps more literal characters (#320).

### Improvements

- Built on carve 0.2.3, code and div fence openers accept attributes, and HTML round trips keep frontmatter (#320).
- Style lint checks such as `non-descriptive-link-text` are off by default; turn one on with `rules: { "non-descriptive-link-text" => "on" }` (#320).

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.2.2...v0.2.3

## [0.2.2] - 2026-12-15

Ruby imports preserve more content from Markdown and Djot files and give you control over HTML alignment.

### Fixes

- Precompiled gems now enforce the same Ruby 3.2 minimum as the source gem (#318).
- GFM table notes with different labels no longer reuse the wrong text (#316).
- Djot imports keep quoted text after nested code fences (#316).

### Improvements

- Built on carve 0.2.2, the Ruby gem can map HTML text alignment to CSS classes (#316).

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.2.1...v0.2.2

## [0.2.1] - 2026-12-12

The Ruby binding builds on the Carve 0.2.1 engine. Its Ruby entry points keep the same names while parse, render, import, export, and writer calls receive the engine's current behavior.

### Breaking

- `<=>` now renders as text; use `<==>` for the double arrow. Parsed trees use AST version 3.0 and expose six long-arrow smart punctuation kinds. Consumers that enumerate kinds or read raw tree JSON should accept them.

### Fixes

- HTML and Djot imports preserve more list, table, caption, reference, and inline content. Writer and formatter escape placement follows the engine's Stage B rules.
- The binding follows the engine's typed host renderer and option APIs while keeping Ruby callback entry points available.
- Repeated equal extension nodes reuse validated callback data, reducing the cost of Ruby renderer callbacks (#314).

### Improvements

- Built on carve 0.2.1, including the updated diagnostics and import loss reporting.

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.2.0...v0.2.1

## [0.2.0] - 2026-12-04

The Ruby binding moves to the Carve 0.2 engine: the `carve-lang` crate from carve-rs, bound through its 0.2 JSON API. Trees, diagnostics, options and includes take the 0.2 shapes; [the migration guide](docs/guide.md) maps the 0.1 calls.

### Breaking

- The binding calls the Carve 0.2 Rust engine through its JSON API. The tree, diagnostic, option and include shapes are the 0.2 ones. Raw HTML is escaped by default; pass `raw_html: true` for trusted source, since `safe: false` no longer enables it. `Carve.read_stamp`, `needs_review?` and `decision_trace` have no 0.2 counterpart (#261, #264).
- Ruby 3.2 or newer is required (#295). Building the binding requires Rust 1.89 or newer, matching its engine (#270).

### Improvements

- `Carve.to_carve` and `Carve.from_html` use the engine's canonical writer and HTML importer, and the Markdown, plain-text and ANSI writers are bound (#264, #266).
- `Carve.from_markdown` imports GitHub Flavored Markdown again; `Carve.import_document(source, from:)` reads `html`, `gfm`, `markdown` or `djot` (#286).
- `extensions:` and `renderers:` select the engine's standard extensions (`carve.tabs`, `carve.wiki`, `carve.cite`, `carve.imgFence.img`, `carve.imgFence.image` and the navigation extensions); `Carve::EXTENSIONS` lists them (#264, #276, #277).
- Ruby callables render extension nodes and transform resolved documents through `Carve.render_with_host` and `to_html(renderers:, transforms:)` (#266).
- `to_html(heading_shift:)` shifts every heading level by 0 to 5 (#282).
- `Carve.select_include_region` returns the line range of a named include region and raises `Carve::IncludeRegionError` for a missing or malformed marker (#296).
- `Carve.parse` converts the engine tree to Ruby once instead of repeatedly (#262).
- The include renders take the same core options as the plain entry points, such as `heading_shift:`, and `Carve.lint` takes `upgrade:` for the 0.1 migration notices (#299).

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.1.14...v0.2.0


## [0.1.14] - 2026-11-12

The Ruby binding moves to the published carve-rs 0.1.14 engine and the 0.1.14 spec: one attach rule for `+`, comment lines erased before layout, braced table alignment, and a canonical writer that writes `***` and native `|=` headers.

### Breaking

- Update to carve-rs 0.1.14. Block layout, `+` continuation markers, comment lines and lazy lines follow the 0.1.14 spec, so some documents parse differently (#237, #239, #253, #258).
- HTML import reads only `data-carve-*` roundtrip carriers; `data-djot-*` is no longer read. Lint configuration and suppression directives accept only `heading-level-skip`, not `a11y/heading-jump` (markup-carve/carve#5735).
- Lint reports a refused own-line `+` after a block as `refused-continuation-marker`; a refused first-block `+` keeps `continuation-marker-refused` (markup-carve/carve-rs#4201).
- `Carve.to_carve` writes every thematic break as `***` and table headers as native `|=` cells.

### Improvements

- `Carve.decision_trace(source)` returns the block decision trace as JSON lines, and `Carve.lint(source, caption_hints: true)` turns on the opt-in caption hint (#244).
- Table cell alignment reads the braced form (`|={<}`, `|={~}`, `|={>}`); lint reports the 0.1.13 prefixes as `deprecated-cell-alignment`.

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.1.13...v0.1.14

## [0.1.13] - 2026-10-25

Task lists carry progress and blocked states through the Ruby binding. Rendering and import follow the 0.1.13 engine fixes.

### Fixes

- List items stay open after line comments. Empty link destinations keep literal tabs, and Markdown destinations keep escaped parentheses (#231).
- HTML import preserves header rowspans and empty header alignment. Markdown export reports a dropped title on a fence without a language (#231).

### Improvements

- Progress `[/]` and blocked `[!]` tasks render and round trip; `[_]` is accepted as an open task alias (#231).

**Full Changelog**: https://github.com/markup-carve/carve-rb/compare/v0.1.12...v0.1.13

## [0.1.12] - 2026-10-24

### Improvements

- Update to the published carve-rs 0.1.12 engine. Table spans, wrapped attributes, and continuation markers follow the latest spec rules. Markdown output reports four new loss codes: `markdown-container-flattened`, `markdown-caption-flattened`, `markdown-attributes-dropped`, and `raw-html-escaped` (#228).

## [0.1.11] - 2026-10-23

### Improvements

- `Carve.lint(source, extensions:)` exposes the engine's linter: findings carry
  the rule id, message, 1-based line and column, and character offsets. With
  `root:` and `source_path:` it lints included files and reports each finding's
  file and `includedBy` chain (#223).

## [0.1.10] - 2026-10-23

### Breaking

- The engine is the published `carve-lang` 0.1.11 crate. A quote-prefixed `+`
  needs one space after each `>`, so `>+` and `>>+` now render as text, and a
  continuation marker reads only at column 0 or right after a block opener.
  Re-check documents that place `+` elsewhere (#215, markup-carve/carve#3421).
- Includes of a file that is not valid UTF-8 are refused with an
  `include-non-text` warning instead of being spliced (#215,
  markup-carve/carve-rs#2885).

### Fixes

- The carve-lang 0.1.11 pin corrects container ownership for quotes, lazy lines,
  colon divs and footnotes, fences inside nested lists and quotes, and list
  tightness around captions (#215).
- Includes see through a byte order mark and keep link definitions and region
  markers in place. Markdown import keeps link destinations, autolink brackets
  and pipe escapes as written (#215).
- `Carve.render_with_includes` with the `markdown`, `plain` and `ansi` targets
  keeps a link definition where it was written, as `Carve.to_markdown` does,
  instead of moving it to the end (#221).

### Improvements

- Precompiled gems for `x86_64-linux`, `x86_64-linux-musl`, `aarch64-linux`,
  `x86_64-darwin`, `arm64-darwin` and `x64-mingw-ucrt` install without a Rust
  toolchain on Ruby 3.0 to 4.0 (#214).
- `Carve.to_carve(source, align_tables: true)` pads table columns to display
  width (#215).
- `Carve.select_include_region(source, name, mode:)` resolves a named
  `@region` to a Range of content lines and raises `Carve::IncludeRegionError`
  for a missing or malformed region (#215).
- An include with `@code` or `@code:lang` splices a file or region as one code
  block (#215).
- Include warnings carry `includedBy`, the chain of directives that reached the
  file the warning arose in, with root-relative paths, lines and columns (#221).

## [0.1.9] - 2026-10-18

### Breaking

- `Carve.parse` and AST include results carry `astVersion: "1.2"` on the root.
  Exact-key readers must accept the new field (#210).
- The carve-lang 0.1.10 pin adds `resolved` to resolved link and image references
  and `form` to comments. `[text]()` and `![alt]()` render as links and images,
  and a bare `[r]:` defines an empty destination. Escape `\[` to keep that
  spelling literal. Checked render reports can also include
  `table-span-flattened`, `table-header-row-demoted`,
  `table-header-row-hoisted`, and `table-header-cell-demoted` (#207).

### Fixes

- Source strings in other encodings such as Shift_JIS are transcoded to UTF-8.
  Malformed UTF-8 and binary bytes become replacement characters instead of
  failing at the native boundary (#207).

### Improvements

- The carve-lang 0.1.10 pin adds CSV and TSV table fences and keeps plain-text
  list continuation blocks at their item's indentation. It also corrects
  parsing of nested lists with quotes and containers (#207).

## [0.1.8] - 2026-10-14

### Breaking

- The engine is the published `carve-lang` 0.1.9 crate, so the AST follows contract 1.1: a cell joined across lines holds a `cell_wrap` node between its text halves, tables carry `separatorWidths`, and `delim` and `bulletChar` appear only for `)` and `*` (#200, markup-carve/carve-rs#2482).
- New loss codes such as `carrier-attribute-dropped`, `list-style-dropped` and `frontmatter-synthesized`. A check that fails on unknown codes has to list them (#200, markup-carve/carve-rs#2523).
- Image alt text and quoted include paths decode punctuation escapes, so double a literal backslash. The include rename warning's rule id is now `include-id-rename` instead of `include-heading-id-rename` (#184, markup-carve/carve#2772).

### Fixes

- A Markdown writer refusal raises `ArgumentError` instead of panicking in the engine (#184).
- Adjacent alphabetic and Roman ordered lists stay separate through HTML import and formatting (#185).
- Under the article profile, denied raw blocks become code blocks that keep their payload (#185).

### Improvements

- Markdown import reports assess construct fidelity, including preserved constructs as well as losses (#185).
- Ordered lists keep a `)` delimiter as `data-delim` in HTML and through Markdown import (#185).

## [0.1.7] - 2026-10-07

### Changed

- The engine is the published `carve-lang` 0.1.8 crate, up from 0.1.7. It closes
  every row `resources/spec-drift.txt` declared: the gem renders all 2225 corpus
  documents spec main declares byte-identically, where 0.1.7 rendered 30 of them
  by a superseded rule. The ledger is empty again, which is the only state a tag
  may ship.
- **Breaking for a `Carve.to_html` consumer:** a heading cross-reference, a
  numbered caption or equation reference, and a collapsed reference falling back
  to heading text compare their target case exactly. `</#target>` against a
  `# Target` heading no longer resolves and stays literal text; link-definition
  labels, footnote labels and include fragment selectors already matched case
  exactly. `carve fmt --migrate` in carve-rs repairs unambiguous case-only misses
  (markup-carve/carve#2732, markup-carve/carve-rs#2320).
- **Breaking for a `Carve.to_html` consumer:** a glossary reference matches its
  term exactly and links to the matched entry, and two terms differing only in
  case take two ids (markup-carve/carve#2739).
- A render that blanks a denied destination scheme reports one
  `destination-denied` loss, so a checked render of a `javascript:` destination
  refuses where it used to pass. The emitted `href=""` does not move
  (markup-carve/carve#2679).

### Added

- `Carve::EnginePanic`, a `StandardError` subclass raised when the engine
  panics, so a host rendering untrusted input can rescue one and keep serving.
  The message carries the panic text and its location in the engine source, and
  the usual panic report still reaches stderr (#170).

### Fixed

- An engine panic arrives as a rescuable Ruby exception rather than `fatal`.
  magnus catches the unwind but raises it as `fatal`, which no host can stop,
  not even with `rescue Exception`, so any panic ended the process. The binding
  now converts a caught panic itself (#170).
- A line holding a single `|` followed by an attribute block, such as `|{.r}`,
  renders as paragraph text. Under the 0.1.7 engine it panicked inside the table
  check, and a panic crossing the FFI boundary reached Ruby as `fatal`, which
  `rescue` cannot catch, so five bytes of input terminated the host process
  (markup-carve/carve-rs#2341).

## [0.1.6] - 2026-09-29

### Changed

- The engine is the published `carve-lang` 0.1.7 crate, up from 0.1.6. It closes
  every row `resources/spec-drift.txt` declared: the gem renders all 2134 corpus
  documents spec main declares byte-identically, where 0.1.6 rendered 158 of them
  by a superseded rule. The ledger is empty again, which is the only state a tag
  may ship (#151).
- **Breaking for a `Carve.parse` consumer:** a footnote reference node spells its
  target as `label`, where it spelled it `id`. PART 12 section 25 settles that
  name on the definition, and every node also carries `attrs[:id]` for an
  authored `{#x}`, so the old name stood for two unrelated values on one object.
  `attrs[:id]` is untouched (markup-carve/carve-rs#1853).
- **Breaking for a `Carve.parse` consumer:** a code block's `content` is the literal
  payload text, so `a`, `a\n` and `a\n\n` stay distinct in the tree where they
  collapsed to one shape, and an empty fence holds no newline. Rendered HTML is
  unchanged (markup-carve/carve-rs#2191, markup-carve/carve-rs#2195).
- `Carve.parse` publishes twelve further fields the tree gained: a fenced
  blockquote, a loose definition list, a directive's kind and children, a line
  block's attributes, an authored task state, a lone-image paragraph, a table's
  columns and row groups, and a cell's colspan, rowspan and vertical alignment.
- **Breaking for a `Carve.to_markdown` consumer:** the Markdown target follows
  PART 11 section 11 for a GFM reader. A heading takes no `{#id}` suffix, and a
  resolved cross-reference is written with the heading's GFM slug, so
  `lowercase_heading_ids` no longer changes that anchor - the slug is the one a
  GFM reader computes for itself. `Carve.to_html` still answers to the option
  (markup-carve/carve-rs#2014).

## [0.1.5] - 2026-09-21

### Changed

- The engine comes from the published `carve-lang` 0.1.6 crate on crates.io
  instead of a carve-rs git revision. `gem install carve-lang` no longer
  fetches from GitHub while it compiles the extension. The engine code is the
  same carve-rs 0.1.6 the previous release pinned by revision (#136).

## [0.1.4] - 2026-09-19

### Added

- `Carve.to_html_with_includes` renders a file-backed document with its
  `{{ path }}` directives expanded, contained to an absolute root the caller
  names. It returns the rendered HTML alongside sanitized warnings and
  root-relative dependencies, and forwards extension and include budget
  settings to the engine. The binding canonicalizes the root and the source
  path and requires the source to sit inside the root (#123, #125).
- `Carve.parse_with_includes` publishes the expanded document as a tree, in the
  shape `Carve.parse` returns, and the include path takes the same render
  options the string entry points take. A consumer that draws from the tree
  rather than from HTML, such as carve-hexapdf, was blocked without it. Its
  nodes carry no `pos`: spec I4 leaves position remapping across an include out
  of scope in every engine (#126, #127).

### Changed

- HTML and Markdown migration reports use schema version 2 with shared
  preserved, normalized, degraded, and dropped fidelity plus confidence.
  Markdown retains the existing `source_format` key as a compatibility alias
  for the shared `sourceFormat` spelling and now emits a conservative
  `fidelity-unverified` dropped/fallback finding on every import instead of
  the previous empty diagnostics array (#117).
- **Breaking:** A substitution node in the tree carries `old` and `new` as
  arrays of inline nodes, where it carried the strings `oldText` and `newText`.
  A caller reading that node walks the halves instead of reading them (#130,
  markup-carve/carve-rs#1756).
- The engine moves from carve-rs `42df4092` to released 0.1.6 (`d7837249`).
  Beyond the substitution change, the range brings the include pass this
  release exposes, mention and tag handling (a nameless mention or tag is
  dropped and reported, an unspellable name is refused, attributes survive the
  editor bridge), and writer and parser fixes: the Markdown and Carve writers
  escape what would reopen a construct on the way back in, and parsing tightens
  around braced inlines, forced closers, escaped markers, adjacent links, blank
  table rows and a code span's closer. 1740 of 1740 corpus documents render
  byte-identically, and `resources/spec-drift.txt` is empty.

## [0.1.3] - 2026-09-08

### Changed

- The engine moves from carve-rs `da45f9d2` to `42df4092`, 46 commits, clearing
  the binding-parity drift the nightly run found on 34 corpus documents (#110).
  A comment leaf span begins at its markup, an emptied definition description
  narrows to its marker line, a footnote nested past a footnote body becomes its
  own note, a nested item's lead fence or colon container takes its flush-left
  body, and an all-blank or lone-pipe row is no longer read as a table (the lone
  pipe no longer panics).
- The engine moves from carve-rs `2e9c43f2` to `da45f9d2`, 20 commits. A colon
  followed by a space and a tab opens no description, an authored task state
  reaches the tree and the HTML, a titled medium emits one title attribute, an
  empty external link target is omitted, and a table continuation survives Djot
  migration. The stale pin is what failed PART 12 binding parity in
  markup-carve/carve#1877 - a binding has no vote of its own.

## [0.1.2] - 2026-08-27

### Security

- The gem is published through RubyGems trusted publishing rather than a
  long-lived API key, and the gemspec sets `rubygems_mfa_required`, so RubyGems
  refuses a push from an account without MFA (#81).

### Changed

- The engine moves from carve-rs `0.1.3` (`a33c42ad`), which `0.1.1` shipped, to
  `bd19414d` - 106 commits across four pin bumps (#80, #82, #84, #87). Rendering
  changes an existing document can see: a column's alignment defaults come from
  the header section, an explicit alignment run is validated and inherited, and
  a table cell's marker run must end at a space; tables gained semantic row
  partitions and a list table can carry local headers; a braced hyphen pair is
  an en dash, an empty brace pair is text, and the doubled run is the canonical
  arrow; a hyphen run opening a word after whitespace is a flag, not a dash; a
  continuation marker attaches only a flush-left block; the footnote backlink
  has an accessible name; a caption no longer disables a diagram fence's preset;
  the first code group is numbered like every other one; a heading at a content
  column leaves no paragraph open, and a definition at a list item's content
  column closes its paragraph; an all-blank raw payload stays distinct from an
  absent one; and depth limits guard every recursive parse, render and AST-JSON
  path. `<thead>` and `<tfoot>` also write one row per line, which changes the
  emitted HTML without changing what it renders. The last bump adds: three blank
  lines are a hard list boundary rather than a wide gap between two items, so a
  document that used the run as spacing now parses as two lists; a heading id
  can opt in to ASCII folding; a tab control renders as a button and a code
  group takes the mode option; and a `%%` line a verbatim run has already
  swallowed no longer produces a comment node after that run, which changes the
  tree without changing the HTML (#84).
  The fourth bump is 18 further commits, and over the spec corpus exactly one
  document's HTML moves with it: a list marker at an item's content column
  opens a sublist whether or not it is the item's first, so a marker that
  follows a blank line and a paragraph inside an item no longer joins that
  paragraph (markup-carve/carve-rs#1251). A further 104 documents change only
  their reported positions, because a container's span now starts at its
  opening markup and ends at its last placed child, and a definition list's
  likewise (markup-carve/carve-rs#1238, markup-carve/carve-rs#1248,
  markup-carve/carve-rs#1252). Nothing else an existing document can see
  changes (#87).
- The engine then moves from `bd19414d` to `f2fbb24c` - 39 further commits
  (#91). A container with no closer ends at its last placed child rather than
  one codepoint past it, which is the PART 12 §4 extent defect this gem was
  still the one implementation reporting (markup-carve/carve-rs#1308, #89); a
  footnote continuation survives a blank run (markup-carve/carve-rs#1295); and
  a list takes PART 9 §17 L7's consumed `loose` attribute, which loosens the
  list instead of being emitted on it and which `Carve.parse` publishes on a
  definition list as a `loose` field (markup-carve/carve-rs#1304). Seven corpus
  documents move with the bump and all seven are documents the corpus gained,
  so nothing that already rendered correctly changed.
- The embedded engine moves to carve-rs `42a952cb`. An indented lone image now
  parses as a paragraph holding an inline image rather than a block image
  (markup-carve/carve#1660, markup-carve/carve-rs#1347). AST only - the
  rendered HTML is unchanged on every corpus document (#93).
- The embedded engine moves from `42a952cb` to `468e71af` - 70 further commits
  across three pin bumps (#96, #97, #98), and each of the three changes what an
  existing document renders as. The first two settle one rule between them: a
  list item's content column is measured from the bare marker, so neither the
  task checkbox nor a marker-attached attribute block widens it
  (markup-carve/carve-rs#1364, markup-carve/carve-rs#1374,
  markup-carve/carve-rs#1379). `-{#k} [x] a` has content column 2, so a `# h`
  written under it at column 2 opens a heading inside the item where the wider
  column made it lazy paragraph text. Also in those two: a lone image at an
  item's content column keeps the item's looseness, restoring the `<p>` wrapper
  the item used to drop (markup-carve/carve-rs#1359); the ANSI quote bar
  reports containment, so a quoted heading, code block, table, thematic break
  and lone image keep the bar and a quoted list's bar sits outside its marker
  (markup-carve/carve-rs#1363); and on the import side an imported heading
  records its id, an imported task item comes back a task item, an input's type
  matches the checkbox keyword case-insensitively, an HTML comment imports as a
  Carve comment, and an imported code block no longer gains a trailing blank
  line on every pass (markup-carve/carve-rs#1361, markup-carve/carve-rs#1366,
  markup-carve/carve-rs#1378, markup-carve/carve-rs#1386,
  markup-carve/carve-rs#1384).
  The third bump is 44 commits on its own, and rendered HTML moves on 50 corpus
  documents with it. Measured against the corpus's own expected output at the
  spec the new pin pins, the old pin differed on all 50 and the new pin on
  none, so those 50 were being rendered wrongly and this is a correctness fix
  rather than a preference. What an author notices is that a recognized block
  opener written past a container's content column now opens that block inside
  the container instead of folding into text: an indented `> q` under a list
  item wrote `<p>&gt; q</p>` and now writes a block quote, an indented `# h`
  wrote `<p># h</p>` and now writes a heading, an indented code fence folded
  into inline code inside a paragraph and now writes a `<pre>` block, and a
  tab-indented `> quote` wrote text on the item's own line and now writes a
  block quote; where a blank line preceded the block, the item is no longer
  reported loose either. The same authored base applies inside a footnote body
  and a definition description, so a table or a link reference definition
  written past the body's column registers there (markup-carve/carve-rs#1387,
  markup-carve/carve-rs#1420, markup-carve/carve-rs#1422,
  markup-carve/carve-rs#1425, markup-carve/carve-rs#1431,
  markup-carve/carve-rs#1432, markup-carve/carve-rs#1433, measured over the
  corpus that markup-carve/carve-rs#1417 pins). Four further changes an
  existing document can see ride along: an explicit id or class may begin with
  an ASCII digit, so `::: 123` opens a div with that class instead of staying a
  paragraph (markup-carve/carve-rs#1393); `::: >` spells a block quote with no
  marker column, and its closing fence takes a caption
  (markup-carve/carve-rs#1399, markup-carve/carve-rs#1411); reference and
  footnote labels differing only in ASCII whitespace resolve to one definition
  (markup-carve/carve-rs#1397); and `{align=left|right|center}` on an element
  whose `align` means text alignment renders a CSS declaration rather than the
  deprecated presentational attribute (markup-carve/carve-rs#1412).
  `Carve.to_carve` also writes one space after a definition separator
  (markup-carve/carve-rs#1426) (#98).
- The final release pin moves from `0c54d2ea` to the released carve-rs 0.1.4
  (`2e9c43f2`). This closes every declared spec-drift window: link and
  abbreviation definitions below a definition body's column follow the same
  folding rule, a comment in a footnote body leaves no blank line behind, the
  continuation marker's column gate reaches every container, an empty
  description body writes the `{empty}` sentinel, citation items are typed and
  positioned, and paragraph block-image promotion is published on the AST.
- The stale pin is what made this gem the only implementation failing PART 12
  conformance in markup-carve/carve#1451 - a binding has no vote of its own, and
  this one was voting with an engine 28 commits behind (#82). It recurred within
  two days, on three documents and a pin one day old, because nothing in this
  repository compares the tree this gem produces against the engine's own (#84).
  It recurred again the next day, on one document, with that comparison still
  unmerged (#86) and the pin 18 commits behind (#87). It recurred twice more
  inside this window: at 39 commits behind, still carrying the PART 12 §4
  extent defect (#89, #91), and again on a ruling only the tree can see,
  which a byte-for-byte HTML comparison cannot detect (#93).

### Added

- `Carve.from_html(source, mode: :safe)` and `Carve.from_markdown(source)`
  import an existing document into canonical Carve (#92). Both return the
  shared migration shape `{value:, report:}`: `value` is the Carve source, and
  `report` carries `diagnostics`, each with `code`, `message`, `severity` and,
  where the engine placed one, `path`. `from_html` takes `:safe`, `:semantic`
  or `:roundtrip` and reports back the `mode` and `adapter` it ran with; any
  other mode raises `ArgumentError`. `from_markdown` reports
  `source_format: "markdown"` and diagnoses nothing.
- `Carve.to_markdown`, `to_plain_text`, `to_ansi` and `to_carve`, so every core
  render target the embedded engine already understood is reachable from Ruby
  (#88). `Carve.to_html` and the AST entry points are unchanged.

## [0.1.1] - 2026-08-18

Everything below is the delta from `v0.1.0`, which is the only version a
reader can be upgrading from. The engine pin moved seven times inside this
window and lands on carve-rs `0.1.3` (`a33c42ad`); the intermediate revisions
are not listed, because no release ever shipped them.

### Security

- **A list-valued URL attribute is probed at every candidate, not at its head**
  (PART 9 §25, markup-carve/carve#1320). The sanitizer read only the value's
  leading scheme, which vouches for the whole value only where the whole value
  is one URL, so `srcset="safe.png 1x, javascript:alert(1) 2x"` passed on its
  second entry. `srcset`, `imagesrcset`, `ping` and `attributionsrc` are now
  split into tokens and every candidate is read, and any hit blanks the whole
  value. The engine embedded in `0.1.0` predates the fix, so the gem published
  on 2026-07-12 carries the defect.

### Added

- **`Carve.parse` publishes source positions.** Every block node the engine can
  place carries `pos` with `startLine`, `endLine`, `startColumn`, `endColumn`,
  `startOffset` and `endOffset`, as PART 12 §4 spells it: lines and columns
  1-based, offsets 0-based, counted in Unicode codepoints, `endColumn` and
  `endOffset` exclusive. A node whose span the engine could not determine has
  no `pos` key at all rather than one holding placeholder numbers - an absent
  position is a fact a consumer can act on, an invented one is not. Inline
  nodes do not carry positions yet (markup-carve/carve-rs#333).

- **`Carve.to_html(source, sections: false)` renders headings without the
  `<section>` wrapper** (#36, PART 9 §13). The id goes back on the `<h*>`
  alongside its other attributes and the blocks that would have been section
  children stay siblings. Default `true`, so existing output is unchanged. The
  wrapper is the one output change that breaks a site whose source migrated
  cleanly: CSS and JS assuming rendered blocks are direct children of the
  content container stop matching once a `<section>` sits in between.

- **Every extension the engine registers is reachable from Ruby.**
  `Carve::EXTENSIONS` lists 31 names instead of 15, adding glossary, index,
  table-of-contents placement (`::: toc`), heading numbers, heading references,
  heading level shift, code groups, tabs, the img fence, color swatches, smart
  quotes, and the remaining fenced-render presets (PlantUML, D2, WaveDrom,
  Vega-Lite, ABC). The list comes from the engine's registry rather than being
  typed out in the native binding and again in `lib/carve.rb`. Canonical names
  are the engine's kebab-case keys; snake_case spellings and the short aliases
  (`:math`, `:permalinks`, `:mermaid`, `:dot`, `:chart`, `:toc`) still work.

- **Composite figures** (PART 9 §4c). A **bare** `::: figure` fence is no longer
  a generic container: it is one figure of ordered panels, rendering
  `<figure class="carve-figure-group">` around a
  `<div class="carve-figure-panels">` whose members are each a
  `<figure class="carve-figure-panel">`, and a `^ ` line following the closer
  becomes the group's `<figcaption>` instead of an ordinary paragraph. A fence
  carrying a title or a `[label]` keeps the old shape, so a document that named
  its figure divs renders as before. `Carve.parse` publishes the group as a new
  `figure_group` node type.

### Changed

- **Breaking (`Carve.parse`): the published tree now matches the reference
  shape.** A tree from this binding did not interoperate with carve-js or
  carve-php, so several names and the root's shape moved at once:

  | was | now |
  |---|---|
  | `critic_insert` / `critic_delete` / `critic_substitute` | `insert` / `delete` / `substitution` |
  | `footnote` (both forms) | `footnote_ref` / `inline_footnote` |
  | `ref_id` | `refId` |
  | `footnote_defs` | `footnoteDefs` |
  | `source_len` | `srcByteLength` |
  | `emoji` | `symbol` (and it carries `attrs`) |

  The root now carries exactly `type`, `children` and `srcByteLength`.
  Frontmatter and footnote definitions are block nodes in `children` rather
  than root fields, which PART 12 §7 requires: a root field cannot carry the
  position §4 requires of every node, and both are source an editor navigates
  to (markup-carve/carve#411, markup-carve/carve#418). Frontmatter is the first child, carrying `format`
  and **raw** `content` - not parsed key/values, which could not represent a
  `---toml` block at all. Anything reading `ast[:frontmatter]` or
  `ast[:footnoteDefs]` breaks.

- **Breaking (`Carve.parse`): three constructs became their own node types.** A
  backslash escape is `{"type":"escaped_text","value":"-"}` instead of being
  folded into surrounding text - the backslash carries intent the character does
  not, since an author writes `\-\-` precisely so a consumer will not render an
  en dash (markup-carve/carve#350). A `::: |` fence is `line_block` instead of a `div` with a
  `.line-block` class, because inside it every newline is a hard break and a
  class alone could not say which one a node was (markup-carve/carve#359). A block
  extension's `summary` is a list of inline nodes rather than a plain string,
  matching the admonition `title` shape. Definition lists publish
  `definition_term` and `definition_description` nodes
  (markup-carve/carve-rs#374).

  These are additive for a consumer with a default branch and a compile error
  for one without.

- **Delimited inline comments carried in from the engine.** `{% … %}` is an
  inline comment that ends at its closer, alongside the trailing `%%` form that
  runs to the end of its inline run (PART 9 §21a). Both render nothing; in
  `Carve.parse` they are the same `comment` node, told apart by a `delimited`
  field, because the two spell different documents and a writer has to
  reproduce the one that was written.

- **Language changes carried in from the engine.** Superscript and subscript are
  braced-only - bare `^x^` and `,x,` are literal text, the markup is `{^x^}` and
  `{,x,}`. The `:name:` symbol inline was added, with a leading word-boundary
  guard so `a:b:c`, `10:30:` and `me@example.com` stay literal. Compact semantic
  spans arrived: `[Tab]{kbd}` renders `<kbd>Tab</kbd>`, with `abbr`, `time` and
  `kbd` in core and `samp`, `var`, `cite` and `dfn` behind the `semantic-span`
  extension.

  Every `<th>` carries a `scope` - `col` in the header run, `row` for a
  `|=` cell in a body row. A cell's attribute block binds after its kind and
  alignment markers, so a `{...}` following a cell's `=` marker is read as
  attributes rather than rendered as cell text. A mandatory base class merges
  into the author's class slot at its authored position rather than leading it,
  so `:widget[x]{#i .c}` keeps `id` first.

- **Rendering corrections carried in from the engine.** A block-attribute line
  reaches the nested list it was written for, and a flush-left attribute line is
  read as attributes rather than as paragraph text. A figure group holds its
  panels directly. A table's sections and rows keep the attributes they have a
  slot for. A code block resolves the no-break-space sentinel instead of
  emitting it. A fence opened inside a
  container keeps that container open, so a boundary line, a list marker at the
  content column and a closed fence's residue land where PART 9 §24 puts them
  rather than folding into the code text. A lazy line folded into a container
  leaves it open. A caption attaches across at most one blank line, so two blank
  lines detach it and the image stays an image. A definition body is an
  indented-block collector, so a line below its column ends it. A heading with
  no `<section>` wrapper renders the author's attributes first and the generated
  id last. A frontmatter block whose opener named no format is written back as
  `---yaml`, and a blank line inside a fenced block under a footnote definition
  or a definition-list description is written empty rather than indented.

  Reference resolution reaches three places it used to stop short of: a
  reference inside an inline note, a critic insertion or a critic deletion
  resolves against the document's definitions; a footnote inside an unresolved
  reference stays a footnote rather than being swallowed by the failed
  reference; and a reference tail no longer seals its own link text, so the
  text a reference link carries survives the frame that resolves it.

  For `Carve.parse` specifically: a nested link and an autolink stay nodes and
  the renderers unwrap them; a collapsed reference publishes the label it
  resolves by; a heading's derived display text clones the heading's nodes
  instead of re-rendering them, so an escaped character in a heading reaches the
  label; and `attrs.keyValues` is published in the author's source order, the
  same order the sibling `attrs.order` field states.


## [0.1.0] - 2026-07-12

### Added

- Initial release: `Carve.to_html` exposes the carve-rs engine as a native
  Ruby extension (magnus + rb-sys), with the full extension/option surface,
  the static/print render mode, and pluggable diagram/math renderers.
- `Carve.parse` returns the full parse tree as symbol-keyed Ruby Hashes and
  Arrays (every AST node type is covered), enabling custom renderers such as
  [carve-hexapdf](https://github.com/markup-carve/carve-hexapdf).

[Unreleased]: https://github.com/markup-carve/carve-rb/compare/v0.1.12...HEAD
[0.1.12]: https://github.com/markup-carve/carve-rb/compare/v0.1.11...v0.1.12
[0.1.11]: https://github.com/markup-carve/carve-rb/compare/v0.1.10...v0.1.11
[0.1.10]: https://github.com/markup-carve/carve-rb/compare/v0.1.9...v0.1.10
[0.1.9]: https://github.com/markup-carve/carve-rb/compare/v0.1.8...v0.1.9
[0.1.8]: https://github.com/markup-carve/carve-rb/compare/v0.1.7...v0.1.8
[0.1.7]: https://github.com/markup-carve/carve-rb/compare/v0.1.6...v0.1.7
[0.1.6]: https://github.com/markup-carve/carve-rb/compare/v0.1.5...v0.1.6
[0.1.5]: https://github.com/markup-carve/carve-rb/compare/v0.1.4...v0.1.5
[0.1.4]: https://github.com/markup-carve/carve-rb/compare/v0.1.3...v0.1.4
[0.1.3]: https://github.com/markup-carve/carve-rb/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/markup-carve/carve-rb/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/markup-carve/carve-rb/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/markup-carve/carve-rb/releases/tag/v0.1.0
