# frozen_string_literal: true

class Plugent::Templates
  DEFINITIONS = {
    'fashion' => {
      version: 1, kind: 'product', tone: 'friendly', fields: %w[size colour].freeze,
      sample_reply: 'I can check the available sizes and colours for you.'
    }.freeze,
    'services' => {
      version: 1, kind: 'service', tone: 'professional', fields: %w[duration_minutes].freeze,
      sample_reply: 'Tell me which service you need so I can help you check the details.'
    }.freeze
  }.freeze

  def self.fetch(key)
    DEFINITIONS.fetch(key)
  end

  def self.all
    DEFINITIONS.map { |key, template| template.merge(key: key) }
  end
end
