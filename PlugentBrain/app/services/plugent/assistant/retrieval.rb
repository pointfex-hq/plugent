# frozen_string_literal: true

module Plugent::Assistant
  class Retrieval
    LIMIT = 5
    VARIANT_LIMIT = 12
    QUERY_LIMIT = 120

    def initialize(account_id:, actor:)
      @account_id = account_id
      @actor = actor
    end

    def call(query: nil, item_id: nil, lexical: nil)
      validate_input!(query, item_id)
      term = query.to_s.unicode_normalize(:nfkc).strip
      Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true) do |account|
        items = matching_items(account.id, term, item_id, lexical)
        {
          catalogue: catalogue_facts(account.id, items),
          knowledge: knowledge_facts(account.id, term),
          delivery: delivery_facts(account.id)
        }
      end
    end

    private

    def validate_input!(query, item_id)
      valid_query = query.nil? || (query.is_a?(String) && query.valid_encoding? && query.length <= QUERY_LIMIT && !query.include?("\0"))
      valid_item = item_id.nil? || (item_id.is_a?(Integer) && item_id.between?(1, (2**63) - 1))
      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', ['query']) unless valid_query
      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', ['item_id']) unless valid_item
    end

    def matching_items(account_id, term, item_id, lexical)
      scope = Plugent::CatalogueItem.where(account_id: account_id, status: 'visible')
      return scope.where(id: item_id).to_a if item_id
      return lexical_items(scope, lexical) if term.empty? && lexical.present?
      return [] if term.empty?

      exact = scope.find_by(normalized_sku: term.downcase)
      return [exact] if exact

      scope.where(contains(scope.klass.arel_table[:name], term)).order(:id).limit(LIMIT).to_a
    end

    def lexical_items(scope, text)
      words = words_for_phrase(text)
      # Match a whole saved name only. Partial or ambiguous names require clarification.
      return [] unless words.size.between?(1, 40)

      terms = words.uniq.select { |word| word.length >= 3 }
      return [] if terms.empty?

      name = scope.klass.arel_table[:name]
      candidates = scope.where(terms.map { |word| contains(name, word) }.reduce(&:or)).order(:id).limit(51).to_a
      return [] if candidates.size > 50

      candidates.select do |item|
        item.name.unicode_normalize(:nfkc).downcase.split('/').any? do |name_part|
          phrase = words_for_phrase(name_part)
          phrase.any? && words.each_cons(phrase.length).any? { |window| window == phrase }
        end
      end.take(LIMIT)
    end

    def words_for_phrase(text)
      text.scan(/[\p{L}\p{M}\p{N}]+/).map { |word| word.sub(/ের\z/, '') }
    end

    def catalogue_facts(account_id, items)
      items.map do |item|
        variants = Plugent::CatalogueVariant.where(account_id: account_id, catalogue_item_id: item.id).order(:id).limit(VARIANT_LIMIT)
        item.slice(:id, :revision, :kind, :name, :sku, :category, :price_mode, :stock).merge(
          'price_bdt' => format_money(item.price_bdt),
          'variants' => variants.map do |variant|
            variant.slice(:id, :revision, :options, :stock).merge('price_bdt' => format_money(variant.price_bdt))
          end
        )
      end
    end

    def knowledge_facts(account_id, term)
      return [] if term.empty?

      table = Plugent::KnowledgeEntry.arel_table
      Plugent::KnowledgeEntry.where(account_id: account_id, active: true)
                             .where(contains(table[:title], term))
                             .order(:id).limit(LIMIT).map { |entry| entry.slice(:id, :revision, :kind, :title, :body) }
    end

    def delivery_facts(account_id)
      setting = Plugent::BusinessSetting.find_by(account_id: account_id)
      return unless setting

      fees = setting.slice(:delivery_fee_bdt, :delivery_fee_inside_dhaka_bdt, :delivery_fee_outside_dhaka_bdt)
      setting.slice(:id, :revision).merge(fees.transform_values { |amount| format_money(amount) })
    end

    def contains(column, term)
      escaped = ActiveRecord::Base.sanitize_sql_like(term, '!')
      column.matches("%#{escaped}%", '!')
    end

    def format_money(amount)
      Plugent::Money.format(amount) unless amount.nil?
    end
  end
end
