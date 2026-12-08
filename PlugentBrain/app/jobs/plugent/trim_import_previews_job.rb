# frozen_string_literal: true

class Plugent::TrimImportPreviewsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    function = Arel::Nodes::NamedFunction.new('plugent.trim_expired_imports', [])
    Plugent::ImportPreview.connection_pool.with_connection do |connection|
      connection.select_value(Arel::SelectManager.new.project(function))
    end
  end
end
