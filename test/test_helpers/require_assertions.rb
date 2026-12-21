module RequireAssertions
  def after_teardown
    super

    # Skips, failures, and errors already have an explicit result. Only a passing
    # test with no assertions is unexpected, including an early return.
    if assertions.zero? && failures.empty?
      flunk "Test is missing assertions: #{name}. Use skip with a reason when a test cannot run."
    end
  end
end
