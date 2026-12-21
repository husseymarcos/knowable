require "zip"

# Zip readers here bound inflated bytes themselves (they read at most
# cap + 1 per entry), while rubyzip 3.9 raises EntrySizeError mid-read
# whenever inflated bytes exceed the declared entry size — ahead of those
# caps, and even when the real contents fit. Declared-size validation
# stays off; the app caps are the bound.
Zip.validate_entry_sizes = false
