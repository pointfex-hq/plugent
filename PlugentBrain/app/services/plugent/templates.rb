# frozen_string_literal: true

class Plugent::Templates
  DEFINITIONS = {
    'fashion' => {
      version: 1, kind: 'product', tone: 'friendly', fields: %w[size colour].freeze,
      sample_reply: 'I can check the available sizes and colours for you.'
    }.freeze,
    'electronics' => {
      version: 1, kind: 'product', tone: 'professional', fields: %w[ram_gb warranty_months].freeze,
      sample_reply: 'I can check the specifications and warranty in our catalogue.'
    }.freeze,
    'food' => {
      version: 1, kind: 'product', tone: 'friendly', fields: %w[portion allergens].freeze,
      sample_reply: 'I can share the available portions and recorded allergen information.'
    }.freeze,
    'beauty' => {
      version: 1, kind: 'product', tone: 'friendly', fields: %w[shade volume_ml].freeze,
      sample_reply: 'I can check which shades and sizes are listed for this product.'
    }.freeze,
    'other' => {
      version: 1, kind: 'product', tone: 'professional', fields: %w[material unit].freeze,
      sample_reply: 'I can check the product details we have on file.'
    }.freeze,
    'services' => {
      version: 1, kind: 'service', tone: 'professional', fields: %w[duration_minutes].freeze,
      sample_reply: 'Tell me which service you need so I can help you check the details.'
    }.freeze
  }.freeze

  INTEGER_FIELDS = { 'duration_minutes' => 1..1_440, 'ram_gb' => 1..10_000,
                     'warranty_months' => 0..240, 'volume_ml' => 1..1_000_000 }.freeze

  BLANK = { version: 1, kind: 'product', tone: 'professional', fields: [].freeze, sample_reply: '' }.freeze

  def self.fetch(key)
    return BLANK if key == 'blank'

    DEFINITIONS.fetch(key)
  end

  def self.all
    DEFINITIONS.map { |key, template| template.merge(key: key) }
  end
end
