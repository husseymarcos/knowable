ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

# Object#stub for the block form used across this suite (formerly the
# minitest-mock gem): a callable value receives the call's arguments,
# anything else is returned as-is; the original method is restored after.
class Object
  def stub(name, value_or_callable)
    singleton = singleton_class
    original = singleton.instance_method(name) rescue nil
    visibility = if singleton.public_instance_methods.include?(name)
      :public
    elsif singleton.protected_instance_methods.include?(name)
      :protected
    else
      :private
    end
    backup = :"__stub_original_#{name}"
    singleton.send(:alias_method, backup, name) if original

    singleton.send(:define_method, name) do |*args, **kwargs, &block|
      value_or_callable.respond_to?(:call) ? value_or_callable.call(*args, **kwargs, &block) : value_or_callable
    end
    yield
  ensure
    singleton.send(:remove_method, name) rescue nil
    if original
      singleton.send(:alias_method, name, backup)
      singleton.send(:remove_method, backup)
      singleton.send(visibility, name) unless visibility == :public
    end
  end
end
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

    def with_turnstile(human:, &)
      Turnstile.stub(:site_key, "site") do
        Turnstile.stub(:secret_key, "secret") do
          Turnstile.stub(:transport, -> { ->(_) { human ? { "success" => true } : { "success" => false, "error-codes" => [ "invalid-input-response" ] } } }, &)
        end
      end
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
