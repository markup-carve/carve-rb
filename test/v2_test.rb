# frozen_string_literal: true

require "minitest/autorun"
require "carve"
require "tmpdir"

class CarveV2Test < Minitest::Test
  def test_render_uses_the_json_boundary_c2_t_010
    assert_equal "<p>Hi <strong>there</strong></p>", Carve.to_html("Hi *there*")
    assert_equal Carve.to_html("Hi"), Carve.call("render", source: "Hi").fetch("html")
  end

  def test_021_arrow_spellings_and_long_arrow_kinds
    assert_equal "<p>&lt;=&gt; ⇔</p>", Carve.to_html("<=> <==>")
    source = "---> <--- <---> ===> <=== <===>"
    assert_equal "<p>⟶ ⟵ ⟷ ⟹ ⟸ ⟺</p>", Carve.to_html(source)
    nodes = Carve.parse(source).fetch(:children).first.fetch(:children)
    assert_equal %w[
      long_rightwards_arrow long_leftwards_arrow long_left_right_arrow
      long_rightwards_double_arrow long_leftwards_double_arrow long_left_right_double_arrow
    ], nodes.select { |node| node[:type] == "smart_punctuation" }.map { |node| node[:kind] }
  end

  def test_raw_html_defaults_to_escaped_u_076
    source = "```=html\n<b>trusted</b>\n```\n"
    refute_includes Carve.to_html(source), "<b>trusted</b>"
    assert_includes Carve.to_html(source, raw_html: true), "<b>trusted</b>"
    refute_includes Carve.to_html(source, raw_html: true, safe: true), "<b>trusted</b>"
  end

  def test_url_policy_keeps_the_secure_default_c2_h_082
    assert_equal '<p><a href="">bad</a></p>', Carve.to_html('[bad](javascript:alert(1))')
  end

  def test_render_mode_profile_symbols_and_sections_reach_the_engine_c2_t_005
    assert_equal '<h1 id="Hi">Hi</h1>', Carve.to_html('# Hi', sections: false)
    assert_equal '<p>Ship 🚀</p>', Carve.to_html('Ship :rocket:', symbols: { rocket: '🚀' })
    assert_raises(Carve::EngineError) { Carve.to_html('Hi', profile: :unknown) }
    assert_raises(Carve::EngineError) { Carve.to_html('Hi', symbols: { rocket: 1 }) }
  end

  def test_parse_and_encode_tree_c2_t_005
    tree = Carve.parse("# Title")
    assert_kind_of Hash, tree
    assert_equal tree, Carve.parse_with_diagnostics("# Title").fetch(:tree)
    json = Carve.call("encodeTree", tree: Carve.call("parse", source: "# Title").fetch("tree")).fetch("json")
    assert_kind_of Hash, Carve.call("decodeTree", json: json).fetch("tree")
    assert_equal({}, Carve.call("validateTree", tree: Carve.call("parse", source: "# Title").fetch("tree")))
    refute Carve.parse("# Title", positions: false).fetch(:children).first.key?(:pos)
    refute Carve.parse_with_diagnostics("# Title", positions: false).fetch(:tree)
               .fetch(:children).first.key?(:pos)
  end

  def test_parse_keeps_symbol_keys_and_engine_errors
    tree = Carve.parse("# Title")
    assert_equal "document", tree.fetch(:type)
    assert_equal "heading", tree.fetch(:children).first.fetch(:type)
    assert_equal "document", Carve.call("parse", source: "# Title").fetch("tree").fetch("type")

    error = assert_raises(Carve::EngineError) { Carve.parse("Hi", unknown_option: true) }
    assert_equal "CarveOptionError", error.name
    assert_equal "usage", error.category
    assert_equal 2, error.status
  end

  def test_default_parse_matches_the_public_tree_for_different_constructs
    sources = [
      "# Title\n\nA /paragraph/ with [link](/path).\n",
      "- one\n- two\n",
      "|= Name |= Qty |\n| Apple | 2 |\n",
      "```ruby\nputs 1\n```\n",
      "> A quote\n> with two lines\n",
      "Text[^note]\n\n[^note]: A note\n"
    ]
    sources.each do |source|
      public_tree = Carve.call("parse", source: source).fetch("tree")
      assert_equal Carve.send(:symbolize, public_tree), Carve.parse(source)
    end
  end

  def test_html_target_uses_the_writer_registry_c2_t_005
    assert_equal "<p>Hi</p>", Carve.write("Hi", target: "html")
  end

  def test_lint_returns_v2_diagnostics_c2_t_020
    assert_kind_of Array, Carve.lint("Text")
    assert_kind_of Array, Carve.call("lint", source: "Text").fetch("diagnostics")
    assert_equal "broken-fragment-link", Carve.lint("[x](#missing)").first.fetch(:code)
  end

  def test_invalid_options_preserve_the_c2_t_040_error_fields
    error = assert_raises(Carve::EngineError) { Carve.to_html("Hi", mode: :unknown) }
    assert_equal "CarveOptionError", error.name
    assert_equal "usage", error.category
    assert_equal 2, error.status
  end

  def test_json_boundary_accepts_source_bytes_c2_b_218
    result = Carve.call("render", source_bytes: [72, 105])
    assert_equal "<p>Hi</p>", result.fetch("html")
  end

  def test_markdown_import_reads_gfm
    result = Carve.from_markdown("*x*")
    assert_equal "/x/\n", result.fetch("source")
    assert_equal "document", result.fetch("tree").fetch("type")
  end

  def test_from_markdown_keeps_gfm_tables
    source = "| a |\n|---|\n| b |\n"
    assert_equal Carve.call("importDocument", source: source, from: "gfm"), Carve.from_markdown(source)
    assert_includes Carve.from_markdown(source).fetch("source"), "|="
  end

  def test_import_document_takes_the_engine_formats
    %w[html markdown gfm djot].each do |format|
      expected = Carve.call("importDocument", source: "*em*\n", from: format)
      assert_equal expected, Carve.import_document("*em*\n", from: format)
    end
    error = assert_raises(Carve::EngineError) { Carve.import_document("x", from: "rtf") }
    assert_match(/rtf/, error.message)
  end

  def test_legacy_provenance_and_debug_calls_report_the_02_upgrade_boundary
    assert_raises(ArgumentError) { Carve.read_stamp("Text") }
    assert_raises(ArgumentError) { Carve.needs_review?("Text") }
    assert_raises(ArgumentError) { Carve.decision_trace("Text") }
  end

  REGION_DOC = "intro\n%% #region setup\none\ntwo\n%% #endregion\n// #region code\nx\n// #endregion\n"

  def test_select_include_region_returns_the_content_lines
    assert_equal 3..4, Carve.select_include_region(REGION_DOC, "setup", mode: :carve)
    assert_equal 3..4, Carve.select_include_region(REGION_DOC, "setup")
    assert_equal 3..4, Carve.select_include_region(REGION_DOC, :setup, mode: "code")
    assert_equal 7..7, Carve.select_include_region(REGION_DOC, "code", mode: :code)
    assert_equal 2..1, Carve.select_include_region("%% #region e\n%% #endregion\n", "e", mode: :carve)
    assert_equal 3..4, Carve.select_include_region("\xFF\n#{REGION_DOC.lines.drop(1).join}".b, "setup")
  end

  def test_select_include_region_raises_with_the_rule_id
    [
      [REGION_DOC, "code", :carve],
      [REGION_DOC, "missing", :code],
      ["%% #region a\nx\n", "a", :carve],
      ["%% #region a\n%% #endregion\n%% #region a\n%% #endregion\n", "a", :code],
    ].each do |source, name, mode|
      error = assert_raises(Carve::IncludeRegionError) { Carve.select_include_region(source, name, mode: mode) }
      assert_equal "include-region-invalid", error.rule
      assert_kind_of ArgumentError, error
      assert_includes error.message, name.inspect
    end
    error = assert_raises(ArgumentError) { Carve.select_include_region(REGION_DOC, "setup", mode: :markdown) }
    assert_match(/mode must be/, error.message)
  end

  def test_html_import_mode_is_removed_c2_m_008
    error = assert_raises(ArgumentError) { Carve.from_html("<p>x</p>", mode: :raw) }
    assert_match(/modes were removed/, error.message)
  end

  def test_render_with_diagnostics_c2_t_020
    result = Carve.render_with_diagnostics("Hi")
    assert_equal "<p>Hi</p>", result.fetch(:html)
    assert_kind_of Array, result.fetch(:diagnostics)
  end

  def test_include_resolver_reports_dependencies_c2_t_022
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(page, "{{ child.crv }}")
      File.write(File.join(root, "child.crv"), "Child text.")
      result = Carve.to_html_with_includes("{{ child.crv }}", root: root, source_path: page)
      assert_includes result.fetch(:value), "Child text."
      assert_equal "child.crv", result.fetch(:dependencies).first.fetch(:path)
      tree = Carve.parse_with_includes("{{ child.crv }}", root: root, source_path: page).fetch(:value)
      assert_equal "include", tree.fetch(:children).first.fetch(:type)
    end
  end

  def test_include_byte_budget_reports_a_c2_n_065_diagnostic
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(page, "{{ child.crv }}")
      File.write(File.join(root, "child.crv"), "Child text.")
      result = Carve.to_html_with_includes("{{ child.crv }}", root: root,
                                           source_path: page, max_bytes: 1)
      assert_includes result.fetch(:warnings).map { |row| row.fetch(:code) }, "include-budget"
      refute_includes result.fetch(:value), "Child text."
    end
  end

  def test_max_count_lowers_the_include_cap_on_every_path
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      source = "{{ a.crv }}\n\n{{ b.crv }}\n"
      File.write(page, source)
      File.write(File.join(root, "a.crv"), "First text.")
      File.write(File.join(root, "b.crv"), "Second text.")
      paths = { root: root, source_path: page }

      full = Carve.to_html_with_includes(source, **paths, max_count: 5000)
      assert_includes full.fetch(:value), "Second text."
      capped = Carve.to_html_with_includes(source, **paths, max_count: 1)
      assert_includes capped.fetch(:value), "First text."
      refute_includes capped.fetch(:value), "Second text."
      assert_includes capped.fetch(:warnings).map { |row| row.fetch(:code) }, "include-budget"
      refute_includes Carve.lint(source, **paths).map { |row| row.fetch(:code) }, "include-budget"
      assert_includes Carve.lint(source, **paths, max_count: 1).map { |row| row.fetch(:code) }, "include-budget"

      includes = { root: root, file: "page.crv", count: 1 }
      hosted = Carve.to_html(source, includes: includes, transforms: [->(tree) { tree }])
      assert_equal Carve.to_html(source, includes: includes), hosted
      assert_raises(ArgumentError) do
        Carve.to_html(source, includes: includes.merge(count: -1), transforms: [->(tree) { tree }])
      end
    end
  end

  def test_source_writer_c2_w_035
    assert_equal "= Hi\n", Carve.to_carve("# Hi")
    assert_equal "= Hi\n", Carve.call("format", source: "# Hi").fetch("source")
  end

  def test_source_writer_aligns_tables_on_request
    source = "| a | longer |\n| b | c |\n"
    assert_equal source, Carve.to_carve(source)
    assert_equal "| a | longer |\n| b | c      |\n", Carve.to_carve(source, align_tables: true)
  end

  def test_include_writer_returns_markdown
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(page, "Text")
      result = Carve.render_with_includes("Text", root: root, source_path: page,
                                          target: "markdown")
      assert_equal "Text\n", result.fetch(:value)
      assert_empty result.fetch(:warnings)
    end
  end

  def test_markdown_plain_and_ansi_writers_return_output
    assert_equal "Hi\n", Carve.to_markdown("Hi")
    assert_equal "Hi\n", Carve.to_plain_text("Hi")
    assert_equal "Hi\n", Carve.to_ansi("Hi")
  end

  def test_html_import_c2_t_005
    result = Carve.from_html("<p>Hello <strong>world</strong></p>")
    assert_equal "Hello *world*\n", result.fetch("source")
    assert_equal "document", result.fetch("tree").fetch("type")
    assert_equal [], result.fetch("diagnostics")
  end

  def test_html_import_table_with_a_width_gap
    result = Carve.from_html('<table id="t"><colgroup><col><col style="width:30%"></colgroup><tr><td>a</td><td>b</td></tr></table>')
    assert_equal "{#t}\n| a | b |\n", result.fetch("source")
    assert_equal ["field-unspellable"], result.fetch("diagnostics").map { |diagnostic| diagnostic.fetch("code") }
  end

  def test_standard_extensions_c2_x_039
    assert_includes Carve::EXTENSIONS, "carve.tabs"
    source = "::: tabs\n::: tab {title=A}\nx\n:::\n:::\n"
    expected = Carve.call("render", source: source,
                          options: { extensions: ["carve.tabs"], renderers: { "carve.tabs" => "standard" } }).fetch("html")
    assert_equal expected, Carve.to_html(source, extensions: ["carve.tabs"], renderers: { "carve.tabs" => :standard })
    assert_equal "<p>Page</p>", Carve.to_html_with_extensions(":wiki[Page]", ["carve.wiki"])
  end

  def test_navigation_extensions_are_listed_and_selectable
    names = %w[carve.autolink carve.externalLinks carve.headingNumbers carve.headingPermalinks carve.headingReference carve.linkPolicy carve.toc carve.tocPlacement]
    names.each do |name|
      assert_includes Carve::EXTENSIONS, name
      assert_equal "<p>Hi</p>", Carve.to_html("Hi", extensions: [name])
    end
  end

  def test_every_diagram_and_inline_term_extension_is_listed
    source = "``` dot\na\n```\n\n``` puml\nb\n```\n\n:term[x] :index[y]\n"
    { "carve.fencedRender.dot" => '<pre class="graphviz" role="img" aria-label="graphviz">a</pre>',
      "carve.fencedRender.puml" => '<pre class="plantuml" role="img" aria-label="plantuml">b</pre>',
      "carve.term" => '<span class="term">x</span>',
      "carve.indexTerm" => '<span class="index-term"></span>' }.each do |name, html|
      assert_includes Carve::EXTENSIONS, name
      assert_includes Carve.to_html(source, extensions: [name], renderers: { name => "standard" }), html
      assert_raises(Carve::ExtensionUnavailable) do
        Carve.to_html(source, extensions: [name], renderers: { name => ->(_node) { "" } })
      end
    end
  end

  def test_table_chart_draws_a_chart_with_and_without_callbacks
    source = "{chart=bar}\n|= Month |= Sales |\n| Jan | 3 |\n| Feb | 5 |\n"
    chart = { extensions: ["carve.tableChart"], renderers: { "carve.tableChart" => "standard" } }
    assert_includes Carve::EXTENSIONS, "carve.tableChart"
    refute_includes Carve.to_html(source), "chart-figure"
    html = Carve.to_html(source, **chart)
    assert_includes html, '{"type":"bar","data":{"labels":["Jan","Feb"],"datasets":[{"label":"Sales","data":[3,5]}]}}'
    assert_includes html, "<table"
    # A Ruby callback for an unrelated name selects the native host.
    unused = { "ex.unused" => ->(_node) { "" } }
    assert_equal html, Carve.to_html(source, **chart, renderers: chart[:renderers].merge(unused))
  end

  def test_heading_shift_is_a_core_render_option
    # carve#6325 (C2-H-208): headingShift replaced the carve.headingLevelShift extension.
    refute_includes Carve::EXTENSIONS, "carve.headingLevelShift"
    begin
      Carve.to_html("x", heading_shift: 0)
    rescue Carve::EngineError => error
      raise unless error.message.include?("unknown option")
      skip "the pinned engine predates headingShift"
    end
    assert_includes Carve.to_html("= Chapter\n", heading_shift: 1), "<h2"
    assert_includes Carve.to_html("= Chapter\n", headingShift: 2), "<h3"
    assert_equal Carve.to_html("= Chapter\n"), Carve.to_html("= Chapter\n", heading_shift: 0)
    assert_raises(Carve::EngineError) { Carve.to_html("= Chapter\n", heading_shift: 6) }
  end

  def test_include_render_takes_the_core_render_options
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(page, "= Chapter\n")
      File.write(File.join(root, "child.crv"), "= Child\n")
      plain = Carve.to_html("= Chapter\n", heading_shift: 1)
      assert_equal plain, Carve.to_html_with_includes("= Chapter\n", root: root, source_path: page,
                                                                   heading_shift: 1).fetch(:value)
      assert_equal plain, Carve.render_with_includes("= Chapter\n", root: root, source_path: page,
                                                                  headingShift: 1).fetch(:value)
      included = Carve.to_html_with_includes("{{ child.crv }}", root: root, source_path: page,
                                             heading_shift: 2).fetch(:value)
      assert_includes included, "<h3>Child</h3>"
      markdown = Carve.render_with_includes("{{ child.crv }}", root: root, source_path: page,
                                            target: "markdown", heading_shift: 1).fetch(:value)
      assert_equal Carve.write("= Child\n", target: "markdown", heading_shift: 1), markdown
      assert_raises(Carve::EngineError) do
        Carve.to_html_with_includes("= Chapter\n", root: root, source_path: page, heading_shift: 6)
      end
      # headingShift is a render option, so the parse stage refuses it as Carve.parse does.
      assert_raises(Carve::EngineError) do
        Carve.parse_with_includes("= Chapter\n", root: root, source_path: page, heading_shift: 1)
      end
      assert_raises(ArgumentError) do
        Carve.parse_with_includes("= Chapter\n", root: root, source_path: page, includes: { root: "/" })
      end
    end
  end

  def test_lint_upgrade_turns_on_the_migration_notices_c2_w_156
    source = "a\n\n---\n"
    codes = ->(**options) { Carve.lint(source, **options).map { |row| row.fetch(:code) } }
    refute_includes codes.call, "thematic-break-spelling"
    refute_includes codes.call(upgrade: false), "thematic-break-spelling"
    assert_includes codes.call(upgrade: true), "thematic-break-spelling"
  end

  def test_style_lint_rules_are_opt_in_through_rules
    codes = ->(**opts) { Carve.lint("[click here](https://x.example)\n", **opts).map { |d| d[:code] } }
    refute_includes codes.call, "non-descriptive-link-text"
    assert_includes codes.call(rules: { "non-descriptive-link-text" => "on" }), "non-descriptive-link-text"
  end

  def test_code_and_div_openers_take_trailing_attributes
    assert_equal "<pre id=\"y\" class=\"x\"><code class=\"language-ruby\">puts 1\n</code></pre>",
                 Carve.to_html("```ruby {.x #y}\nputs 1\n```\n")
    assert_includes Carve.to_html("::: note {.a}\nhi\n:::\n"), "class=\"admonition note a\""
  end

  def test_engine_errors_keep_their_fields
    fields = lambda do |&call|
      error = assert_raises(Carve::EngineError, &call)
      %i[name option profile limit from suppressed_diagnostics].to_h { |name| [name, error.public_send(name)] }.compact
    end
    assert_equal({ name: "CarveInputError", profile: "minimal", limit: 10_000 },
                 fields.call { Carve.to_html("a" * 10_001, profile: "minimal") })
    assert_equal({ name: "ImportLimitError", option: "maxNodes", limit: 1, from: "html" },
                 fields.call { Carve.import_document("<p>hi</p>", max_nodes: 1) })
    assert_equal({ name: "CarveExportError", suppressed_diagnostics: 1 },
                 fields.call { Carve.write("{.tip}\nTea", target: "markdown", strict_losses: true, max_losses: 0) })
    error = assert_raises(Carve::EngineError) { Carve.to_carve("= \r") }
    assert_equal ["structure-unspellable"], error.diagnostics.map { |entry| entry["code"] }
  end

  def test_include_exports_read_the_profile_and_count_the_losses_they_leave_out
    Dir.mktmpdir do |root|
      File.write(File.join(root, "one.crv"), "= One\n")
      paths = { root: root, source_path: File.join(root, "book.crv") }
      source = "= Guide\n\n{{ one.crv }}\n"
      %w[markdown plain ansi].each do |target|
        tree = Carve.parse_with_includes(source, **paths).fetch(:value)
        written = Carve.call("write", tree: tree, target: target, options: { profile: "minimal" })
        result = Carve.render_with_includes(source, **paths, target: target, profile: :minimal)
        assert_equal written.fetch("output"), result.fetch(:value)
        refute_equal result, Carve.render_with_includes(source, **paths, target: target)
        capped = Carve.render_with_includes(source, **paths, target: target, profile: :minimal, max_losses: 0)
        assert_equal [[], result.fetch(:warnings).size], capped.values_at(:warnings, :suppressedWarnings)
      end
      assert_equal source, Carve.render_with_includes(source, **paths, target: "carve", profile: :minimal).fetch(:value)
    end
  end

  def test_every_listed_standard_extension_enables
    Carve::EXTENSIONS.each { |name| Carve.to_html("Hi", extensions: [name]) }
    html = Carve.to_html("::: details\nBody\n:::\n", extensions: ["carve.details"],
                                                     renderers: { "carve.details" => :standard })
    assert_includes html, "<details>"
    assert_raises(Carve::ExtensionUnavailable) do
      Carve.to_html("Hi", extensions: ["carve.mathBlock"], renderers: { "carve.mathBlock" => ->(node) { node } })
    end
  end

  def test_include_parse_reads_the_selected_extensions
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(page, ":wiki[Page]")
      tree = Carve.parse_with_includes(":wiki[Page]", root: root, source_path: page,
                                       extensions: ["carve.wiki"]).fetch(:value)
      assert_equal "inline_extension", tree.dig(:children, 0, :children, 0, :type)
      assert_equal Carve.parse(":wiki[Page]", extensions: ["carve.wiki"]).fetch(:children), tree.fetch(:children)
    end
  end

  def test_extension_refusals_c2_t_010
    error = assert_raises(Carve::EngineError) { Carve.to_html("Hi", extensions: [:math_block]) }
    assert_equal "CarveOptionError", error.name
    assert_raises(Carve::ExtensionUnavailable) do
      Carve.to_html("Hi", extensions: ["carve.tabs"], renderers: { "carve.tabs" => ->(node) { node } })
    end
    assert_raises(Carve::ExtensionUnavailable) { Carve.register_extension({}) }
    assert_raises(Carve::EngineError) { Carve.lint("Hi", extensions: ["no.such"]) }
  end

  def test_lint_reads_the_selected_extensions_c2_x_079
    assert_equal "broken-fragment-link", Carve.lint("[x](#missing)\n").first.fetch(:code)
    assert_empty Carve.lint("[x](#missing)\n", extensions: ["carve.tabs"])
  end

  def test_source_without_a_text_encoding_is_utf8_c2_b_218
    text = "é😀 [x](#m)"
    [text.b, text.dup.force_encoding("US-ASCII")].each do |source|
      assert_equal Carve.to_html(text), Carve.to_html(source)
      assert_equal Carve.parse(text), Carve.parse(source)
      assert_equal Carve.lint(text), Carve.lint(source)
      assert_equal Carve.to_carve(text), Carve.to_carve(source)
      assert_equal Carve.from_markdown(text), Carve.from_markdown(source)
    end
    assert_equal "<p>é</p>", Carve.to_html("é".encode("ISO-8859-1"))
  end

  def test_ill_formed_source_keeps_offsets_of_the_original_bytes_c2_b_218
    ["a\xFFb", "a\xFFb".b].each do |source|
      assert_equal "<p>a\uFFFDb</p>", Carve.to_html(source)
      tree = Carve.parse(source)
      assert_equal 3, tree.fetch(:srcByteLength)
      assert_equal 3, tree.dig(:children, 0, :pos, :endOffset)
      assert_equal "a\uFFFDb\n", Carve.from_markdown(source).fetch("source")
    end
  end

  def test_trees_deeper_than_the_ruby_json_default_c2_a_171
    [50, 200].each do |depth|
      source = "#{'> ' * depth}deep\n"
      assert_equal source, Carve.to_markdown(source)
      tree = Carve.parse(source)
      json = Carve.call("encodeTree", tree: tree).fetch("json")
      assert_equal tree, JSON.parse(json, max_nesting: false, symbolize_names: true)
    end
  end

  def test_symbol_names_are_not_option_names_c2_h_101
    symbols = { foo_bar: "ME", "fooBar" => "you" }
    source = ":foo_bar: :fooBar:"
    assert_equal "<p>ME you</p>", Carve.to_html(source, symbols: symbols)
    assert_equal "<p>ME you</p>", Carve.render_with_diagnostics(source, symbols: symbols).fetch(:html)
    result = Carve.to_html_with_includes(source, root: Dir.pwd, source_path: File.join(Dir.pwd, "page.crv"),
                                                 symbols: symbols)
    assert_equal "<p>ME you</p>", result.fetch(:value)
  end

  def test_a_supplied_tree_keeps_its_extension_props
    tree = { type: "document", ast_version: "3.0",
             extensions: [{ name: "ex.note", version: "1", required: false, slots: ["my_slot"] }],
             children: [{ type: "block_extension", name: "ex.note", version: "1",
                          props: { foo_bar: { a_b: 1 } }, children: [], fallback: [],
                          slots: { my_slot: [{ type: "paragraph", children: [
                            { type: "link", href: "#a", children: [{ type: "text", value: "x" }],
                              attrs: { key_values: [["my_attr", "1"]] } }] }] } }] }
    note = JSON.parse(Carve.call("encodeTree", tree: tree).fetch("json")).dig("children", 0)
    assert_equal({ "foo_bar" => { "a_b" => 1 } }, note.fetch("props"))
    assert_equal({ "keyValues" => [["my_attr", "1"]] },
                 note.dig("slots", "my_slot", 0, "children", 0, "attrs"))
  end

  def test_a_supplied_tree_keeps_opaque_data_and_metadata_names
    link = { type: "link", href: "#a", children: [{ type: "text", value: "x" }],
             attrs: { key_values: [["my_attr", "1"]] } }
    tree = { type: "document", ast_version: "3.0",
             extensions: [{ name: "ex.note", version: "1", required: false, slots: [] }],
             metadata: { fields: { my_field: { kind: "inlines", value: [link] },
                                   my_map: { kind: "map", value: { a_b: { kind: "string", value: "y" } } } } },
             children: [{ type: "paragraph", children: [{ type: "text", value: "x" }],
                          data: { "ex.note" => { my_key: 1, myKey: 2 } } }] }
    encoded = JSON.parse(Carve.call("encodeTree", tree: tree).fetch("json"))
    assert_equal({ "ex.note" => { "my_key" => 1, "myKey" => 2 } }, encoded.dig("children", 0, "data"))
    fields = encoded.dig("metadata", "fields")
    assert_equal({ "keyValues" => [["my_attr", "1"]] }, fields.dig("my_field", "value", 0, "attrs"))
    assert_equal ["a_b"], fields.dig("my_map", "value").keys
  end

  def test_tree_patches_round_trip_author_names
    tree = lambda do |props, fields|
      { "type" => "document", "astVersion" => "3.0", "metadata" => { "fields" => fields },
        "extensions" => [{ "name" => "ex.note", "version" => "1", "required" => false, "slots" => [] }],
        "children" => [{ "type" => "block_extension", "name" => "ex.note", "version" => "1",
                         "props" => props, "children" => [], "fallback" => [] }] }
    end
    text = { "kind" => "string", "value" => "x" }
    before = tree.call({ "x" => 1 }, { "a" => text })
    after = tree.call({ "x" => 1, "item" => { "my_key" => 1 } },
                      { "a" => text, "my_map" => { "kind" => "map", "value" => { "b_c" => text } } })
    patch = Carve.call("diffTree", a: before, b: after).fetch("patch")
    assert_equal after, Carve.call("applyPatch", tree: before, patch: patch).fetch("tree")
    reversible = Carve.call("createReversibleTreePatch", a: before, b: after).fetch("patch")
    assert_equal after, Carve.call("applyReversibleTreePatch", tree: before, patch: reversible,
                                                               direction: "forward").fetch("tree")
    node = { type: "heading", level: 1, children: [], attrs: { key_values: [["my_attr", "1"]] } }
    added = Carve.call("applyPatch", tree: before, patch: [{ op: "add", path: "/children/1", value: node }])
    assert_equal [["my_attr", "1"]], added.dig("tree", "children", 1, "attrs", "keyValues")
  end

  def test_patch_paths_tell_author_names_from_engine_members
    text = { "kind" => "string", "value" => "x" }
    doc = ->(fields) { { "type" => "document", "astVersion" => "3.0", "metadata" => { "fields" => fields }, "children" => [] } }
    before = doc.call({ "a" => text })
    %w[plain symbols vocabulary payload value slots fields].each do |name|
      link = { type: "link", href: "#a", children: [{ type: "text", value: "x" }], attrs: { key_values: [["k", "1"]] } }
      patch = [{ op: "add", path: "/metadata/fields/#{name}", value: { kind: "inlines", value: [link] } }]
      added = Carve.call("applyPatch", tree: before, patch: patch).dig("tree", "metadata", "fields", name)
      assert_equal [["k", "1"]], added.dig("value", 0, "attrs", "keyValues")

      after = doc.call({ "a" => text, name => { "kind" => "map", "value" => { "b_c" => text } } })
      patch = Carve.call("diffTree", a: before, b: after).fetch("patch")
      assert_equal after, Carve.call("applyPatch", tree: before, patch: patch).fetch("tree")
    end
  end

  def test_patch_operations_take_symbol_values
    operation = Carve.send(:stringify, [{ op: :add, path: "/children/0", value: { type: :paragraph, children: [] } }])
    assert_equal [{ "op" => "add", "path" => "/children/0", "value" => { "type" => "paragraph", "children" => [] } }],
                 operation
  end

  def test_patch_operations_convert_each_key_once
    counts = Hash.new(0)
    keys = %w[path value].to_h do |name|
      key = Object.new
      key.define_singleton_method(:to_s) { counts[name] += 1; name }
      [name, key]
    end
    tree = { type: "document", ast_version: "3.0", children: [] }
    patch = [{ op: "add", keys["path"] => "/children/0", keys["value"] => { type: "paragraph", children: [] } }]
    added = Carve.call("applyPatch", tree: tree, patch: patch)
    assert_equal "paragraph", added.dig("tree", "children", 0, "type")
    assert_equal({ "path" => 1, "value" => 1 }, counts)
  end

  def test_a_supplied_tree_keeps_extension_payloads
    payload = [{ "format" => "json", "value" => { "item" => { "my_key" => 1, "myKey" => 2 } } }]
    tree = { type: "document", ast_version: "3.0",
             extensions: [{ name: "ex.note", version: "1", required: false, slots: [] }],
             children: [{ type: "block_extension", name: "ex.note", version: "1",
                          payload: payload, children: [], fallback: [] }] }
    assert_equal payload, JSON.parse(Carve.call("encodeTree", tree: tree).fetch("json")).dig("children", 0, "payload")
  end

  def test_request_fields_take_snake_case_names
    result = Carve.call("render", source: "Hi", host: { limits: { snippet_depth: 10 } })
    assert_equal "<p>Hi</p>", result.fetch("html")
  end

  def test_write_parses_with_the_selected_extensions
    options = { extensions: ["carve.wiki"] }
    assert_equal Carve.to_html(":wiki[Page]", **options), Carve.write(":wiki[Page]", target: :html, **options)
    assert_equal "<p>Page</p>", Carve.write(":wiki[Page]", target: :html, **options.transform_keys(&:to_s))
  end

  def test_include_exports_apply_the_url_policy
    source = "[x](http://x)"
    paths = { root: Dir.pwd, source_path: File.join(Dir.pwd, "page.crv") }
    policy = { url_policy: { allow: ["https"] } }
    %i[markdown plain ansi].each do |target|
      assert_equal Carve.write(source, target: target, **policy),
                   Carve.render_with_includes(source, target: target, **paths, **policy).fetch(:value)
    end
    assert_equal "[x]()\n", Carve.render_with_includes(source, target: :markdown, **paths, **policy).fetch(:value)
    error = assert_raises(Carve::EngineError) do
      Carve.render_with_includes(source, target: :markdown, strict_losses: true, **paths, **policy)
    end
    assert_match(/destination-denied/, error.message)
    assert_equal "#{source}\n", Carve.render_with_includes(source, target: :carve, **paths, **policy).fetch(:value)
  end

  def test_include_exports_keep_the_expansion_diagnostics
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(File.join(root, "child.crv"), "Child text.")
      %i[carve markdown plain ansi].each do |target|
        result = Carve.render_with_includes("{{ child.crv }}", root: root, source_path: page,
                                                               target: target, max_bytes: 1)
        assert_includes result.fetch(:warnings).map { |row| row.fetch(:code) }, "include-budget"
      end
    end
  end

  def test_include_parse_takes_the_positions_option
    paths = { root: Dir.pwd, source_path: File.join(Dir.pwd, "page.crv") }
    refute Carve.parse_with_includes("# Hi", **paths, positions: false).dig(:value, :children, 0).key?(:pos)
    [true, nil].each do |positions|
      assert Carve.parse_with_includes("# Hi", **paths, positions: positions).dig(:value, :children, 0).key?(:pos)
    end
  end

  def test_the_gem_packages_the_docs_its_readme_links
    root = File.expand_path("..", __dir__)
    files = Dir.chdir(root) { Gem::Specification.load("carve.gemspec").files }
    links = File.read(File.join(root, "README.md"), encoding: "UTF-8").scan(%r{\]\((docs/[^)#]+)}).flatten
    refute_empty links
    assert_empty links - files
  end

  def test_unresolved_include_loss_names_its_file
    Dir.mktmpdir("carve-rb-v2-") do |root|
      page = File.join(root, "page.crv")
      File.write(page, "{{ missing.crv }}")
      result = Carve.to_html_with_includes("{{ missing.crv }}", root: root, source_path: page)
      loss = result.fetch(:warnings).find { |row| row.fetch(:code) == "include-unresolved" }
      assert_equal 'Include "missing.crv" could not be resolved.', loss.fetch(:message)
    end
  end
end
