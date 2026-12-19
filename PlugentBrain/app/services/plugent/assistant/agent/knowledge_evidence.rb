# frozen_string_literal: true

class Plugent::Assistant::Agent::KnowledgeEvidence
  DISTINCT_KINDS = %w[hours delivery].freeze

  def initialize
    @incomplete = false
    @groups = Hash.new { |hash, key| hash[key] = Set.new }
    @topics = {}
  end

  def observe(data)
    @incomplete ||= data[:coverage_complete] == false || (data[:ambiguous] && data[:coverage_complete] != true)
    Array(data[:entries]).filter_map do |entry|
      topic = entry[:topic_id] || (entry[:kind].in?(DISTINCT_KINDS) ? entry[:kind] : 'general')
      if topic == 'general'
        detected = Plugent::KnowledgeGapCapture.detect_topics(entry[:title].to_s)
        topic = detected.first if detected.one?
      end
      @groups[topic] << [entry[:id], entry[:revision]]
      @topics[entry[:id]] = topic
      yield entry
    end
  end

  def admissible?(id)
    topic = @topics[id]
    !uncertain_scope? && topic && @groups[topic].one?
  end

  def ambiguous?
    uncertain_scope? || @groups.values.any?(&:many?)
  end

  private

  def uncertain_scope?
    @incomplete || (@groups.key?('general') && @groups.size > 1)
  end
end
