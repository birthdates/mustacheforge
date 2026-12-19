# frozen_string_literal: true

require 'json'
require 'fileutils'
require 'time'

class Mustache
  # Local JSON persistence store for saved template snippets.
  class Store
    DEFAULT_PATH = File.expand_path('~/.mustacheforge/snippets.json')

    DEMO_SNIPPETS = [
      {
        'id' => 'invoice',
        'name' => 'Invoice Receipt',
        'description' => 'Clean itemized billing receipt using sections and currency helper',
        'template' => <<~'TPL',
          <div style="font-family: system-ui, sans-serif; max-width: 520px; padding: 20px; border: 1px solid #e2e8f0; border-radius: 10px;">
            <h2 style="margin: 0 0 4px;">Invoice #{{invoice_id}}</h2>
            <p style="color: #64748b; margin: 0 0 16px;">Billed to <strong>{{customer}}</strong> &middot; {{date}}</p>
            <table style="width: 100%; border-collapse: collapse; margin-bottom: 16px;">
              <thead>
                <tr style="border-bottom: 2px solid #e2e8f0; text-align: left;">
                  <th style="padding: 6px 0;">Item</th>
                  <th style="padding: 6px 0; text-align: right;">Qty</th>
                  <th style="padding: 6px 0; text-align: right;">Price</th>
                </tr>
              </thead>
              <tbody>
                {{#items}}
                <tr style="border-bottom: 1px solid #f1f5f9;">
                  <td style="padding: 6px 0;">{{name}}</td>
                  <td style="padding: 6px 0; text-align: right;">{{qty}}</td>
                  <td style="padding: 6px 0; text-align: right;">{{#currency}}{{price}}{{/currency}}</td>
                </tr>
                {{/items}}
              </tbody>
            </table>
            <div style="display: flex; justify-content: space-between; font-size: 1.1em; font-weight: 700;">
              <span>Total ({{#upper}}{{currency_code}}{{/upper}})</span>
              <span>{{#currency}}{{total}}{{/currency}}</span>
            </div>
            {{#paid}}
            <p style="margin: 12px 0 0; color: #16a34a; font-weight: 600;">&#10003; Paid in full</p>
            {{/paid}}
            {{^paid}}
            <p style="margin: 12px 0 0; color: #d97706; font-weight: 600;">Payment due within 14 days</p>
            {{/paid}}
          </div>
        TPL
        'context' => JSON.pretty_generate({
          'invoice_id' => 'MF-2026-0412',
          'customer' => 'Northstar Robotics Inc.',
          'date' => '2026-12-18',
          'currency_code' => 'usd',
          'paid' => true,
          'items' => [
            { 'name' => 'Pro Template Engine License', 'qty' => 2, 'price' => 49.00 },
            { 'name' => 'Priority Support (Annual)', 'qty' => 1, 'price' => 199.00 },
            { 'name' => 'Custom Helper Pack', 'qty' => 1, 'price' => 29.50 }
          ],
          'total' => 326.50
        })
      },
      {
        'id' => 'changelog',
        'name' => 'Release Changelog',
        'description' => 'Markdown-friendly release notes template with inverted sections',
        'template' => <<~'TPL',
          # Release {{version}} ({{date}})

          {{#summary}}
          {{summary}}
          {{/summary}}

          ## Highlights
          {{#features}}
          - **{{title}}** — {{detail}}
          {{/features}}
          {{^features}}
          - Maintenance release with no new features.
          {{/features}}

          ## Fixes
          {{#fixes}}
          - {{.}}
          {{/fixes}}
        TPL
        'context' => JSON.pretty_generate({
          'version' => 'v1.2.0',
          'date' => '2026-12-18',
          'summary' => 'Major upgrade introducing static template analysis, built-in helpers, and the interactive Web Studio.',
          'features' => [
            { 'title' => 'Analyzer & Validator', 'detail' => 'Line/column diagnostics and missing key detection' },
            { 'title' => 'Helpers Plugin System', 'detail' => 'Built-in upper, lower, currency, slug, and custom lambdas' },
            { 'title' => 'Web Studio', 'detail' => 'Live split-pane editor with local snippet persistence' }
          ],
          'fixes' => [
            'Prevent path traversal in partial names',
            'Report accurate line and column numbers for unclosed sections'
          ]
        })
      },
      {
        'id' => 'welcome_email',
        'name' => 'Welcome Email',
        'description' => 'HTML onboarding card with conditional CTA',
        'template' => <<~'TPL',
          <div style="font-family: system-ui, sans-serif; max-width: 480px; padding: 24px; background: #0f172a; color: #f8fafc; border-radius: 12px;">
            <h1 style="margin: 0 0 8px; font-size: 22px;">Welcome aboard, {{#capitalize}}{{name}}{{/capitalize}}!</h1>
            <p style="color: #94a3b8; line-height: 1.5; margin: 0 0 16px;">
              Your workspace <strong>{{workspace}}</strong> is ready on the <strong>{{#upper}}{{plan}}{{/upper}}</strong> plan.
            </p>
            <a href="{{cta_url}}" style="display: inline-block; padding: 10px 18px; background: #6366f1; color: #fff; text-decoration: none; border-radius: 8px; font-weight: 600;">
              Open Workspace &rarr;
            </a>
            <p style="color: #64748b; font-size: 12px; margin: 16px 0 0;">Slug: {{#slug}}{{workspace}}{{/slug}}</p>
          </div>
        TPL
        'context' => JSON.pretty_generate({
          'name' => 'alex rivera',
          'workspace' => 'Core Platform Team',
          'plan' => 'pro',
          'cta_url' => 'https://example.com/workspace'
        })
      }
    ].freeze

    attr_reader :path

    def initialize(path = DEFAULT_PATH)
      @path = path
      ensure_initialized
    end

    def all
      read_data
    rescue JSON::ParserError, Errno::ENOENT
      DEMO_SNIPPETS.map(&:dup)
    end

    def find(id)
      all.find { |s| s['id'] == id.to_s }
    end

    def save(attrs)
      items = all
      id = attrs['id'] || attrs[:id]
      id = generate_id(attrs['name'] || attrs[:name] || 'snippet') if id.nil? || id.to_s.strip.empty?

      entry = {
        'id' => id.to_s,
        'name' => (attrs['name'] || attrs[:name] || 'Untitled').to_s,
        'description' => (attrs['description'] || attrs[:description] || '').to_s,
        'template' => (attrs['template'] || attrs[:template] || '').to_s,
        'context' => (attrs['context'] || attrs[:context] || '{}').to_s,
        'updated_at' => Time.now.utc.iso8601
      }

      idx = items.index { |s| s['id'] == entry['id'] }
      if idx
        items[idx] = entry
      else
        items.unshift(entry)
      end

      write_data(items)
      entry
    end

    def delete(id)
      items = all
      removed = items.reject! { |s| s['id'] == id.to_s }
      write_data(items) if removed
      !removed.nil?
    end

    private

    def ensure_initialized
      dir = File.dirname(@path)
      FileUtils.mkdir_p(dir) unless Dir.exist?(dir)
      write_data(DEMO_SNIPPETS.map(&:dup)) unless File.exist?(@path)
    end

    def read_data
      JSON.parse(File.read(@path, encoding: 'UTF-8'))
    end

    def write_data(items)
      tmp = "#{@path}.tmp.#{Process.pid}"
      File.write(tmp, JSON.pretty_generate(items), encoding: 'UTF-8')
      File.rename(tmp, @path)
    end

    def generate_id(name)
      base = name.to_s.downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-|-\z/, '')
      base = 'snippet' if base.empty?
      "#{base}-#{Time.now.to_i}"
    end
  end
end
