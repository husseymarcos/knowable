class Ai::Embeddings
  extend AdapterSwappable

  class RubyLLMAdapter
    BATCH_SIZE = 256
    MAX_CONCURRENCY = 4

    def embed(inputs)
      batches = inputs.each_slice(BATCH_SIZE).to_a
      return [] if batches.empty?
      return RubyLLM.embed(batches.first).vectors if batches.size == 1

      batches.each_slice(MAX_CONCURRENCY).flat_map do |wave|
        wave.map { |batch| Thread.new { RubyLLM.embed(batch).vectors } }.flat_map(&:value)
      end
    end
  end

  class FakeAdapter
    def embed(inputs)
      inputs.map do |text|
        val = (Digest::SHA256.hexdigest(text.to_s).to_i(16) % 1000) / 1000.0
        [ val, 1.0 - val ] + Array.new(1_534, 0.0)
      end
    end
  end

  mattr_accessor :adapter, default: RubyLLMAdapter.new

  def self.embed(inputs)
    adapter.embed(inputs)
  end
end
