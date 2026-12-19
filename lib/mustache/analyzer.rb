# frozen_string_literal: true

require 'mustache/parser'

class Mustache
  # Static analyzer, validator, and AST inspector for Mustache templates.
  module Analyzer
    class ValidationError < StandardError; end

    module_function

    # Parse a template string and return structured metadata about its tags.
    #
    # @param source [String] Mustache template source
    # @return [Hash] analysis report
    def analyze(source)
      source = source.to_s
      parser = Parser.new
      tokens = parser.compile(source)

      vars = []
      sections = []
      inverted = []
      partials = []
      comments = 0
      tag_count = 0
      max_depth = 0

      walk_tokens(tokens, 0) do |node, depth|
        max_depth = depth if depth > max_depth
        next unless node.is_a?(Array) && node[0] == :mustache

        tag_count += 1
        kind = node[1]
        name = extract_name(node[2])

        case kind
        when :etag, :utag
          vars << name if name && !name.empty?
        when :section
          sections << name if name && !name.empty?
        when :inverted_section
          inverted << name if name && !name.empty?
        when :partial
          pname = node[2].is_a?(String) ? node[2] : extract_name(node[2])
          partials << pname if pname && !pname.empty?
        end
      end

      comments = source.scan(/\{\{!.*?\}\}/m).length

      {
        variables: vars.uniq,
        sections: sections.uniq,
        inverted_sections: inverted.uniq,
        partials: partials.uniq,
        comments: comments,
        tags: tag_count,
        max_depth: max_depth,
        tokens: tokens
      }
    end

    # Validate template syntax and return human-readable diagnostics.
    #
    # @param source [String] Mustache template source
    # @return [Hash] { valid: Boolean, errors: Array<Hash>, warnings: Array<Hash> }
    def validate(source)
      source = source.to_s
      errors = []
      warnings = []

      # Check for unclosed / malformed tags with line/column info
      stack = []
      otag = '{{'
      ctag = '}}'
      pos = 0

      while pos < source.length
        open_idx = source.index(otag, pos)
        break unless open_idx

        close_idx = source.index(ctag, open_idx + otag.length)
        if close_idx.nil?
          line, col = line_col(source, open_idx)
          errors << { line: line, column: col, message: "Unclosed tag starting with '#{otag}'" }
          break
        end

        inner = source[(open_idx + otag.length)...close_idx].strip
        line, col = line_col(source, open_idx)

        if inner.empty?
          errors << { line: line, column: col, message: 'Empty mustache tag' }
        elsif inner.start_with?('#', '^')
          name = inner[1..-1].strip
          if name.empty?
            errors << { line: line, column: col, message: 'Section tag is missing a name' }
          else
            stack.push({ name: name, line: line, column: col })
          end
        elsif inner.start_with?('/')
          name = inner[1..-1].strip
          if stack.empty?
            errors << { line: line, column: col, message: "Unexpected closing tag '{{/#{name}}}' with no matching section" }
          elsif stack.last[:name] != name
            expected = stack.pop
            errors << {
              line: line,
              column: col,
              message: "Mismatched closing tag '{{/#{name}}}'; expected '{{/#{expected[:name]}}}' (opened at line #{expected[:line]})"
            }
          else
            stack.pop
          end
        elsif inner.start_with?('>')
          name = inner[1..-1].strip
          if name.include?('..')
            warnings << { line: line, column: col, message: "Partial '#{name}' contains '..' path traversal segment" }
          end
        elsif inner.start_with?('=') && inner.end_with?('=')
          parts = inner[1..-2].strip.split(/\s+/)
          if parts.length == 2
            otag, ctag = parts
          else
            errors << { line: line, column: col, message: "Invalid delimiter tag '#{inner}'" }
          end
        end

        # Advance past triple-mustache closing brace if present
        advance = (ctag == '}}' && source[close_idx + ctag.length] == '}') ? 1 : 0
        pos = close_idx + ctag.length + advance
      end

      stack.each do |unclosed|
        errors << {
          line: unclosed[:line],
          column: unclosed[:column],
          message: "Unclosed section '{{##{unclosed[:name]}}}'"
        }
      end

      # Also cross-check with Mustache's own parser
      if errors.empty?
        begin
          Parser.new.compile(source)
        rescue Parser::SyntaxError => e
          errors << { line: 1, column: 1, message: e.message.to_s }
        end
      end

      {
        valid: errors.empty?,
        errors: errors,
        warnings: warnings
      }
    end

    # Return variable names referenced in the template that are absent from context.
    #
    # @param source [String] Mustache template source
    # @param context [Hash] context data
    # @return [Array<String>] missing key names
    def missing_keys(source, context)
      return [] unless context.is_a?(Hash)

      report = analyze(source)
      report[:variables].reject do |name|
        next true if name == '.'
        key_present?(context, name)
      end
    end

    # Reject partial names attempting path traversal outside template_path.
    #
    # @param name [String] partial name
    # @return [Boolean]
    def safe_partial_name?(name)
      str = name.to_s
      return false if str.empty?
      return false if str.start_with?('/', '\\')
      return false if str.split(%r{[/\\]}).include?('..')
      true
    end

    def key_present?(hash, dotted_name)
      parts = dotted_name.to_s.split('.')
      current = hash
      parts.each do |part|
        return false unless current.is_a?(Hash)
        if current.key?(part)
          current = current[part]
        elsif current.key?(part.to_sym)
          current = current[part.to_sym]
        else
          return false
        end
      end
      true
    end
    private_class_method :key_present?

    def extract_name(expr)
      return nil unless expr.is_a?(Array)
      if expr[0] == :mustache && expr[1] == :fetch
        Array(expr[2]).join('.')
      elsif expr[0] == :fetch
        Array(expr[1]).join('.')
      end
    end
    private_class_method :extract_name

    def walk_tokens(tokens, depth, &block)
      return unless tokens.is_a?(Array)
      tokens.each do |token|
        next unless token.is_a?(Array)
        yield(token, depth)
        if token[0] == :mustache && (token[1] == :section || token[1] == :inverted_section)
          walk_tokens(token[4], depth + 1, &block)
        end
      end
    end
    private_class_method :walk_tokens

    def line_col(source, offset)
      slice = source[0...offset]
      line = slice.count("\n") + 1
      last_nl = slice.rindex("\n")
      col = last_nl ? offset - last_nl : offset + 1
      [line, col]
    end
    private_class_method :line_col
  end
end
