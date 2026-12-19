# frozen_string_literal: true

require_relative 'catalogue_schema_v1'

# Tighten only human reads. The assistant keeps its separate public projection.
module PlugentOwnerCatalogueV1
  def self.install(connection)
    replace(connection, '1')
    connection.execute('ALTER POLICY catalogue_read ON plugent.catalogue_items RENAME TO owner_catalogue_read')
  end

  def self.uninstall(connection)
    connection.execute('ALTER POLICY owner_catalogue_read ON plugent.catalogue_items RENAME TO catalogue_read')
    replace(connection, '0, 1')
  end

  def self.replace(connection, roles)
    scope = format(PlugentCatalogueSchemaV1::MEMBER, roles)
    connection.execute("ALTER POLICY catalogue_read ON plugent.catalogue_items USING (#{scope})")
    %w[catalogue_variants catalogue_images].each do |table|
      member = scope.gsub('catalogue_items.account_id', "#{table}.account_id")
      connection.execute(<<~SQL)
        ALTER POLICY member_read ON plugent.#{table} USING (
          #{member} AND EXISTS (
            SELECT 1 FROM plugent.catalogue_items parent
            WHERE parent.account_id = #{table}.account_id
              AND parent.id = #{table}.catalogue_item_id
              AND parent.status <> 'archived'
          )
        )
      SQL
    end
  end

  private_class_method :replace
end
