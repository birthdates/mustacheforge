# frozen_string_literal: true

require 'json'

class Mustache
  # Extensible registry of Mustache-compatible lambda helpers.
  # Each helper can be invoked as a standard Mustache section:
  #   {{#upper}}{{name}}{{/upper}}
  #   {{#currency}}{{price}}{{/currency}}
  module Helpers
    @registry = {}

    class << self
      # Register a custom helper block.
      # The block receives (rendered_text) and returns a String.
      def register(name, &block)
        raise ArgumentError, 'Helper block is required' unless block_given?
        @registry[name.to_s] = block
      end

      # Remove a registered helper by name.
      def unregister(name)
        @registry.delete(name.to_s)
      end

      # List all registered helper names.
      def names
        @registry.keys.sort
      end

      # Check whether a helper is registered.
      def registered?(name)
        @registry.key?(name.to_s)
      end

      # Return a Hash of lambda functions suitable for merging into a Mustache context.
      def to_context_hash(context = nil)
        result = {}
        @registry.each do |name, fn|
          result[name] = lambda do |text|
            rendered = context ? Mustache.render(text, context) : text
            fn.call(rendered.to_s)
          end
        end
        result
      end

      # Merge all registered helpers into a copy of the given context hash.
      # User-defined keys take precedence over built-in helpers.
      def merge_into(context)
        base = to_context_hash(context)
        if context.is_a?(Hash)
          context.each { |k, v| base[k.to_s] = v }
        end
        base
      end
    end

    # Built-in helpers
    register('upper') { |s| s.upcase }
    register('lower') { |s| s.downcase }
    register('capitalize') { |s| s.split(/\s+/).map(&:capitalize).join(' ') }
    register('trim') { |s| s.strip }
    register('reverse') { |s| s.reverse }
    register('slug') { |s| s.downcase.strip.gsub(/[^a-z0-9]+/, '-').gsub(/\A-|-\z/, '') }
    register('currency') do |s|
      num = Float(s.strip)
      format('$%.2f', num)
    rescue ArgumentError, TypeError
      s
    end
    register('truncate') do |s|
      s.length > 40 ? "#{s[0...37]}..." : s
    end
    register('json') do |s|
      JSON.generate(s)
    end
  end
end
