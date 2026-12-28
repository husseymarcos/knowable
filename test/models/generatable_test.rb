require "test_helper"

class GeneratableTest < ActiveSupport::TestCase
  NOW = Time.utc(2026, 10, 10, 12)

  test "effective_status classifies ready, error, stuck in flight, and preparing" do
    fresh = NOW - 1.minute
    stale = NOW - (Generatable::STALE_AFTER + 1.second)

    assert_equal "ready", Generatable.effective_status(:ready, stale, now: NOW)
    assert_equal "needs_attention", Generatable.effective_status(:error, fresh, now: NOW)
    assert_equal "needs_attention", Generatable.effective_status("pending", stale, now: NOW)
    assert_equal "needs_attention", Generatable.effective_status(:generating, stale, now: NOW)
    assert_equal "needs_attention", Generatable.effective_status(:processing, stale, now: NOW)
    assert_equal "preparing", Generatable.effective_status(:pending, fresh, now: NOW)
    assert_equal "preparing", Generatable.effective_status(:processing, fresh, now: NOW)
    assert_equal "preparing", Generatable.effective_status(:pending, nil, now: NOW)
  end

  test "instance effective_status matches the record predicates" do
    material = Material.new(status: :processing, updated_at: NOW - (Generatable::STALE_AFTER + 1.second))

    assert_equal "needs_attention", material.effective_status(now: NOW)
    assert_equal "ready", Material.new(status: :ready, updated_at: NOW).effective_status(now: NOW)
    assert_equal "preparing", Material.new(status: :pending, updated_at: NOW).effective_status(now: NOW)
  end
end
