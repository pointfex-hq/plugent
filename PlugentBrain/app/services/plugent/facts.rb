# frozen_string_literal: true

# Keep edit forms on their original models. Shared eligibility helpers must
# resolve all parents and aliases against the same snapshot as the root row.
module Plugent::Facts
  module Published
    class CatalogueItem < Plugent::CatalogueItem
      self.table_name = 'plugent.live_catalogue_items'
    end

    class KnowledgeEntry < Plugent::KnowledgeEntry
      self.table_name = 'plugent.live_knowledge_entries'
    end

    class BusinessSetting < Plugent::BusinessSetting
      self.table_name = 'plugent.live_business_settings'
    end

    class ShopField < Plugent::ShopField
      self.table_name = 'plugent.live_shop_fields'
    end

    class CatalogueVariant < Plugent::CatalogueVariant
      self.table_name = 'plugent.live_catalogue_variants'
    end
  end

  def self.source
    ActiveSupport::IsolatedExecutionState[:plugent_published] ? Published : Plugent
  end

  def self.published
    previous = ActiveSupport::IsolatedExecutionState[:plugent_published]
    ActiveSupport::IsolatedExecutionState[:plugent_published] = true
    yield
  ensure
    ActiveSupport::IsolatedExecutionState[:plugent_published] = previous
  end
end
