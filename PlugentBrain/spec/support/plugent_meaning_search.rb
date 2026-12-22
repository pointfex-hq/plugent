# frozen_string_literal: true

# Helpers for meaning-search specs: a restricted runtime role with the local grants, and a fake encoder
# that maps text to a few fixed directions so a query and a passage about one concept are identical.
module PlugentMeaningSearch
  class ConceptEncoder
    def initialize(concepts)
      @concepts = concepts
    end

    def vector(text)
      index = @concepts.find { |pattern, _index| text.match?(pattern) }&.last || (Plugent::Assistant::TextEncoder::DIMENSIONS - 1)
      Array.new(Plugent::Assistant::TextEncoder::DIMENSIONS, 0.0).tap { |values| values[index] = 1.0 }
    end

    def passages(texts, **) = texts.map { |text| vector(text) }
    def query(text, **) = vector(text)
  end

  def create_restricted_role!(connection, role_name)
    drop_restricted_role!(connection, role_name)
    connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
    connection.execute("GRANT USAGE ON SCHEMA public TO #{role_name}")
    connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{role_name}")
    File.readlines(Rails.root.join('../ops/local/phase1-runtime.sql')).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
      connection.execute(statement.gsub('gate1_runtime', role_name))
    end
  end

  def drop_restricted_role!(connection, role_name)
    return unless connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(role_name)}")

    connection.execute("DROP OWNED BY #{role_name}")
    connection.execute("DROP ROLE #{role_name}")
  end

  def as_role(connection, role_name)
    connection.execute("SET ROLE #{role_name}")
    yield
  ensure
    connection.execute('RESET ROLE')
  end
end
