require "test_helper"
require "zlib"

class ZipTest < ActiveSupport::TestCase
  test "reads stored and deflated entries with capped reads" do
    data = deflated_zip({ "word/document.xml" => "<t>hello</t>" * 500, "docProps/thumbnail.jpeg" => "jpeg-bytes" })

    Zip::File.open_buffer(StringIO.new(data)) do |archive|
      entry = archive.get_entry("word/document.xml")
      assert_equal 6_000, entry.size
      assert_equal 10, entry.get_input_stream { |stream| stream.read(10) }.bytesize

      full = entry.get_input_stream { |stream| stream.read(10_000) }
      assert_equal 6_000, full.bytesize
      assert_equal [ "docProps/thumbnail.jpeg" ], archive.glob("docProps/*.jpeg").map(&:name)
      assert_raises(Zip::Error) { archive.get_entry("missing.xml") }
    end
  end

  test "a spoofed declared entry size does not cap the real read" do
    content = "x" * 2_000
    data = deflated_zip({ "a.txt" => content })
    offset = data.rindex("PK\x01\x02".b)
    data = data.dup
    data[offset + 24, 4] = [ 1 ].pack("V")

    read = Zip::File.open_buffer(StringIO.new(data)) { |archive| archive.get_entry("a.txt").get_input_stream.read }

    assert_equal content.bytesize, read.bytesize
  end

  test "OutputStream round-trips through the reader" do
    data = Zip::OutputStream.write_buffer do |zip|
      zip.put_next_entry("ppt/slides/slide1.xml")
      zip.write("<slide/>")
    end.string

    Zip::File.open_buffer(StringIO.new(data)) do |archive|
      assert_equal "<slide/>", archive.get_entry("ppt/slides/slide1.xml").get_input_stream.read
    end
  end

  private
    def deflated_zip(entries)
      local = "".b
      central = "".b
      entries.each do |name, content|
        content = content.b
        deflater = Zlib::Deflate.new(Zlib::DEFAULT_COMPRESSION, -Zlib::MAX_WBITS)
        compressed = deflater.deflate(content) + deflater.finish
        crc = Zlib.crc32(content)
        offset = local.bytesize
        local << [ 0x04034b50, 20, 0, 8, 0, 0, crc, compressed.bytesize, content.bytesize, name.bytesize, 0 ].pack("VvvvvvVVVvv")
        local << name.b << compressed
        central << [ 0x02014b50, 20, 20, 0, 8, 0, 0, crc, compressed.bytesize, content.bytesize, name.bytesize, 0, 0, 0, 0, 0, offset ].pack("VvvvvvvVVVvvvvvVV")
        central << name.b
      end
      eocd = [ 0x06054b50, 0, 0, entries.size, entries.size, central.bytesize, local.bytesize, 0 ].pack("VvvvvVVv")
      local + central + eocd
    end
end
