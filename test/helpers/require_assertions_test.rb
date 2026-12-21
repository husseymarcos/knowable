require "test_helper"

class RequireAssertionsTest < ActiveSupport::TestCase
  test "a test that returns without assertions fails" do
    result = run_example { return }

    assert_instance_of Minitest::Assertion, result.failure
    assert_match(/missing assertions.*Use skip with a reason/, result.failure.message)
  end

  test "an explicit skip keeps its reason and zero assertions" do
    result = run_example { skip "Payment provider credentials are unavailable" }

    assert result.skipped?
    assert_equal "Payment provider credentials are unavailable", result.failure.message
    assert_equal 0, result.assertions
  end

  test "a test with assertions passes" do
    result = run_example { assert_equal 2, 1 + 1 }

    assert result.passed?
    assert_equal 1, result.assertions
  end

  test "an existing error is preserved" do
    result = run_example { raise "Processor failed" }

    assert_instance_of Minitest::UnexpectedError, result.failure
    assert_equal "Processor failed", result.failure.error.message
    assert_equal 1, result.failures.size
  end

  test "teardown still runs before reporting missing assertions" do
    cleaned_up = false
    result = run_example(teardown: -> { cleaned_up = true }) { }

    assert cleaned_up
    assert_instance_of Minitest::Assertion, result.failure
  end

  private
    def run_example(teardown: -> { }, &body)
      example = Class.new(Minitest::Test) do
        include RequireAssertions
        define_method(:test_example, &body)
        define_method(:teardown, &teardown)
      end
      # These examples are run explicitly, not as extra suite tests.
      Minitest::Runnable.runnables.delete(example)
      example.new(:test_example).run
    end
end
