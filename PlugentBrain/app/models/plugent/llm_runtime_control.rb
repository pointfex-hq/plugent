# frozen_string_literal: true

class Plugent::LlmRuntimeControl < ApplicationRecord
  self.table_name = 'plugent.llm_runtime_controls'

  # Serialize the dispatch decision with pause/switch updates, never with HTTP.
  def self.dispatch_allowed?(generation)
    return true if generation.nil?

    control = lock('FOR SHARE').find_by(singleton_key: Plugent::Assistant::LlmControlStore::SINGLETON_KEY)
    control && !control.paused? && !control.draining? && control.generation == generation
  end

  validates :singleton_key, presence: true, uniqueness: true
  validates :generation, numericality: { only_integer: true, greater_than: 0 }
end
