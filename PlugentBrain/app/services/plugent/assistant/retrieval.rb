# frozen_string_literal: true

module Plugent::Assistant
  class Retrieval
    LIMIT = 5
    VARIANT_LIMIT = 12
    QUERY_LIMIT = 120
    RELATED_CATEGORY = { 'coats' => 'jackets', 'jackets' => 'coats' }.freeze

    def initialize(account_id:, actor:)
      @account_id = account_id
      @actor = actor
    end

    def call(query: nil, item_id: nil, lexical: nil, scope_sku: nil)
      validate_input!(query, item_id)
      validate_input!(scope_sku, nil) if scope_sku
      term = query.to_s.unicode_normalize(:nfkc).strip
      with_published_shop do |account|
        items = if scope_sku
                  Plugent::Facts.source::CatalogueItem.where(account_id: account.id, status: 'visible', normalized_sku: scope_sku).limit(1).to_a
                else
                  matching_items(account.id, term, item_id, lexical)
                end
        {
          catalogue: catalogue_facts(account.id, items),
          knowledge: knowledge_facts(account.id, term, lexical, items.one? ? items.first : nil),
          delivery: delivery_facts(account.id)
        }
      end
    end

    def sales(route)
      with_published_shop do |account|
        visible = Plugent::Facts.source::CatalogueItem.where(account_id: account.id, status: 'visible', kind: 'product')
        available = visible.where(price_mode: 'fixed').where.not(price_bdt: nil).where(stock: 1..)
        variants = Plugent::Facts.source::CatalogueVariant.where(account_id: account.id)
        linked = variants.where("catalogue_item_id = #{Plugent::Facts.source::CatalogueItem.table_name}.id")
        available = available.where(linked.arel.exists.not.or(linked.where(stock: 1..).arel.exists))
        rows = sales_rows(route, account.id, available)
        rows && rows.map do |row|
          row.slice(:id, :revision, :name, :category, :stock).merge('price_bdt' => format_money(row.price_bdt))
        end
      end
    end

    def offer(question:, query:, item_id:, lexical:)
      validate_input!(query, item_id)
      with_published_shop do |account|
        items = matching_items(account.id, query.to_s, nil, lexical)
        items = matching_items(account.id, '', item_id, nil) if query.nil? && item_id && items.empty?
        item = items.one? ? items.first : nil
        scope = Plugent::Facts.source::KnowledgeEntry.where(account_id: account.id, timed_offer: true)
                                       .published_for_reply.where.not(expires_at: nil).applicable_to(item)
        records = scope.order(:id).limit(26).to_a
        records = records.size <= 25 ? records.select { |row| KnowledgeTopics.same_offer_subject?(question, row) } : []
        record = best_offer(records)
        { catalogue: catalogue_facts(account.id, items), offer: record && record.slice(:id, :revision, :title, :body) }
      end
    end

    private

    def with_published_shop(&)
      Plugent::Facts.published do
        Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true, &)
      end
    end

    def best_offer(records)
      scopes = [records.select(&:catalogue_item_id?), records.select(&:category?), records]
      candidates = scopes.find(&:any?)
      candidates.first if candidates&.one?
    end

    def sales_rows(route, account_id, available)
      case route[:intent]
      when 'category_search'
        exact = lexical_items(available, route.fetch(:lexical))
        category = route.fetch(:category)
        if (color = route[:color])
          return category_colour_matches(available.where(category: category), exact, color)
        end
        return exact if exact.any?

        related = RELATED_CATEGORY[category]
        available.where(category: [category, related].compact)
                 .order(Arel.sql(available.klass.sanitize_sql_array(['CASE WHEN category = ? THEN 0 ELSE 1 END', category])), :price_bdt, :id)
                 .limit(LIMIT)
      when 'budget'
        return unless route[:limit] && route[:category]

        available.where(category: route[:category]).where(price_bdt: ..route[:limit]).order(:price_bdt, :id).limit(LIMIT)
      when 'cheaper'
        anchors = matching_items(account_id, route[:query].to_s, route[:item_id], route[:lexical]).select { |row| row.kind == 'product' }
        return unless anchors.one? && anchors.first.category.present? && anchors.first.price_mode == 'fixed'

        anchor = anchors.first
        available.where(category: anchor.category).where('price_bdt < ?', anchor.price_bdt).order(:price_bdt, :id).limit(LIMIT)
      when 'compare'
        comparison_rows(route, available)
      end
    end

    def category_colour_matches(category_scope, exact, color)
      verified_colour = ->(item) { item.name.split('/').any? { |name| PhotoColourHint.from_catalogue(name) == color } }
      matches = exact.select(&verified_colour)
      return matches if matches.any?

      column = category_scope.klass.arel_table[:name]
      names = PhotoColourHint::NAMES.fetch(color)
      category_scope.where(names.map { |name| contains(column, name) }.reduce(&:or))
                    .order(:price_bdt, :id).limit(50).select(&verified_colour).take(LIMIT)
    end

    def comparison_rows(route, available)
      codes = Array(route[:codes])
      ids = Array(route[:item_ids])
      return codes.filter_map { |code| available.find_by(normalized_sku: code) } if codes.size == 2
      return unless codes.empty?

      if ids.size == 2 && ids.uniq.size == 2 && ids.all? { |id| id.is_a?(Integer) && id.positive? && id < 2**63 }
        return ids.filter_map { |id| available.find_by(id: id) }
      end
      return unless ids.empty?

      matches = lexical_items(available, route[:lexical])
      matches if matches.size == 2
    end

    def validate_input!(query, item_id)
      valid_query = query.nil? || (query.is_a?(String) && query.valid_encoding? && query.length <= QUERY_LIMIT && !query.include?("\0"))
      valid_item = item_id.nil? || (item_id.is_a?(Integer) && item_id.between?(1, (2**63) - 1))
      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', ['query']) unless valid_query
      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', ['item_id']) unless valid_item
    end

    def matching_items(account_id, term, item_id, lexical)
      scope = Plugent::Facts.source::CatalogueItem.where(account_id: account_id, status: 'visible')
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

      table = scope.klass.arel_table
      aliases = Arel::Nodes::InfixOperation.new('->>', table[:custom_fields], Arel::Nodes.build_quoted('assistant_aliases'))
      candidates = scope.where(terms.map { |word| contains(table[:name], word).or(contains(aliases, word)) }.reduce(&:or)).order(:id).limit(51).to_a
      return [] if candidates.size > 50

      exact = matching_names(candidates, words)
      return exact.take(LIMIT) if exact.any?

      modifiers = /\A(?:size|সাইজ|xs|s|m|l|xl|xxl|black|white|navy|red|blue|কালো|সাদা|লাল|নীল)\z/
      matching_names(candidates, words.reject { |word| modifiers.match?(word) }).take(LIMIT)
    end

    def matching_names(items, words)
      items.select do |item|
        names = item.name.split('/') + item.custom_fields.fetch('assistant_aliases', '').to_s.split(/[,;\n]/)
        names.any? do |name_part|
          phrase = words_for_phrase(name_part.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0-9'))
          phrase.any? && words.each_cons(phrase.length).any? { |window| window == phrase }
        end
      end
    end

    def words_for_phrase(text)
      text.scan(/[\p{L}\p{M}\p{N}]+/).map { |word| word.sub(/(?:-এর|ের|টার|টির|টা|টি|গুলোর|গুলো)\z/, '') }
    end

    def catalogue_facts(account_id, items)
      items.map do |item|
        variants = Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, catalogue_item_id: item.id).order(:id).limit(VARIANT_LIMIT)
        item.slice(:id, :revision, :kind, :name, :sku, :category, :price_mode, :stock).merge(
          'price_bdt' => format_money(item.price_bdt),
          'variants' => variants.map do |variant|
            variant.slice(:id, :revision, :options, :stock).merge('price_bdt' => format_money(variant.price_bdt))
          end
        )
      end
    end

    KNOWLEDGE_STOPWORDS = %w[what where which does about would should could have please tell your you can cover with from will this again kobe
                             bolben bolun ki ache ase hobe way face facing should point direction দিকে মুখ এবং অথবা আছে কি কিভাবে বলবেন সম্পর্কে আবার কবে].freeze

    def knowledge_facts(account_id, term, lexical, item)
      scope = Plugent::Facts.source::KnowledgeEntry.where(account_id: account_id).published_for_reply.applicable_to(item)
      ranked_knowledge(scope, item, term, lexical).map { |entry| entry.slice(:id, :revision, :kind, :title, :body, :aliases) }
    end

    def title_matches(scope, term)
      scope.where(contains(normalized_knowledge_text(scope.arel_table[:title]), term)) if term.present?
    end

    def title_and_body_matches(scope, text)
      return if text.blank?

      words = words_for_phrase(Router.new.normalize(text)).uniq - KNOWLEDGE_STOPWORDS
      words = words.select { |word| word.length >= 3 }
      return if words.empty? || words.size > 8

      table = scope.arel_table
      aliases = Arel::Nodes::NamedFunction.new('array_to_string', [table[:aliases], Arel::Nodes.build_quoted(' ')])
      words.reduce(scope) do |relation, word|
        matches = [table[:title], table[:body], aliases].map { |field| contains(normalized_knowledge_text(field), word) }
        relation.where(matches.reduce(&:or))
      end
    end

    def normalized_knowledge_text(column)
      normalized = Arel::Nodes::NamedFunction.new('normalize', [column])
      Arel::Nodes::NamedFunction.new('translate', [normalized, Arel::Nodes.build_quoted('০১২৩৪৫৬৭৮৯'), Arel::Nodes.build_quoted('0123456789')])
    end

    def ranked_knowledge(scope, item, term, lexical)
      tiers = [scope]
      if item
        tiers = [scope.where(catalogue_item_id: item.id), scope.where.not(category: nil), scope.where(catalogue_item_id: nil, category: nil)]
      end

      tiers.each do |tier|
        rows = knowledge_matches(tier, term, lexical)
        return rows if rows.any?
      end
      []
    end

    def knowledge_matches(scope, term, lexical)
      titles = title_matches(scope, term)&.order(:id)&.limit(LIMIT)&.to_a
      return titles if titles.present?

      title_and_body_matches(scope, term.presence || lexical)&.order(:id)&.limit(LIMIT)&.to_a || []
    end

    def delivery_facts(account_id)
      setting = Plugent::Facts.source::BusinessSetting.find_by(account_id: account_id)
      return unless setting&.delivery_configured?
      return if Plugent::Assistant::DeliveryPolicyEligibility.qualifying_policies?(account_id: account_id)

      fees = if setting.delivery_mode == 'flat'
               setting.slice(:delivery_fee_bdt)
             else
               setting.slice(:delivery_fee_inside_dhaka_bdt, :delivery_fee_outside_dhaka_bdt)
             end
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
