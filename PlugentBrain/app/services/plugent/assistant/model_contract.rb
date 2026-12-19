# frozen_string_literal: true

class Plugent::Assistant::ModelContract
  INTENTS = %w[price stock faq delivery unknown].freeze
  TOPICS = %w[opening payment return discount warranty].freeze
  OPENINGS = %w[direct warm].freeze
  ADVICE = %w[none compare_options confirm_requirements].freeze

  def self.interpret(output)
    data = object(output)
    return unless data && INTENTS.include?(data['intent'])

    if data['intent'] == 'faq'
      data if data.keys.sort == %w[intent topic] && TOPICS.include?(data['topic'])
    elsif data.keys == ['intent']
      data
    end
  end

  def self.compose(output, count)
    data = object(output)
    return unless data && data.keys.sort == %w[advice opening order]
    return unless OPENINGS.include?(data['opening']) && ADVICE.include?(data['advice'])

    data if complete_order?(data['order'], count)
  end

  def self.object(output)
    return unless output.is_a?(String) && output.bytesize <= 512

    data = JSON.parse(output)
    data if data.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end

  def self.complete_order?(order, count)
    order.is_a?(Array) && order.all?(Integer) && order.sort == (0...count).to_a
  end

  private_class_method :object, :complete_order?
end
