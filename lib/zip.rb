require "zlib"

# Minimal ZIP reader/writer for the entry shapes this app reads and writes:
# PPTX/DOCX packages (store/deflate entries, capped reads) and test fixtures
# built with OutputStream. Declared sizes are never trusted for bounds:
# readers inflate at most what the caller asks for, and callers compare
# against their own caps, so a spoofed entry size cannot smuggle bytes in.
module Zip
  class Error < StandardError; end

  LOCAL_SIGNATURE = "PK\x03\x04".b
  CENTRAL_SIGNATURE = "PK\x01\x02".b
  EOCD_SIGNATURE = "PK\x05\x06".b
  STORE = 0
  DEFLATE = 8

  class Entry
    attr_reader :name, :size

    def initialize(archive, name:, size:, method:, compressed_size:, local_offset:)
      @archive = archive
      @name = name
      @size = size
      @method = method
      @compressed_size = compressed_size
      @local_offset = local_offset
    end

    def get_input_stream(&block)
      stream = InputStream.new(@archive.bytes, @local_offset, @compressed_size, @method)
      block ? block.call(stream) : stream
    end

    # Streaming decompressor bounded by what the caller reads.
    class InputStream
      def initialize(bytes, local_offset, compressed_size, method)
        @data_start, @remaining = locate(bytes, local_offset, compressed_size)
        @bytes = bytes
        @method = method
        @buffer = "".b
        @finished = false
        @inflater = Zlib::Inflate.new(-Zlib::MAX_WBITS) if method == Zip::DEFLATE
      end

      def read(length = nil)
        fill(length)
        take(length)
      end

      def eof?
        @finished && @buffer.empty?
      end

      private
        def locate(bytes, offset, compressed_size)
          header = bytes.byteslice(offset, 30)
          raise Zip::Error, "invalid local file header" unless header&.start_with?(Zip::LOCAL_SIGNATURE)

          fields = header.unpack("VvvvvvVVVvv")
          name_length, extra_length = fields[9], fields[10]
          data_start = offset + 30 + name_length + extra_length
          # The data descriptor flag (bit 3) only affects what follows the
          # data; sizes come from the central directory, so it is ignored.
          [ data_start, compressed_size ]
        end

        def fill(length)
          while !@finished && (length.nil? || @buffer.bytesize < length)
            break if @remaining <= 0 && @method != Zip::DEFLATE

            if @method == Zip::STORE
              chunk = @bytes.byteslice(@data_start, @remaining) || "".b
              @buffer << chunk
              @data_start += chunk.bytesize
              @remaining -= chunk.bytesize
              @finished = true if @remaining <= 0
            else
              break if @remaining <= 0

              slice = [ @remaining, 16_384 ].min
              chunk = @bytes.byteslice(@data_start, slice) || "".b
              @data_start += chunk.bytesize
              @remaining -= chunk.bytesize
              @buffer << @inflater.inflate(chunk)
              if @inflater.finished?
                @finished = true
                @inflater.close
              end
            end
          end
          @finished = true if @remaining <= 0 && @method == Zip::STORE
        end

        def take(length)
          return nil if @buffer.empty? && @finished && length

          length.nil? ? drain : @buffer.slice!(0, length)
        end

        def drain
          out = @buffer
          @buffer = "".b
          out
        end
    end
  end

  class File
    attr_reader :bytes

    def self.open(path, &block)
      archive = new(::File.binread(path))
      block ? block.call(archive) : archive
    end

    def self.open_buffer(io, &block)
      archive = new(io.string.b)
      block ? block.call(archive) : archive
    end

    def initialize(bytes)
      @bytes = bytes.b
      @entries = parse_central_directory
    end

    def entries
      @entries.dup
    end

    def glob(pattern)
      @entries.select { |entry| ::File.fnmatch?(pattern, entry.name) }
    end

    def get_entry(name)
      @entries.find { |entry| entry.name == name } || raise(Error, "no such entry: #{name}")
    end

    private
      def parse_central_directory
        eocd = @bytes.rindex(Zip::EOCD_SIGNATURE)
        raise Zip::Error, "end of central directory not found" unless eocd

        _sig, _disk, _cd_disk, _disk_entries, total, cd_size, cd_offset = @bytes.byteslice(eocd, 22).unpack("VvvvvVVv")
        entries = []
        offset = cd_offset
        total.times do
          header = @bytes.byteslice(offset, 46)
          raise Zip::Error, "invalid central directory" unless header&.start_with?(Zip::CENTRAL_SIGNATURE)

          fields = header.unpack("VvvvvvvVVVvvvvvVV")
          method = fields[4]
          _crc, compressed_size, size = fields[7], fields[8], fields[9]
          name_length, extra_length, comment_length = fields[10], fields[11], fields[12]
          local_offset = fields[16]
          name = @bytes.byteslice(offset + 46, name_length).force_encoding("UTF-8")
          entries << Entry.new(self, name: name, size: size, method: method,
                               compressed_size: compressed_size, local_offset: local_offset)
          offset += 46 + name_length + extra_length + comment_length
        end
        raise Zip::Error, "central directory size mismatch" if offset != cd_offset + cd_size

        entries
      end
  end

  # Store-method writer used by tests to build fixture archives.
  class OutputStream
    def self.write_buffer
      stream = new
      yield stream
      stream.finish
    end

    def initialize
      @local = "".b
      @central = "".b
      @current = nil
    end

    def put_next_entry(name)
      finish_entry
      @current = { name: name.to_s.b, data: "".b }
    end

    def write(data)
      raise Error, "no current entry" unless @current

      @current[:data] << data.to_s.b
      data.to_s.bytesize
    end

    def finish
      finish_entry
      eocd = [ Zip::EOCD_SIGNATURE.unpack1("V"), 0, 0, @count, @count, @central.bytesize, @local.bytesize, 0 ].pack("VvvvvVVv")
      StringIO.new(@local + @central + eocd)
    end

    private
      def finish_entry
        return unless @current

        @count ||= 0
        entry = @current
        @current = nil
        crc = Zlib.crc32(entry[:data])
        size = entry[:data].bytesize
        offset = @local.bytesize
        @local << [ 0x04034b50, 20, 0, Zip::STORE, 0, 0, crc, size, size, entry[:name].bytesize, 0 ].pack("VvvvvvVVVvv")
        @local << entry[:name] << entry[:data]
        @central << [ 0x02014b50, 20, 20, 0, 0, 0, 0, crc, size, size, entry[:name].bytesize, 0, 0, 0, 0, 0, offset ].pack("VvvvvvvVVVvvvvvVV")
        @central << entry[:name]
        @count += 1
      end
  end
end
