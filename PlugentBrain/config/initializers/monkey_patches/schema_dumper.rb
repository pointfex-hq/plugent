# When working with experimental extensions, which doesn't have support on all providers
# This monkey patch will help us to ignore the extensions when dumping the schema
# Additionally we will also ignore the tables associated with those features and exentions

# Once the feature stabilizes, we can remove the tables/extension from the ignore list
# Ensure you write appropriate migrations when you do that.

module ActiveRecord
  module ConnectionAdapters
    module PostgreSQL
      class SchemaDumper < ConnectionAdapters::SchemaDumper
        cattr_accessor :ignore_extentions, default: []

        private

        def trailer(stream)
          if @connection.data_source_exists?('plugent.catalogue_items')
            stream.puts "  require_relative 'plugent/catalogue_schema_v1'"
            stream.puts '  PlugentCatalogueSchemaV1.install(connection, force: :cascade)'
          end
          if @connection.data_source_exists?('plugent.setup_profiles')
            stream.puts "  require_relative 'plugent/setup_schema_v1'"
            stream.puts '  PlugentSetupSchemaV1.install(connection, force: :cascade)'
          end
          if @connection.data_source_exists?('plugent.import_previews')
            stream.puts "  require_relative 'plugent/import_schema_v1'"
            stream.puts '  PlugentImportSchemaV1.install(connection, force: :cascade)'
          end
          if @connection.data_source_exists?('plugent.catalogue_images')
            stream.puts "  require_relative 'plugent/catalogue_details_schema_v1'"
            stream.puts "  require_relative 'plugent/import_retention_v1'"
            stream.puts '  PlugentCatalogueDetailsSchemaV1.install(connection, force: :cascade)'
            stream.puts '  PlugentImportRetentionV1.install(connection)'
          end
          super
        end

        def extensions(stream)
          extensions = @connection.extensions
          return unless extensions.any?

          stream.puts '  # These extensions should be enabled to support this database'
          extensions.sort.each do |extension|
            stream.puts "  enable_extension #{extension.inspect}" unless ignore_extentions.include?(extension)
          end
          stream.puts
        end
      end
    end
  end
end
