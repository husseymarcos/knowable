module AdapterSwappable
  def with_adapter(custom_adapter)
    original = adapter
    self.adapter = custom_adapter
    yield
  ensure
    self.adapter = original
  end
end
