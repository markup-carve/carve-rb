# frozen_string_literal: true

require "minitest/autorun"
require "weakref"
require_relative "../lib/carve"

class NativeHostTest < Minitest::Test
  def note_tree
    { "type" => "document", "astVersion" => "3.0",
      "extensions" => [{ "name" => "ex.note", "version" => "1", "required" => false, "slots" => [] }],
      "children" => [{ "type" => "block_extension", "name" => "ex.note", "version" => "1",
                       "children" => [], "fallback" => [{ "type" => "paragraph", "children" => [
                         { "type" => "text", "value" => "fallback" }] }] }] }
  end

  def test_native_host_takes_heading_shift
    keep = ->(tree) { tree }
    assert_equal Carve.to_html("= Guide\n", heading_shift: 1),
                 Carve.to_html("= Guide\n", heading_shift: 1, transforms: [keep])
    assert_raises(ArgumentError) { Carve.to_html("= Guide\n", heading_shift: 6, transforms: [keep]) }
  end

  def test_native_host_reads_an_empty_url_policy_as_the_default
    keep = ->(tree) { tree }
    source = "[a](javascript:alert(1)) [b](https://x.example)\n"
    expected = Carve.to_html(source, url_policy: {})
    assert_equal Carve.to_html(source), expected
    assert_equal expected, Carve.to_html(source, url_policy: {}, transforms: [keep])
    assert_raises(ArgumentError) do
      Carve.to_html(source, url_policy: { allow: ["https"], deny: ["javascript"] }, transforms: [keep])
    end
  end

  def test_native_host_refuses_a_renderer_of_a_disabled_extension
    keep = ->(tree) { tree }
    ["no.such", "carve.tabs"].each do |name|
      error = assert_raises(ArgumentError) do
        Carve.to_html("foo", renderers: { name => :standard }, transforms: [keep])
      end
      assert_match(/#{name} is not among the enabled extensions/, error.message)
    end
    assert_equal "<p>foo</p>", Carve.to_html("foo", extensions: ["carve.tabs"], transforms: [keep],
                                                    renderers: { "carve.tabs" => :standard })
  end

  def test_strict_losses_raise_with_callbacks_too
    source = "[x](javascript:a)"
    keep = ->(tree) { tree }
    renderers = { "ex.note" => ->(_node) { "" } }
    assert_raises(Carve::EngineError) { Carve.to_html(source, strict_losses: true) }
    [{ transforms: [keep] }, { renderers: renderers }].each do |callbacks|
      error = assert_raises(ArgumentError) { Carve.to_html(source, strict_losses: true, **callbacks) }
      assert_match(/destination-denied/, error.message)
      allowed = { strict_losses: true, allow_losses: ["destination-denied"] }
      assert_equal Carve.to_html(source), Carve.to_html(source, **allowed, **callbacks)
      assert_equal Carve.to_html(source), Carve.to_html(source, **callbacks)
      assert_equal "<p>x</p>", Carve.to_html("x", strict_losses: true, **callbacks)
    end
    result = Carve.render_with_host(source, options: { strict_losses: true }, transforms: [keep])
    assert_equal ["", "destination-denied"], [result.fetch("html"), result.dig("diagnostics", 0, "code")]
  end

  def test_native_host_takes_ill_formed_source_bytes
    offsets = nil
    transform = lambda do |tree|
      offsets = tree.dig("children", 0, "pos").values_at("startOffset", "endOffset")
      tree
    end
    assert_equal "<p>é\uFFFDb</p>", Carve.to_html("é\xFFb".b, transforms: [transform])
    assert_equal [0, 4], offsets
  end

  def test_callbacks_take_trees_deeper_than_the_json_defaults
    source = "#{'> ' * 200}deep\n"
    result = Carve.render_with_host(source, transforms: [->(tree) { tree }])
    assert_empty result.fetch("diagnostics")
    assert_equal Carve.to_html(source), result.fetch("html")

    tree = note_tree
    tree["extensions"][0]["slots"] = ["body"]
    quote = 150.times.inject({ "type" => "paragraph", "children" => [{ "type" => "text", "value" => "deep" }] }) do |child, _|
      { "type" => "block_quote", "children" => [child] }
    end
    tree["children"][0]["fallback"] = [quote]
    result = Carve.render_with_host("", tree: tree, renderers: { "ex.note" => lambda { |node|
      node.fetch("fallback") == [quote] ? "<aside>#{node.fetch('name')}</aside>" : "changed"
    } })
    assert_empty result.fetch("diagnostics")
    assert_equal "<aside>ex.note</aside>", result.fetch("html")
  end

  def test_heading_permalink_transform
    permalink = lambda do |tree|
      tree.fetch("children").each do |node|
        next unless node["type"] == "heading"
        ident = node.fetch("generatedId")
        node["attrs"] = { "id" => ident }
        node.fetch("children") << { "type" => "link", "href" => "##{ident}",
                                    "children" => [{ "type" => "text", "value" => "¶" }] }
      end
      tree
    end
    assert_equal "<section id=\"Guide\">\n  <h1>Guide<a href=\"#Guide\">¶</a></h1>\n</section>",
                 Carve.to_html("# Guide", transforms: [permalink])
  end

  def test_renderer_channels_and_failures
    renderer = ->(node) { "<aside>#{node.fetch('name')}</aside>" }
    result = Carve.render_with_host("", tree: note_tree, options: { mode: :static },
                                    renderers: { "ex.note" => { static: renderer } })
    assert_equal "<aside>ex.note</aside>", result.fetch("html")
    result = Carve.render_with_host("", tree: note_tree,
                                    renderers: { "ex.note" => { static: renderer } })
    assert_equal "<p>fallback</p>", result.fetch("html")
    result = Carve.render_with_host("", tree: note_tree,
                                    renderers: { "ex.note" => ->(_node) { raise "boom" } })
    assert_equal "<p>fallback</p>", result.fetch("html")
    assert_equal "extension-renderer-failed", result.fetch("diagnostics").first.fetch("code")
    result = Carve.render_with_host("# Guide", transforms: [->(_tree) { raise "boom" }])
    assert_equal Carve.to_html("# Guide"), result.fetch("html")
    assert_equal "extension-transform-failed", result.fetch("diagnostics").first.fetch("code")
    result = Carve.render_with_host("", tree: note_tree,
                                    renderers: { "ex.note" => ->(_node) { 42 } })
    assert_equal "extension-renderer-failed", result.fetch("diagnostics").first.fetch("code")
  end

  def test_repeated_renderer_nodes_keep_independent_callback_values
    tree = note_tree
    original = tree.fetch("children").first
    tree["children"] = [original, original.dup, original.merge("fallback" => [
      { "type" => "paragraph", "children" => [{ "type" => "text", "value" => "other" }] }
    ]), original.dup]
    seen = []
    renderer = lambda do |node|
      seen << node.fetch("fallback").first.fetch("children").first.fetch("value")
      node["fallback"] = []
      "<aside>#{seen.last}</aside>"
    end

    result = Carve.render_with_host("", tree: tree, options: { mode: :static },
                                    renderers: { "ex.note" => { static: renderer } })
    assert_equal %w[fallback fallback other fallback], seen
    assert_equal 4, result.fetch("html").scan("<aside>").length
    assert_empty result.fetch("diagnostics")
  end

  def test_inline_extension_renderer_receives_its_node
    node = { "type" => "inline_extension", "name" => "ex.inline", "version" => "1",
             "children" => [], "fallback" => [{ "type" => "text", "value" => "fallback" }] }
    tree = { "type" => "document", "astVersion" => "3.0",
             "extensions" => [{ "name" => "ex.inline", "version" => "1", "required" => false, "slots" => [] }],
             "children" => [{ "type" => "paragraph", "children" => [node] }] }
    result = Carve.render_with_host("", tree: tree,
                                    renderers: { "ex.inline" => ->(item) { "<b>#{item.fetch('name')}</b>" } })
    assert_equal "<p><b>ex.inline</b></p>", result.fetch("html")
    assert_empty result.fetch("diagnostics")
  end

  def test_slotted_extension_renderer_receives_declared_slots
    title = { "type" => "paragraph", "children" => [{ "type" => "text", "value" => "Title" }] }
    node = { "type" => "block_extension", "name" => "ex.slots", "version" => "1",
             "children" => [], "fallback" => [title], "slots" => { "title" => [title] } }
    tree = { "type" => "document", "astVersion" => "3.0",
             "extensions" => [{ "name" => "ex.slots", "version" => "1", "required" => false,
                                "slots" => ["title"] }], "children" => [node] }
    renderer = ->(item) { "<b>#{item.fetch('slots').fetch('title').first.fetch('children').first.fetch('value')}</b>" }
    result = Carve.render_with_host("", tree: tree, renderers: { "ex.slots" => renderer })
    assert_equal "<b>Title</b>", result.fetch("html")
    assert_empty result.fetch("diagnostics")
  end

  def test_renderer_keeps_document_resources
    node = { "type" => "block_extension", "name" => "ex.resource", "version" => "1",
             "children" => [], "fallback" => [{ "type" => "paragraph", "children" => [
               { "type" => "text", "value" => "fallback" }] }], "resourceIds" => ["asset"] }
    tree = { "type" => "document", "astVersion" => "3.0",
             "extensions" => [{ "name" => "ex.resource", "version" => "1", "required" => false, "slots" => [] }],
             "resources" => [{ "id" => "asset", "mediaType" => "image/png", "digest" => "sha256:#{'0' * 64}" }],
             "children" => [node] }
    renderer = ->(item) { "<b>#{item.fetch('resourceIds').first}</b>" }
    envelope = { "astVersion" => "3.0", "extensions" => tree.fetch("extensions"),
                 "document" => tree.reject { |key, _| key == "extensions" } }
    [tree, envelope].each do |input|
      result = Carve.render_with_host("", tree: input, renderers: { "ex.resource" => renderer })
      assert_equal "<b>asset</b>", result.fetch("html")
      assert_empty result.fetch("diagnostics")
    end
  end

  def test_renderer_keeps_table_header_references_outside_its_node
    text = { "type" => "text", "value" => "x" }
    content = [{ "type" => "cell_paragraph", "children" => [text] }]
    header = { "type" => "table_cell", "header" => true, "attrs" => { "id" => "h" }, "children" => content }
    reference = { "type" => "table_cell", "header" => false, "headerIds" => ["h"], "children" => content }
    header_table = { "type" => "table", "columns" => [], "children" => [
      { "type" => "table_head", "children" => [{ "type" => "table_row", "children" => [header] }] }
    ] }
    referenced_table = { "type" => "table", "columns" => [], "children" => [
      { "type" => "table_body", "children" => [{ "type" => "table_row", "children" => [reference] }] }
    ] }
    extension = { "type" => "block_extension", "name" => "ex.table", "version" => "1",
                  "children" => [referenced_table], "fallback" => [] }
    tree = { "type" => "document", "astVersion" => "3.0",
             "extensions" => [{ "name" => "ex.table", "version" => "1", "required" => false, "slots" => [] }],
             "children" => [header_table, extension] }
    renderer = lambda do |node|
      cell = node.fetch("children").first.fetch("children").first.fetch("children").first.fetch("children").first
      "<b>#{cell.fetch('headerIds').first}</b>"
    end
    result = Carve.render_with_host("", tree: tree, renderers: { "ex.table" => renderer })
    assert result.fetch("html").end_with?("<b>h</b>")
    assert_empty result.fetch("diagnostics")
  end

  def test_new_render_options_reach_native_host
    transform = ->(tree) { tree }
    assert_equal Carve.to_html("# Hi", id_prefix: "x-", xref_display: true),
                 Carve.to_html("# Hi", id_prefix: "x-", xref_display: true, transforms: [transform])
  end

  def test_renderer_keeps_nested_extension_declarations
    fallback = { "type" => "paragraph", "children" => [{ "type" => "text", "value" => "fallback" }] }
    inner = { "type" => "block_extension", "name" => "ex.inner", "version" => "1",
              "children" => [], "fallback" => [fallback] }
    outer = { "type" => "block_extension", "name" => "ex.outer", "version" => "1",
              "children" => [inner], "fallback" => [fallback] }
    declarations = %w[ex.outer ex.inner].map do |name|
      { "name" => name, "version" => "1", "required" => false, "slots" => [] }
    end
    tree = { "type" => "document", "astVersion" => "3.0", "extensions" => declarations,
             "children" => [outer] }
    renderer = ->(item) { "<b>#{item.fetch('children').first.fetch('name')}</b>" }
    result = Carve.render_with_host("", tree: tree, renderers: { "ex.outer" => renderer })
    assert_equal "<b>ex.inner</b>", result.fetch("html")
    assert_empty result.fetch("diagnostics")
  end

  def test_renderer_receives_a_node_with_plain_extensions_and_host_data
    tree = note_tree
    tree["extensions"] << { "name" => "ex.key", "version" => "1", "required" => false, "slots" => [] }
    kbd = { "type" => "inline_extension", "name" => "kbd", "children" => [{ "type" => "text", "value" => "x" }] }
    tree["children"][0]["children"] = [{ "type" => "paragraph", "data" => { "ex.key" => 1 }, "children" => [kbd] }]
    tree["children"][0]["payload"] = [{ "format" => "application/json", "value" => { "resourceId" => "asset" } }]
    tree["resources"] = [{ "id" => "asset", "mediaType" => "image/png", "digest" => "sha256:#{'0' * 64}" }]
    seen = nil
    result = Carve.render_with_host("", tree: tree, renderers: { "ex.note" => ->(node) { seen = node; "<b>note</b>" } })
    assert_equal ["<b>note</b>", []], result.values_at("html", "diagnostics")
    assert_equal tree["children"][0], seen
  end

  def required_tree
    tree = note_tree
    tree["extensions"][0].merge!("required" => true, "slots" => ["title"])
    tree["children"][0]["slots"] = { "title" => [{ "type" => "text", "value" => "T" }] }
    tree
  end

  def test_required_extension_needs_a_renderer_for_its_name_and_version
    renderers = { "ex.note" => ->(node) { node.dig("slots", "title", 0, "value") } }
    symbols = JSON.parse(JSON.generate(required_tree), symbolize_names: true)
    envelope = { "astVersion" => "3.0", "document" => required_tree }
    [required_tree, symbols, envelope].each do |tree|
      [Carve.render_with_host("", tree: tree, renderers: renderers),
       Carve.render_with_host("Hi", transforms: [->(_) { tree }], renderers: renderers)].each do |result|
        assert_equal ["T", []], result.values_at("html", "diagnostics")
      end
    end
    [{}, { "ex.note" => { version: "2", interactive: ->(_) { "x" } } }].each do |other|
      error = assert_raises(Carve::EngineError) { Carve.render_with_host("", tree: required_tree, renderers: other) }
      assert_equal ["CarveTreeError", "/extensions/0"], [error.name, error.path]
      result = Carve.render_with_host("Hi", transforms: [->(_) { required_tree }], renderers: other)
      assert_equal ["<p>Hi</p>", "extension-transform-failed"], [result["html"], result.dig("diagnostics", 0, "code")]
    end
  end

  def test_envelope_and_document_declarations_are_both_matched_with_renderers
    other = { "name" => "ex.other", "version" => "1", "required" => true, "slots" => [] }
    renderers = { "ex.note" => ->(node) { node.dig("slots", "title", 0, "value") }, "ex.other" => ->(_) { "x" } }
    [[other], [other, *required_tree["extensions"]], []].each do |rows|
      envelope = { "astVersion" => "3.0", "extensions" => rows, "document" => required_tree }
      [Carve.render_with_host("", tree: envelope, renderers: renderers),
       Carve.render_with_host("Hi", transforms: [->(_) { envelope }], renderers: renderers)].each do |result|
        assert_equal ["T", []], result.values_at("html", "diagnostics")
      end
      next if rows.empty?

      error = assert_raises(Carve::EngineError) { Carve.render_with_host("", tree: envelope, renderers: renderers.slice("ex.note")) }
      assert_equal "CarveTreeError", error.name
    end
  end

  def test_renderer_takes_the_version_from_the_document_of_an_envelope
    document = required_tree
    document["extensions"][0]["version"] = document["children"][0]["version"] = "2"
    other = { "name" => "ex.other", "version" => "1", "required" => false, "slots" => [] }
    envelope = { "astVersion" => "3.0", "extensions" => [other], "document" => document }
    result = Carve.render_with_host("", tree: envelope, renderers: { "ex.note" => ->(_) { "two" } })
    assert_equal ["two", []], result.values_at("html", "diagnostics")
  end

  def test_declarations_of_a_transform_result_are_read_without_an_exception
    bare = { "type" => "document", "astVersion" => "3.0", "children" => [] }
    [bare, note_tree, { "astVersion" => "3.0", "document" => note_tree }, { "astVersion" => "3.0", "document" => bare }].each do |tree|
      raised = []
      trace = TracePoint.new(:raise) { |point| raised << point.raised_exception.class }
      trace.enable { Carve.render_with_host("Hi", transforms: [->(_) { tree }]) }
      assert_empty raised
    end
  end

  def test_malformed_declaration_gives_the_error_of_the_tree_reader
    tree = note_tree
    tree["extensions"][0]["version"] = ""
    errors = [{}, { "ex.note" => ->(_node) { "x" } }].map do |renderers|
      error = assert_raises(Carve::EngineError) { Carve.render_with_host("", tree: tree, renderers: renderers) }
      [error.name, error.path, error.message]
    end
    assert_equal "/extensions/0/version", errors[0][1]
    assert_equal(*errors)
  end

  def test_malformed_document_keeps_the_declarations_of_its_envelope
    partial = required_tree
    partial["extensions"][0].delete("slots")
    [[partial, ["/extensions", "invalid-extension"]], ["x", ["/type", "not-a-tree"]]].each do |document, expected|
      envelope = { "astVersion" => "3.0", "extensions" => required_tree["extensions"], "document" => document }
      error = assert_raises(Carve::EngineError) { Carve.render_with_host("", tree: envelope, renderers: { "ex.note" => ->(_) { "x" } }) }
      assert_equal expected, [error.path, error.reason]
    end
  end

  def test_an_identity_transform_keeps_the_code_block_renderer_result
    fence = "```python\nprint(\"{syntax} {default}\")\n```"
    [[fence, { result: "{default}" }], [fence, { syntax: "python", result: "<i>{syntax}</i>{default}" }],
     ["```\nkeep me\n```", { syntax: "", result: "custom" }], ["```\nx\n```", { result: "[{syntax}]" }]].each do |source, renderer|
      assert_equal Carve.to_html(source, code_block_renderer: renderer),
                   Carve.to_html(source, code_block_renderer: renderer, transforms: [->(tree) { tree }])
    end
  end

  def test_standard_selections_give_the_same_html_with_a_transform
    tabs = "::: tabs\n\n::: tab \"A\"\nx\n:::\n\n:::\n"
    group = "::: code-group\n``` js\nx\n```\n\n``` py\ny\n```\n:::\n"
    [["See :index[tea].", "carve.index", "carve.indexTerm", "standard"],
     ["See :term[tea].", "carve.glossary", "carve.term", "standard"],
     ["See [@tea].", "carve.references", "carve.cite", "standard"],
     [":spoiler[hi]", "carve.spoilerBlock", "carve.spoiler", "standard"],
     ["x", "carve.tab", nil, nil],
     ["\"Hallo\" 'x'", "carve.smartQuotes", "carve.smartQuotes", { standard: { locale: "de", closeSingleQuote: "!" } }],
     [tabs, "carve.tabs", "carve.tabs", { standard: { mode: "aria" } }],
     [group, "carve.codeGroup", "carve.codeGroup", { standard: { mode: "aria" } }]].each do |source, extension, name, selection|
      plain = Carve.call("render", source: source, options: { extensions: [extension] }).fetch("html")
      options = { extensions: [extension], renderers: { name => selection }.compact.reject { |key, _| key.nil? } }
      expected = Carve.call("render", source: source, options: options).fetch("html")
      refute_equal plain, expected if name && name != "carve.cite"
      assert_equal expected, Carve.render_with_host(source, options: options, transforms: [->(tree) { tree }]).fetch("html"), name
    end
  end

  def test_host_errors_carry_the_record_of_the_engine
    keep = [->(tree) { tree }]
    [["a" * 10_001, { profile: "minimal" }], ["[x](javascript:a)", { strict_losses: true }],
     ["x", { heading_shift: 9 }], ["x", { bogus: 1 }]].each do |source, options|
      records = [{}, { transforms: keep }].map do |callbacks|
        error = assert_raises(Carve::EngineError) { Carve.to_html(source, **options, **callbacks) }
        # The host path names the place of a loss, which the plain render leaves out.
        codes = error.diagnostics&.map { |entry| entry["code"] }
        [error.message, error.name, error.status, error.path, error.reason, error.option, error.profile, error.limit, codes]
      end
      assert_equal(*records)
    end
  end

  def test_renderer_uses_metadata_from_transformed_tree
    fallback = { "type" => "paragraph", "children" => [{ "type" => "text", "value" => "fallback" }] }
    transform = lambda do |tree|
      tree["extensions"] = [{ "name" => "ex.dynamic", "version" => "1", "required" => false,
                              "slots" => ["title"] }]
      tree["resources"] = [{ "id" => "asset", "mediaType" => "image/png", "digest" => "sha256:#{'0' * 64}" }]
      tree["children"] = [{ "type" => "block_extension", "name" => "ex.dynamic", "version" => "1",
                            "children" => [], "fallback" => [fallback], "slots" => { "title" => [fallback] },
                            "resourceIds" => ["asset"] }]
      tree
    end
    renderer = ->(item) { "<b>#{item.fetch('resourceIds').first}:#{item.fetch('slots').fetch('title').first.fetch('type')}</b>" }
    result = Carve.render_with_host("hello", renderers: { "ex.dynamic" => renderer }, transforms: [transform])
    assert_equal "<b>asset:paragraph</b>", result.fetch("html")
    assert_empty result.fetch("diagnostics")
  end

  def test_rejected_transform_keeps_renderer_context
    fallback = { "type" => "paragraph", "children" => [{ "type" => "text", "value" => "fallback" }] }
    node = { "type" => "block_extension", "name" => "ex.resource", "version" => "1",
             "children" => [], "fallback" => [fallback], "resourceIds" => ["asset"] }
    tree = { "type" => "document", "astVersion" => "3.0",
             "extensions" => [{ "name" => "ex.resource", "version" => "1", "required" => false, "slots" => [] }],
             "resources" => [{ "id" => "asset", "mediaType" => "image/png", "digest" => "sha256:#{'0' * 64}" }],
             "children" => [node] }
    transform = lambda do |view|
      view.delete("resources")
      view.fetch("children").first.delete("resourceIds")
      2.times do
        view.fetch("children") << { "type" => "paragraph", "attrs" => { "id" => "dup" },
                                    "children" => [{ "type" => "text", "value" => "dup" }] }
      end
      view
    end
    renderer = ->(item) { "<b>#{item.fetch('resourceIds').first}</b>" }
    result = Carve.render_with_host("", tree: tree, renderers: { "ex.resource" => renderer },
                                    transforms: [transform])
    assert_equal "<b>asset</b>", result.fetch("html")
    assert_equal "extension-transform-failed", result.fetch("diagnostics").first.fetch("code")
  end

  def test_code_fence_can_take_a_host_renderer_through_a_transform
    source = "```mermaid\ngraph TD;\n```"
    claim = lambda do |tree|
      tree["extensions"] = [{ "name" => "ex.mermaid", "version" => "1", "required" => false, "slots" => [] }]
      tree.fetch("children").map! do |node|
        if node["type"] == "code_block" && node["syntax"] == "mermaid"
          { "type" => "block_extension", "name" => "ex.mermaid", "version" => "1",
            "children" => [], "fallback" => [node] }
        else
          node
        end
      end
      tree
    end
    renderer = ->(node) { "<svg>#{node.fetch('fallback').first.fetch('value').strip}</svg>" }
    result = Carve.render_with_host(source, options: { mode: :static },
                                    renderers: { "ex.mermaid" => { static: renderer } },
                                    transforms: [claim])
    assert_equal "<svg>graph TD;</svg>", result.fetch("html")
    assert_empty result.fetch("diagnostics")
  end

  def test_standard_renderer_remains_selected_with_transform
    source = "::: tabs\n::: tab {title=A}\nx\n:::\n:::\n"
    expected = Carve.to_html(source, extensions: ["carve.tabs"],
                              renderers: { "carve.tabs" => :standard })
    actual = Carve.to_html(source, extensions: ["carve.tabs"],
                            renderers: { "carve.tabs" => :standard }, transforms: [->(tree) { tree }])
    assert_equal expected, actual
  end

  def test_declared_version_and_existing_render_options
    tree = note_tree
    tree.fetch("extensions").first["version"] = "2"
    tree.fetch("children").first["version"] = "2"
    result = Carve.render_with_host("", tree: tree,
                                    renderers: { "ex.note" => ->(_node) { "<aside>version 2</aside>" } })
    assert_equal "<aside>version 2</aside>", result.fetch("html")
    assert_equal "<p>Ship 🚀</p>", Carve.to_html("Ship :rocket:", symbols: { rocket: "🚀" },
                                                 transforms: [->(view) { view }])
  end

  def render_with_weak_callback
    callback = ->(_node) { GC.start; "<aside>alive</aside>" }
    html = Carve.render_with_host("", tree: note_tree, renderers: { "ex.note" => callback }).fetch("html")
    [html, WeakRef.new(callback)]
  end

  def test_callback_stays_alive_during_gc_and_drops_after_render
    rendered = Array.new(10) { render_with_weak_callback }
    assert_equal ["<aside>alive</aside>"], rendered.map(&:first).uniq
    3.times { GC.start(full_mark: true, immediate_sweep: true) }
    # Ruby 3.2's conservative stack scan can pin one stale lambda address; a binding that keeps callbacks keeps all ten.
    alive = rendered.count { |_html, reference| reference.weakref_alive? }
    assert_operator alive, :<=, 1, "the native host still references renderer callbacks after render"
  end
end
