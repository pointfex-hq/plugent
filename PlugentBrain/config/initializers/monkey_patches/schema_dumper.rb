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
          plugent_schema_trailer(stream)
          super
        end

        def plugent_schema_trailer(stream)
          emit_plugent_table_helpers(stream)
          emit_plugent_extension_helpers(stream)
        end

        def emit_plugent_table_helpers(stream)
          [
            ['plugent.catalogue_items', 'catalogue_schema_v1', 'PlugentCatalogueSchemaV1'],
            ['plugent.setup_profiles', 'setup_schema_v1', 'PlugentSetupSchemaV1'],
            ['plugent.import_previews', 'import_schema_v1', 'PlugentImportSchemaV1'],
            ['plugent.catalogue_images', 'catalogue_details_schema_v1', 'PlugentCatalogueDetailsSchemaV1'],
            ['plugent.llm_attempt_ledgers', 'llm_spend_schema_v1', 'PlugentLlmSpendSchemaV1'],
            ['plugent.llm_runtime_controls', 'llm_controls_schema_v1', 'PlugentLlmControlsSchemaV1']
          ].each do |table, file, constant|
            emit_plugent_helper(stream, file, constant, force: true) if @connection.data_source_exists?(table)
          end
        end

        def emit_plugent_extension_helpers(stream)
          if @connection.data_source_exists?('plugent.import_previews') && plugent_function_exists?('trim_expired_imports')
            emit_plugent_helper(stream, 'import_retention_v1', 'PlugentImportRetentionV1')
          end
          [
            ['plugent.catalogue_images', :photo_embedding, 'catalogue_photo_schema_v1', 'PlugentCataloguePhotoSchemaV1'],
            ['plugent.knowledge_entries', :private_entry, 'knowledge_publication_schema_v1', 'PlugentKnowledgePublicationSchemaV1'],
            ['plugent.business_settings', :assistant_enabled, 'assistant_preferences_schema_v1', 'PlugentAssistantPreferencesSchemaV1'],
            ['plugent.knowledge_entries', :aliases, 'knowledge_aliases_schema_v1', 'PlugentKnowledgeAliasesSchemaV1']
          ].each do |table, column, file, constant|
            emit_plugent_helper(stream, file, constant) if plugent_column?(table, column)
          end
          return unless plugent_policy_exists?('catalogue_items', 'assistant_read')

          emit_plugent_helper(stream, 'assistant_runtime_schema_v1', 'PlugentAssistantRuntimeSchemaV1')
        end

        def emit_plugent_helper(stream, file, constant, force: false)
          stream.puts "  require_relative 'plugent/#{file}'"
          args = force ? 'connection, force: :cascade' : 'connection'
          stream.puts "  #{constant}.install(#{args})"
        end

        def plugent_column?(table, column)
          @connection.data_source_exists?(table) && @connection.column_exists?(table, column)
        end

        def plugent_function_exists?(name)
          sql = <<~SQL.squish
            SELECT 1 FROM pg_proc proc
            JOIN pg_namespace ns ON ns.oid = proc.pronamespace
            WHERE ns.nspname = 'plugent' AND proc.proname = #{@connection.quote(name)}
          SQL
          @connection.select_value(sql).present?
        end

        def plugent_policy_exists?(table, policy)
          sql = <<~SQL.squish
            SELECT 1 FROM pg_policies
            WHERE schemaname = 'plugent'
              AND tablename = #{@connection.quote(table)}
              AND policyname = #{@connection.quote(policy)}
          SQL
          @connection.select_value(sql).present?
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
