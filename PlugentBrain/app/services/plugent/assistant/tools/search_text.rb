# frozen_string_literal: true

module Plugent::Assistant::Tools::SearchText
  # Normalize stored text before filtering so mixed digit scripts survive the candidate cap.
  def self.normalized(expression)
    matching = Plugent::Assistant::Tools::TextMatching
    nfkc = Arel::Nodes::NamedFunction.new('pg_catalog.normalize', [expression, Arel::Nodes.build_quoted('NFKC')])
    digits = [matching::BANGLA_DIGITS, matching::ASCII_DIGITS].map { |value| Arel::Nodes.build_quoted(value) }
    Arel::Nodes::NamedFunction.new('translate', [nfkc, *digits])
  end
end
