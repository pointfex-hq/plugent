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
          emit_plugent_search_helpers(stream)
        end

        def emit_plugent_table_helpers(stream)
          [
            ['plugent.catalogue_items', 'catalogue_schema_v1', 'PlugentCatalogueSchemaV1'],
            ['plugent.setup_profiles', 'setup_schema_v1', 'PlugentSetupSchemaV1'],
            ['plugent.import_previews', 'import_schema_v1', 'PlugentImportSchemaV1'],
            ['plugent.catalogue_images', 'catalogue_details_schema_v1', 'PlugentCatalogueDetailsSchemaV1'],
            ['plugent.llm_attempt_ledgers', 'llm_spend_schema_v1', 'PlugentLlmSpendSchemaV1'],
            ['plugent.llm_runtime_controls', 'llm_controls_schema_v1', 'PlugentLlmControlsSchemaV1'],
            ['plugent.knowledge_gaps', 'knowledge_gaps_schema_v1', 'PlugentKnowledgeGapsSchemaV1']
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
          emit_plugent_owner_extensions(stream)
        end

        def emit_plugent_owner_extensions(stream)
          return unless @connection.data_source_exists?('plugent.shop_fields')

          emit_plugent_helper(stream, 'shop_fields_schema_v1', 'PlugentShopFieldsSchemaV1',
                              force: true)
          return unless plugent_column?('plugent.business_settings', :flat_fee_confirmed)

          emit_plugent_helper(stream, 'fee_confirmation_schema_v1', 'PlugentFeeConfirmationSchemaV1')
          return unless plugent_column?('plugent.variant_identities', :option_order)

          emit_plugent_helper(stream, 'option_order_schema_v1', 'PlugentOptionOrderSchemaV1')
          return unless plugent_column?('plugent.knowledge_entries', :topic_revision)

          emit_plugent_helper(stream, 'knowledge_scope_schema_v1', 'PlugentKnowledgeScopeSchemaV1')
          return unless plugent_policy_exists?('catalogue_items', 'owner_catalogue_read')

          emit_plugent_helper(stream, 'owner_catalogue_v1', 'PlugentOwnerCatalogueV1')
          if @connection.data_source_exists?('plugent.publication_versions')
            emit_plugent_helper(stream, 'publication_version_schema_v1', 'PlugentPublicationVersionSchemaV1', force: true)
          end
          emit_plugent_helper(stream, 'preview_transcript_schema_v1', 'PlugentPreviewTranscriptSchemaV1', force: true) if @connection.data_source_exists?('plugent.preview_transcript_turns')
          emit_plugent_helper(stream, 'publication_boundary_v1', 'PlugentPublicationBoundaryV1') if @connection.data_source_exists?('plugent.publication_requests')
        end

        # Emitted last: the table only needs accounts, the vector extension and the plugent schema.
        def emit_plugent_search_helpers(stream)
          if @connection.data_source_exists?('plugent.search_embeddings')
            emit_plugent_helper(stream, 'search_embeddings_schema_v1', 'PlugentSearchEmbeddingsSchemaV1', force: true)
          end
          # After the spend tables, which the trailer recreates without these columns.
          return unless plugent_column?('plugent.llm_attempt_ledgers', :cached_input_tokens)

          emit_plugent_helper(stream, 'llm_cache_usage_schema_v1', 'PlugentLlmCacheUsageSchemaV1')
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
          functions = Arel::Table.new(:pg_proc)
          schemas = Arel::Table.new(:pg_namespace)
          query = functions.project(functions[:oid]).join(schemas).on(schemas[:oid].eq(functions[:pronamespace]))
          query.where(schemas[:nspname].eq('plugent')).where(functions[:proname].eq(name))
          @connection.select_value(query.take(1)).present?
        end

        def plugent_policy_exists?(table, policy)
          policies = Arel::Table.new(:pg_policies)
          query = policies.project(policies[:policyname]).where(policies[:schemaname].eq('plugent'))
          query.where(policies[:tablename].eq(table)).where(policies[:policyname].eq(policy))
          @connection.select_value(query.take(1)).present?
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
