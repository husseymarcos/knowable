require "open3"
require "pdf/reader"
require "nokogiri"

class Material::Extraction
  MAX_PPTX_SLIDES = 250
  MAX_PPTX_XML_SIZE = 50.megabytes
  MAX_DOCX_XML_SIZE = 10.megabytes

  def initialize(file)
    @file = file
  end

  def extract_segments
    data = file.download
    return extract_pptx(data) if file.filename.to_s.downcase.end_with?(".pptx")

    case file.content_type
    when "application/pdf"
      extract_pdf(data)
    when "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
      [ { text: normalize(extract_docx(data)), page: nil } ]
    when Material::Intake::PPTX_TYPE
      extract_pptx(data)
    else
      [ { text: normalize(data.force_encoding("UTF-8")), page: nil } ]
    end
  end

  private
    attr_reader :file

    def extract_pdf(data)
      extract_pdf_with_poppler(data) || extract_pdf_with_ruby(data)
    end

    def extract_pdf_with_poppler(data)
      stdout, _stderr, status = Open3.capture3("pdftotext", "-enc", "UTF-8", "-", "-", stdin_data: data, binmode: true)
      return unless status.success?

      pages = stdout.force_encoding(Encoding::UTF_8).split("\f", -1)
      pages.pop if pages.last == ""
      pages.each.with_index(1).map { |text, page| { text: normalize(text), page: page } }
    rescue Errno::ENOENT
      nil
    end

    def extract_pdf_with_ruby(data)
      PDF::Reader.new(StringIO.new(data)).pages.each.with_index(1).map do |pdf_page, page|
        { text: normalize(pdf_page.text), page: page }
      end
    end

    def extract_docx(data)
      text = ""
      Zip::File.open_buffer(StringIO.new(data)) do |archive|
        entry = archive.get_entry("word/document.xml")
        text = docx_text(read_entry(entry, MAX_DOCX_XML_SIZE, "Word document is too large to process"))
      end
      text
    end

    def docx_text(source)
      t_texts(Nokogiri::XML(source) { |config| config.strict.nonet })
    rescue Nokogiri::XML::SyntaxError
      # Malformed documents still yield their text runs; the source is
      # already size-capped by read_entry and nonet blocks external entities.
      t_texts(Nokogiri::XML(source) { |config| config.nonet.recover })
    end

    def t_texts(xml)
      xml.xpath("//*[local-name()='t']").map do |element|
        element.children.find { |child| child.text? || child.cdata? }&.text
      end.join(" ")
    end

    def extract_pptx(data)
      segments = []
      Zip::File.open_buffer(StringIO.new(data)) do |archive|
        slides = archive.glob("ppt/slides/slide*.xml").filter_map do |entry|
          [ entry.name[/slide(\d+)\.xml\z/, 1]&.to_i, entry ]
        end.select(&:first).sort_by(&:first)

        raise Generatable::UserError, "PowerPoint has too many slides" if slides.size > MAX_PPTX_SLIDES
        raise Generatable::UserError, "PowerPoint has no readable slides" if slides.empty?

        expanded_size = 0
        segments = slides.map do |slide, entry|
          remaining_budget = MAX_PPTX_XML_SIZE - expanded_size
          xml_source = read_entry(entry, remaining_budget, "PowerPoint is too large to process")
          expanded_size += xml_source.bytesize

          xml = Nokogiri::XML(xml_source) { |config| config.strict.nonet }
          text = xml.xpath("//*[local-name()='t']").map(&:text).join(" ")
          { text: normalize(text), page: slide }
        end
      end
      segments
    rescue Zip::Error, Nokogiri::XML::SyntaxError
      raise Generatable::UserError, "PowerPoint file is invalid"
    end

    def read_entry(entry, max_size, error_message)
      data = entry.get_input_stream { |stream| stream.read(max_size + 1) }.to_s
      raise Generatable::UserError, error_message if data.bytesize > max_size

      data
    end

    def normalize(text)
      text.encode("UTF-8", invalid: :replace, undef: :replace).delete("\u0000").gsub(/\s+/, " ").strip
    end
end
