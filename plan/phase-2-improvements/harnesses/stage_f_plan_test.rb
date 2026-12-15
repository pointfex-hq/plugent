# frozen_string_literal: true

require 'minitest/autorun'
require_relative 'stage_f_plan'

class StageFPlanTest < Minitest::Test
  def attempts(count, cost = 1)
    Array.new(count) { |n| { 'attempt_id' => "attempt-#{n}", 'reserved_micro_bdt' => cost } }
  end

  def test_plan_is_not_authorization
    plan = StageFPlan.plan
    assert_equal 0, plan[:dispatched]
    assert_equal 44, plan[:attempt_slots]
    assert_equal ['PENDING'] * 5, plan[:verdicts].values
    assert_nil plan[:profile_fingerprint]
  end

  def test_max_attempts_including_failures_and_retries
    assert StageFPlan.simulate(attempts(100))
    refute StageFPlan.simulate(attempts(101))
  end

  def test_unknown_spend_keeps_its_reservation
    assert StageFPlan.simulate(attempts(2, 50_000_000))
    refute StageFPlan.simulate(attempts(2, 50_000_001))
  end

  def test_invalid_or_duplicate_attempt_fails_closed
    [nil, 0, -1, 0.1, '1'].each { |v| assert_raises(ArgumentError) { StageFPlan.simulate(attempts(1, v)) } }
    assert_raises(ArgumentError) { StageFPlan.simulate(attempts(1) * 2) }
  end
end
