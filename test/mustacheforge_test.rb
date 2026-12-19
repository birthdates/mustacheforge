# frozen_string_literal: true

require_relative 'helper'
require 'tmpdir'
require 'mustache'

class MustacheForgeTest < Minitest::Test
  def test_analyzer_extracts_tags_and_depth
    tpl = <<~TPL
      {{! header comment }}
      <h1>{{title}}</h1>
      {{#items}}
        <span>{{name}}</span>
        {{> item_badge}}
      {{/items}}
      {{^empty}}
        <p>{{footer}}</p>
      {{/empty}}
    TPL

    report = Mustache::Analyzer.analyze(tpl)
    assert_includes report[:variables], 'title'
    assert_includes report[:variables], 'name'
    assert_includes report[:variables], 'footer'
    assert_equal %w[items], report[:sections]
    assert_equal %w[empty], report[:inverted_sections]
    assert_equal %w[item_badge], report[:partials]
    assert_equal 1, report[:comments]
    assert report[:max_depth] >= 1
  end

  def test_analyzer_validate_valid_template
    result = Mustache::Analyzer.validate('Hello {{#user}}{{name}}{{/user}}!')
    assert result[:valid]
    assert_empty result[:errors]
  end

  def test_analyzer_validate_detects_mismatched_section
    result = Mustache::Analyzer.validate("{{#outer}}\n{{name}}\n{{/inner}}")
    refute result[:valid]
    assert_match(/Mismatched closing tag/, result[:errors].first[:message])
  end

  def test_analyzer_validate_detects_unclosed_section
    result = Mustache::Analyzer.validate('{{#open}}hello')
    refute result[:valid]
    assert_match(/Unclosed section/, result[:errors].first[:message])
  end

  def test_analyzer_validate_detects_unclosed_tag
    result = Mustache::Analyzer.validate('Hello {{name')
    refute result[:valid]
    assert_match(/Unclosed tag/, result[:errors].first[:message])
  end

  def test_analyzer_missing_keys
    tpl = 'Hi {{name}}, your order {{order.id}} is {{status}}.'
    missing = Mustache::Analyzer.missing_keys(tpl, { 'name' => 'Ada', 'order' => { 'id' => 42 } })
    assert_equal ['status'], missing
  end

  def test_safe_partial_name_rejects_traversal
    assert Mustache::Analyzer.safe_partial_name?('shared/header')
    refute Mustache::Analyzer.safe_partial_name?('../secret')
    refute Mustache::Analyzer.safe_partial_name?('/etc/passwd')
    refute Mustache::Analyzer.safe_partial_name?('')
  end

  def test_builtin_and_custom_helpers
    ctx = Mustache::Helpers.merge_into({ 'name' => 'ada lovelace', 'price' => 19.5 })
    assert_equal 'ADA LOVELACE', Mustache.render('{{#upper}}{{name}}{{/upper}}', ctx)
    assert_equal 'Ada Lovelace', Mustache.render('{{#capitalize}}{{name}}{{/capitalize}}', ctx)
    assert_equal 'ada-lovelace', Mustache.render('{{#slug}}{{name}}{{/slug}}', ctx)
    assert_equal '$19.50', Mustache.render('{{#currency}}{{price}}{{/currency}}', ctx)

    Mustache::Helpers.register('shout') { |s| "#{s.upcase}!" }
    custom_ctx = Mustache::Helpers.merge_into({ 'word' => 'ruby' })
    assert_equal 'RUBY!', Mustache.render('{{#shout}}{{word}}{{/shout}}', custom_ctx)
    Mustache::Helpers.unregister('shout')
  end

  def test_store_persistence_crud
    Dir.mktmpdir do |dir|
      path = File.join(dir, 'snippets.json')
      store = Mustache::Store.new(path)
      refute_empty store.all, 'Store should preload demo snippets on first launch'

      saved = store.save('name' => 'Greeting', 'template' => 'Hi {{x}}', 'context' => '{"x":"world"}')
      assert_equal 'Greeting', store.find(saved['id'])['name']

      assert store.delete(saved['id'])
      assert_nil store.find(saved['id'])
    end
  end
end
