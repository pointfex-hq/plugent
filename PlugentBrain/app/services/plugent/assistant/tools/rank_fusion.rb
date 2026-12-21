# frozen_string_literal: true

# Merges the keyword-and-spelling order with the meaning order by reciprocal rank (docs/SEARCH-AND-CACHING-PLAN.md B5).
# A row found both ways rises. At equal rank the keyword row comes first, so without meaning matches the order is
# exactly the keyword order.
module Plugent::Assistant::Tools::RankFusion
  K = 60

  module_function

  def merge(lexical, meaning)
    scores = Hash.new(0.0)
    rows = {}
    [lexical, meaning].each do |list|
      list.each_with_index do |row, index|
        scores[row.id] += 1.0 / (K + index + 1)
        rows[row.id] ||= row
      end
    end
    lexical_rank = lexical.each_with_index.to_h { |row, index| [row.id, index] }
    rows.values.sort_by { |row| [-scores[row.id], lexical_rank.fetch(row.id, lexical.size), row.id] }
  end
end
