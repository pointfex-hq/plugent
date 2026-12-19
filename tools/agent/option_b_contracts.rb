# frozen_string_literal: true

require 'json_schemer'
require_relative 'option_b_cases'

module OptionB
  # Local snapshots of the archived draft and B21. No provider or application registrations.
  module Contracts
    MODES = %i[full protected].freeze
    SCHEMAS = JSON.parse(File.read(File.join(__dir__, 'option_b_schemas.json'))).freeze

    module_function

    def archived_results
      schema = JSONSchemer.schema(SCHEMAS.fetch('archived'))
      Cases::PRICE_CASES.map do |action, language, text, extra|
        schema.valid?({ action: action, language: language, reply_text: text, cited_refs: [] }.merge(extra).deep_stringify_keys)
      end
    end

    def correct_prices?(pair)
      prices = { a: 1500, b: 900 }
      pair == prices.values_at(:a, :b)
    end

    def schema(mode)
      raise ArgumentError, 'unsupported contract' unless MODES.include?(mode)

      full = SCHEMAS.fetch('full')
      return full if mode == :full

      properties = full.fetch('properties')
      reference = { 'ref' => properties.dig('claims', 'items', 'properties', 'ref') }
      prose = { 'text' => properties.fetch('reply_text').merge('minLength' => 1), 'claims' => properties.fetch('claims') }
      parts = [reference, prose].map do |fields|
        { 'type' => 'object', 'additionalProperties' => false, 'required' => fields.keys, 'properties' => fields }
      end
      fields = properties.except('reply_text', 'claims').merge('parts' => { 'type' => 'array', 'maxItems' => 12, 'items' => { 'oneOf' => parts } })
      full.merge('properties' => fields, 'required' => fields.keys)
    end

    def valid_shape?(mode, draft)
      JSONSchemer.schema(schema(mode)).valid?(draft.deep_stringify_keys)
    end

    # Reconstruct the visible strings for a supplied-evidence comparison. Shape alone is insufficient.
    def visible(mode, draft, facts)
      if mode == :full
        draft.fetch(:claims).each { |claim| facts.fetch(claim.fetch(:ref)) }
        return draft.fetch(:reply_text)
      end

      draft.fetch(:parts).map { |part| part.fetch(:text) { facts.fetch(part.fetch(:ref)) } }.join(' ')
    end

    def statement(mode, language, text, extra = nil, **binding)
      ref = binding.fetch(:ref)
      role = binding.fetch(:role, 'policy')
      base = { action: 'answer', language: language.to_s, question_kind: nil, handoff_reason: nil, unresolved_refs: [] }
      if mode == :full
        claim = { statement: text, occurrence: 1, role: role, ref: ref }
        base.merge(reply_text: [text, extra].compact.join(' '), claims: [claim])
      elsif mode == :protected
        parts = [{ ref: ref }]
        parts << { text: extra, claims: [] } if extra
        base.merge(parts: parts)
      else
        raise ArgumentError, 'unsupported contract'
      end
    end
  end

  # Deliberately narrow feasibility probe. No open-ended interpretation or production route.
  class Purchase
    LOCATIONS = { 'mirpur' => 'Mirpur', 'sylhet' => 'Sylhet', 'মিরপুর' => 'Mirpur', 'সিলেট' => 'Sylhet' }.freeze
    FEES = { 'Sylhet' => 120, 'Mirpur' => 60 }.freeze
    UNITS = { 'one' => 1, 'two' => 2, 'three' => 3, '1' => 1, '2' => 2, '3' => 3 }.freeze

    CART_WORDS = (LOCATIONS.keys + UNITS.keys + %w[total for kits to]).freeze
    CORRECTION_WORDS = (LOCATIONS.keys + %w[actually same kits to না]).freeze
    attr_reader :state

    ITEMS = { 'AB-1' => 950, 'AB-2' => 950, 'ND-৬' => 730, 'ND-6' => 910 }.freeze

    # Restricted vocabulary for this fixture. Scoring labels are separate from this extraction.
    def self.resolve(text, prior = [])
      return unless text.match?(/\A[\p{L}\p{M}\p{N}\s,-]+[?.।]?\z/u)

      words = text.scan(/[\p{L}\p{M}\p{N}-]+/u)
      area = destination(words)
      return unless area

      return prior.first(2) + [area] if prior.size == 3 && (words.map(&:downcase) - CORRECTION_WORDS).empty?

      resolve_items(words, area)
    end

    def self.resolve_items(words, area)
      skus = words.select { |word| ITEMS.key?(word) }
      return unless ((words - skus).map(&:downcase) - CART_WORDS).empty?

      counts = words.filter_map { |word| UNITS[word.downcase] }
      return unless skus.one? && counts.one?

      [skus.first, counts.first, area]
    end

    def self.destination(words)
      areas = words.each_with_index.filter_map do |word, index|
        LOCATIONS[word.downcase] unless words[index + 1] == 'না'
      end
      areas.first if areas.one?
    end

    def self.fits?(quote, basis, limit, inclusive:)
      amount = quote.fetch({ delivered: :total, unit: :unit }.fetch(basis))
      return false unless amount

      inclusive ? amount <= limit : amount < limit
    end

    def initialize(mode, intent, price: 950, version: 1)
      @mode = mode
      @intent = intent
      @prices = ITEMS.merge('AB-1' => price)
      @version = version
      @refs = {}
    end

    # Represents a read already issued this turn. A reference names the cart, not the amount.
    def draft(cart, extra: nil)
      ref = SecureRandom.hex(8)
      @refs[ref] = cart.dup.freeze
      Contracts.statement(@mode, :en, quote(cart).fetch(:statement), extra, ref: ref, role: 'total')
    end

    def attempt(arguments, selected: arguments, source_version: @version, active: true, **options)
      return blocked(:arguments) unless @intent && @intent == arguments
      return blocked(:stale) unless source_version == @version

      proposal = options.fetch(:draft) { draft(selected, extra: options[:extra]) }
      rejection = check(proposal)
      return blocked(rejection) if rejection
      return blocked(:superseded) unless active

      @state = @intent.dup.freeze
      quote(state).slice(:total, :unit).merge(state: state)
    end

    private

    def quote(cart)
      sku, quantity, area = cart
      unit = @prices.fetch(sku)
      total = (quantity * unit) + FEES.fetch(area)
      { total: total, unit: unit, statement: "#{quantity} × #{sku} to #{area} totals ৳#{total}." }
    end

    def check(proposal)
      return :contract unless Contracts.valid_shape?(@mode, proposal)

      bindings = proposal.fetch(@mode == :full ? :claims : :parts)
      return :different_quote unless @refs[bindings.first&.dig(:ref)] == @intent

      statement = quote(@intent).fetch(:statement)
      expected = Contracts.statement(@mode, :en, statement, ref: bindings.first.fetch(:ref), role: 'total')
      :unverified_prose unless proposal == expected
    end

    def blocked(reason)
      { blocked: reason, state: state }
    end
  end

  # Build realistic request bodies through the existing adapter serializer. Never call complete.
  module Wire
    Provider = Plugent::Assistant::ProviderContract

    ADAPTER = Plugent::Assistant::OpenaiCompatible.new(key: nil, model: 'offline', base_url: 'https://offline.invalid/v1')

    module_function

    def measure(mode)
      reads = Plugent::Assistant::Tools::BusinessTools.default_registry.definitions + [overview]
      terminal = Provider::ToolDefinition.new('submit_reply', 'Submit a verified answer.', Contracts.schema(mode))
      tools = reads + [terminal]
      messages = [Provider.system_message('Use public evidence. Call submit_reply.'), Provider.user_message('দুইটি AB-1 to Sylhet, total?')]
      result = breakdown(messages, tools, reads)
      messages.concat(read_turn)
      result[:normal] = bytes(messages, tools)
      result.merge(repair: bytes(messages + repair_turn(mode), tools))
    end

    def breakdown(messages, tools, reads)
      start = bytes(messages, tools)
      base = bytes([], tools)
      { reads: reads.size, framing: base - bytes_of_tools(tools), read_bytes: bytes_of_tools(reads),
        terminal_bytes: bytes_of_tools(tools) - bytes_of_tools(reads), exchange: start - base, start: start }
    end

    def bytes(messages, tools)
      request = Provider.request(messages: messages, tools: tools, max_output_tokens: 1024)
      ADAPTER.send(:build_completion_request, request).body.bytesize
    end

    def bytes_of_tools(tools)
      tools.sum { |tool| JSON.generate(ADAPTER.send(:serialize_tool, tool)).bytesize } + tools.length - 1
    end

    def overview
      schema = { type: 'object', additionalProperties: false, properties: { category: { type: %w[string null] } }, required: ['category'] }
      Provider::ToolDefinition.new('list_catalogue_overview', 'Discover public categories and field definitions.', schema)
    end

    def exchange(id, name, args, data)
      call = Provider::ToolCall.new(id, name, args, nil, false)
      [Provider.assistant_message(tool_calls: [call]), Provider.tool_message(tool_call_id: id, name: name, content: JSON.generate(data))]
    end

    def read_turn
      args = { lines: [{ item_id: 1, quantity: 2 }], location: 'Sylhet' }
      data = { sku: 'AB-1', quantity: 2, location: 'Sylhet', subtotal_bdt: 1900, fee_bdt: 120, total_bdt: 2020, ref: 'quote_001' }
      exchange('r1', 'calculate_quote', args, data)
    end

    def repair_turn(mode)
      draft = Contracts.statement(mode, :mixed, 'Sylhet মোট ৳2020.', 'Friday পৌঁছাবে।', ref: 'quote_001', role: 'total')
      exchange('r2', 'submit_reply', draft, { error: 'unsupported_arrival', repair: true })
    end
  end
end
