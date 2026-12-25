# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::ToolRegistry do
  let(:registry) { described_class.new }
  let(:context) do
    Plugent::AssistantContext.send(:new, account_id: 42, shop_name: 'Demo Shop', channel: 'test_chat', actor_type: :owner_preview)
  end
  let(:search_schema) do
    {
      type: 'object',
      properties: {
        query: { type: 'string', minLength: 1, maxLength: 80 },
        limit: { type: 'integer', minimum: 1, maximum: 5 },
        category: { type: 'string', enum: %w[panjabi shirt] }
      },
      required: ['query']
    }
  end

  it 'enforces read-only tools, valid names, and forbids tenant identity parameters in schemas' do
    expect do
      registry.register(name: 'create_order', description: 'Write', parameters: search_schema, read_only: false) { { ok: true } }
    end.to raise_error(ArgumentError, 'write_tools_not_allowed')

    expect do
      registry.register(name: 'Bad Name!', description: 'Bad', parameters: search_schema) { { ok: true } }
    end.to raise_error(ArgumentError, 'invalid_tool_name')

    tenant_schema = { type: 'object', properties: { account_id: { type: 'integer' } } }
    expect do
      registry.register(name: 'peek_shop', description: 'Tenant leak', parameters: tenant_schema) { { ok: true } }
    end.to raise_error(ArgumentError, 'tenant_argument_forbidden')
  end

  it 'validates allowlisted tool arguments strictly and rejects unknown tools or bad payloads' do
    registry.register(name: 'search_catalogue', description: 'Search products', parameters: search_schema) { { ok: true } }

    failures = [
      ['drop_database', {}, 'unknown_tool'],
      ['search_catalogue', 'not-a-hash', 'invalid_arguments'],
      ['search_catalogue', { 'query' => 'panjabi', 'account_id' => 99 }, 'unexpected_argument'],
      ['search_catalogue', {}, 'missing_argument'],
      ['search_catalogue', { 'query' => 'panjabi', 'limit' => 50 }, 'invalid_argument_range'],
      ['search_catalogue', { 'query' => 'panjabi', 'category' => 'shoes' }, 'invalid_argument_value'],
      ['search_catalogue', { 'query' => "bad\0byte" }, 'invalid_argument_type']
    ]
    observed = failures.map { |name, args, _| [name, registry.validate(name, args).error] }
    expect(observed).to eq(failures.map { |name, _, code| [name, code] })

    valid = registry.validate('search_catalogue', { 'query' => 'cotton panjabi', 'limit' => 3, 'category' => 'panjabi' })
    expect(valid).to have_attributes(ok?: true, arguments: { 'query' => 'cotton panjabi', 'limit' => 3, 'category' => 'panjabi' })
  end

  it 'injects trusted AssistantContext, bounds oversized results, and catches unexpected tool errors safely' do
    received_context = nil
    registry.register(name: 'search_catalogue', description: 'Search', parameters: search_schema) do |arguments:, context:|
      received_context = context
      { ok: true, data: { query: arguments['query'], account_id: context.account_id } }
    end
    registry.register(name: 'oversized_tool', description: 'Huge', parameters: { type: 'object', properties: {} }) do |**|
      { ok: true, data: { blob: 'x' * 1000 } }
    end
    registry.register(name: 'failing_tool', description: 'Boom', parameters: { type: 'object', properties: {} }) do |**|
      raise StandardError, 'secret database password'
    end

    ok = registry.execute(name: 'search_catalogue', arguments: { 'query' => 'panjabi' }, context: context, max_result_bytes: 512)
    expect(received_context).to eq(context)
    expect(ok).to eq({ ok: true, data: { query: 'panjabi', account_id: 42 } })

    huge = registry.execute(name: 'oversized_tool', arguments: {}, context: context, max_result_bytes: 256)
    expect(huge).to include(ok: false, error: 'tool_result_too_large')

    failed = registry.execute(name: 'failing_tool', arguments: {}, context: context, max_result_bytes: 512)
    expect(failed).to include(ok: false, error: 'tool_execution_failed')
    expect(failed.to_s).not_to include('secret database password')
  end

  it 'gives the remaining turn time only to tools registered as timed' do
    budgets = []
    registry.register(name: 'timed_tool', description: 'Timed', parameters: { type: 'object', properties: {} }, timed: true) do |time_budget:, **|
      budgets << time_budget
      { ok: true, data: {} }
    end
    registry.register(name: 'plain_tool', description: 'Plain', parameters: { type: 'object', properties: {} }) do |arguments:, context:|
      { ok: true, data: { keys: arguments.keys, account_id: context.account_id } }
    end

    expect(registry.execute(name: 'timed_tool', arguments: {}, context: context, max_result_bytes: 512, time_budget: 12.5)).to include(ok: true)
    expect(registry.execute(name: 'plain_tool', arguments: {}, context: context, max_result_bytes: 512, time_budget: 12.5)).to include(ok: true)
    expect(budgets).to eq([12.5])
  end

  it 'recursively rejects forbidden tenant keys, opaque objects, untyped arrays, and excessive depth at registration' do
    nested_tenant = {
      type: 'object',
      properties: { filter: { type: 'object', properties: { tenant_id: { type: 'integer' } } } }
    }
    expect { registry.register(name: 'nested_tenant', description: 'Bad', parameters: nested_tenant) { { ok: true } } }
      .to raise_error(ArgumentError, 'tenant_argument_forbidden')

    array_tenant = {
      type: 'object',
      properties: { filters: { type: 'array', items: { type: 'object', properties: { shopId: { type: 'string' } } } } }
    }
    expect { registry.register(name: 'array_tenant', description: 'Bad', parameters: array_tenant) { { ok: true } } }
      .to raise_error(ArgumentError, 'tenant_argument_forbidden')

    opaque_object = { type: 'object', properties: { filter: { type: 'object' } } }
    expect { registry.register(name: 'opaque_obj', description: 'Bad', parameters: opaque_object) { { ok: true } } }
      .to raise_error(ArgumentError, 'nested_object_properties_required')

    untyped_array = { type: 'object', properties: { tags: { type: 'array' } } }
    expect { registry.register(name: 'untyped_arr', description: 'Bad', parameters: untyped_array) { { ok: true } } }
      .to raise_error(ArgumentError, 'array_items_schema_required')

    deep = (0..5).reduce({ type: 'string' }) { |inner, idx| { type: 'object', properties: { "level_#{idx}" => inner } } }
    expect { registry.register(name: 'too_deep', description: 'Bad', parameters: deep) { { ok: true } } }
      .to raise_error(ArgumentError, 'tool_schema_too_deep')
  end

  it 'recursively validates nested objects and arrays, rejecting unknown properties and forbidden tenant keys' do
    nested_schema = {
      type: 'object',
      properties: {
        filter: {
          type: 'object',
          properties: {
            category: { type: 'string', maxLength: 40 },
            max_price: { type: 'integer', minimum: 1 }
          },
          required: ['category']
        },
        items: {
          type: 'array',
          maxItems: 3,
          items: {
            type: 'object',
            properties: {
              sku: { type: 'string', minLength: 1, maxLength: 20 }
            },
            required: ['sku']
          }
        }
      },
      required: ['filter']
    }
    registry.register(name: 'filter_catalogue', description: 'Filter products', parameters: nested_schema) { { ok: true } }
    registry.definitions.sole.parameters.dig('properties', 'filter', 'properties')['account_id'] = { 'type' => 'integer' }

    valid = registry.validate(
      'filter_catalogue',
      { filter: { category: 'panjabi', max_price: 2000 }, items: [{ sku: 'PNJ-01' }] }
    )
    expect(valid).to have_attributes(
      ok?: true,
      arguments: { 'filter' => { 'category' => 'panjabi', 'max_price' => 2000 }, 'items' => [{ 'sku' => 'PNJ-01' }] }
    )

    failures = [
      [{ 'filter' => { 'category' => 'panjabi', 'account_id' => 9 } }, 'unexpected_argument'],
      [{ 'filter' => { 'category' => 'panjabi', 'unknown' => 'x' } }, 'unexpected_argument'],
      [{ 'filter' => {} }, 'missing_argument'],
      [{ 'filter' => { 'category' => 'panjabi', 'max_price' => 0 } }, 'invalid_argument_range'],
      [{ 'filter' => { 'category' => 'panjabi' }, 'items' => [{ 'sku' => 'PNJ-01', 'tenant_id' => 2 }] }, 'unexpected_argument'],
      [{ 'filter' => { 'category' => 'panjabi' }, 'items' => [{}] }, 'missing_argument'],
      [{ 'filter' => { 'category' => 'panjabi' }, 'items' => [{ 'sku' => "bad\0sku" }] }, 'invalid_argument_type']
    ]
    observed = failures.map { |args, _| registry.validate('filter_catalogue', args).error }
    expect(observed).to eq(failures.map(&:last))
  end
end
