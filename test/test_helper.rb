ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "minitest/mock"
require_relative "test_helpers/require_assertions"
require_relative "test_helpers/unique_dom_ids"

module ActiveSupport
  class TestCase
    include ActiveJob::TestHelper
    include SubscriptionHelper
    include RequireAssertions
    include MaterialHelper
    include LessonHelper

    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    Ai::Embeddings.adapter = Ai::Embeddings::FakeAdapter.new
    Ai::Client.adapter = Ai::Client::FakeAdapter.new

    teardown { Current.reset }

    def with_rate_limit_cache
      Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new) { yield }
    end

    def stub_embeddings(vectors = nil)
      custom_adapter = Class.new do
        def initialize(vectors)
          @vectors = vectors
        end

        def embed(inputs)
          @vectors || inputs.map { Array.new(1_536, 0.1) }
        end
      end.new(vectors)

      Ai::Embeddings.with_adapter(custom_adapter) do
        yield
      end
    end
  end
end

class ActionDispatch::IntegrationTest
  include SignInHelper
end
