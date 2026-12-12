# frozen_string_literal: true

# Least-privilege read-only RLS policies for non-human assistant execution.
# Shared by versioned migrations and fresh schema loads.
module PlugentAssistantRuntimeSchemaV1
  TABLES = %w[
    catalogue_items
    catalogue_variants
    catalogue_images
    knowledge_entries
    business_settings
  ].freeze

  def self.install(connection)
    TABLES.each do |table|
      qualified = "plugent.#{table}"
      connection.execute("DROP POLICY IF EXISTS assistant_read ON #{qualified}")
      connection.execute("CREATE POLICY assistant_read ON #{qualified} FOR SELECT USING (#{policy_for(table)})")
    end
  end

  def self.uninstall(connection)
    TABLES.each do |table|
      connection.execute("DROP POLICY IF EXISTS assistant_read ON plugent.#{table}")
    end
  end

  def self.policy_for(table)
    scope = base_scope(table)
    case table
    when 'catalogue_items'
      "#{scope} AND catalogue_items.status = 'visible'"
    when 'catalogue_variants', 'catalogue_images'
      "#{scope} AND #{visible_parent_scope(table)}"
    when 'knowledge_entries'
      "#{scope} AND knowledge_entries.active = true AND knowledge_entries.private_entry = false " \
      'AND (knowledge_entries.expires_at IS NULL OR knowledge_entries.expires_at > CURRENT_TIMESTAMP)'
    when 'business_settings'
      scope
    else
      raise ArgumentError, "Unsupported assistant table: #{table}"
    end
  end

  def self.base_scope(table)
    <<~SQL.squish
      current_setting('plugent.runtime_role', true) = 'assistant'
      AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
      AND #{table}.account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint
      AND EXISTS (
        SELECT 1 FROM public.accounts account
        WHERE account.id = #{table}.account_id
          AND account.status = 0
          AND COALESCE(account.custom_attributes ->> 'marked_for_deletion_at', '') = ''
      )
    SQL
  end

  def self.visible_parent_scope(table)
    <<~SQL.squish
      EXISTS (
        SELECT 1 FROM plugent.catalogue_items parent
        WHERE parent.account_id = #{table}.account_id
          AND parent.id = #{table}.catalogue_item_id
          AND parent.status = 'visible'
      )
    SQL
  end

  private_class_method :policy_for, :base_scope, :visible_parent_scope
end
