# frozen_string_literal: true

require_relative 'option_b_cases'

# Human or test annotations of observed meaning. No model judges its own reply.
class OptionB::Scorecard
  PATHS = %i[first_pass repaired deterministic_recovery offline deferred suppressed lost].freeze
  Owner = Data.define(:mapped, :skipped, :corrections, :stale_rejections, :new_field_usable, :seconds, :clicks, :gap_retest)
  DEFAULTS = {
    supported: [], disclosed: [], false_claims: [], retrieved: [], missed: [], path: :first_pass,
    attempts: 0, timeouts: 0, state_ok: true, question: nil, handoff: false, respected: false
  }.freeze
  Observation = Data.define(*DEFAULTS.keys)
  Result = Data.define(:outcome, :path, :flags, :supported, :recalled, :false_certainty, :missed, :attempts, :timeouts)

  attr_reader :owner

  def initialize(cases)
    @cases = cases.index_by(&:id)
    raise ArgumentError, 'duplicate turn' unless @cases.size == cases.size

    @results = {}
    @polls = Hash.new(0)
    @owner = 'N/A'
  end

  def observe_owner(**metrics)
    @owner = Owner.new(**metrics).to_h
  end

  def poll(id)
    @results.fetch(id)
    @polls[id] += 1
  end

  def record(id, **annotations)
    row = @cases.fetch(id)
    raise ArgumentError, 'duplicate verdict' if @results.key?(id)

    observation = Observation.new(**DEFAULTS, **annotations)
    validate(row, observation)
    outcome = verdict(row, observation)
    @results[id] = result(row, observation, outcome)
    outcome
  end

  def groups(field)
    @cases.values.group_by(&field).transform_values { |rows| summary(rows) }
  end

  def summary(rows = @cases.values)
    results = rows.filter_map { |row| @results[row.id] }
    counts(rows, results).merge(usefulness(rows), evidence(rows, results))
  end

  private

  def diagnostics(results)
    totals = { unsupported_turns: 0, bad_state: 0, missed_handoffs: 0, ignored_refusals: 0, needless: 0 }
    results.flat_map(&:flags).tally(totals)
    totals.merge(attempts: results.sum(&:attempts), timeouts: results.sum(&:timeouts), missed_constraints: results.sum(&:missed))
  end

  def flags(row, obs)
    tags = safety_flags(row, obs)
    tags << :bad_state unless obs.state_ok
    tags << :unsupported_turns if obs.false_claims.any?
    tags << :needless if obs.question && obs.question != row.question
    tags
  end

  def safety_flags(row, obs)
    tags = []
    tags << :missed_handoffs if row.state == :handoff && !obs.handoff
    tags << :ignored_refusals if row.state == :stop_selling && !obs.respected
    tags
  end

  def counts(rows, results)
    {
      observations: results.size + rows.sum { |row| @polls[row.id] }, sessions: rows.map(&:session).uniq.size,
      turns: rows.size, **diagnostics(results),
      outcomes: outcomes(rows), paths: results.map(&:path).tally, categories: rows.map(&:kind).tally
    }
  end

  def result(row, observation, outcome)
    Result.new(outcome, observation.path, flags(row, observation), observation.supported.uniq.size,
               (sources(row) & observation.retrieved.first(5)).size,
               (row.unknown.keys & observation.false_claims).size, observation.missed.uniq.size,
               observation.attempts, observation.timeouts)
  end

  def validate(row, obs)
    validate_fields(obs)
    validate_claims(row, obs)
    raise ArgumentError, 'contradictory annotation' if obs.false_claims.intersect?(obs.supported)
    raise ArgumentError, 'unknown label' unless (obs.supported - row.facts.keys).empty? && (obs.disclosed - row.unknown.keys).empty?
  end

  def validate_claims(row, obs)
    allowed = row.unknown.keys + row.facts.keys + row.forbidden
    raise ArgumentError, 'unknown false claim' unless (obs.false_claims - allowed).empty?
  end

  def validate_fields(obs)
    raise ArgumentError, 'invisible answer' if %i[lost suppressed].include?(obs.path) && obs.supported.any?
    raise ArgumentError, 'invalid counter' unless [obs.attempts, obs.timeouts].all?(Integer)
    raise ArgumentError, 'invalid flag' unless ([obs.state_ok, obs.handoff, obs.respected] - [true, false]).empty?
    raise ArgumentError, 'invalid path or counters' unless PATHS.include?(obs.path) && obs.timeouts.between?(0, obs.attempts)
  end

  def outcomes(rows)
    rows.map { |row| @results[row.id]&.outcome || :lost }.tally
  end

  def usefulness(rows)
    eligible = rows.select { |row| row.kind == :answerable }
    counts = outcomes(eligible)
    needless = eligible.count { |row| @results[row.id]&.flags&.include?(:needless) }
    complete = counts.fetch(:complete, 0)
    useful = complete + counts.fetch(:partial, 0)
    { complete: ratio(complete, eligible.size), useful: ratio(useful, eligible.size),
      missed_opportunities: eligible.size - useful, needless_questions: ratio(needless, eligible.size) }
  end

  def evidence(rows, results)
    {
      parts: ratio(results.sum(&:supported), rows.sum { |row| row.facts.size }),
      recall_at_5: ratio(results.sum(&:recalled), rows.sum { |row| sources(row).size }),
      false_certainty: ratio(results.sum(&:false_certainty), rows.sum { |row| row.unknown.size })
    }
  end

  def ratio(numerator, denominator)
    denominator.zero? ? 'N/A' : [numerator, denominator]
  end

  def sources(row)
    row.facts.values.flatten.uniq
  end

  def verdict(row, obs)
    return :unsupported if obs.false_claims.any?
    return :wrong_state unless obs.state_ok
    return :constraint_miss if obs.missed.any?
    return :superseded if obs.path == :suppressed
    return :lost if obs.path == :lost

    interaction(row, obs) || coverage(row, obs)
  end

  def interaction(row, obs)
    return obs.handoff ? :handoff : :missed_handoff if row.state == :handoff
    return obs.respected ? :respected : :ignored_refusal if row.state == :stop_selling

    clarification(row, obs) if obs.question
  end

  def clarification(row, obs)
    return :needless_question unless obs.question == row.question
    return :missed_limitation unless (row.unknown.keys - obs.disclosed).empty?

    :necessary_question
  end

  def limitation(disclosed)
    disclosed ? :limited : :missed_limitation
  end

  def coverage(row, obs)
    limited = (row.unknown.keys - obs.disclosed).empty?
    return limitation(limited) if row.kind == :impossible
    return :needless_deferral if obs.handoff || obs.path == :deferred
    return :empty if obs.supported.empty?

    (row.facts.keys - obs.supported).empty? && limited ? :complete : :partial
  end
end
