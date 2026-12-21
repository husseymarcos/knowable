require "test_helper"

class Material::ExtractionTest < ActiveSupport::TestCase
  test "extracts a long PDF through its final page" do
    material = create_material_from_fixture(courses(:physics), "long_lecture.pdf")

    segments = Material::Extraction.new(material.file).extract_segments

    assert_equal (1..39).to_a, segments.map { |segment| segment[:page] }
    assert_includes segments.first[:text], "Introducción a los ecosistemas acuáticos"
    assert_includes segments.last[:text], "El equilibrio depende de cada especie"
  end

  test "PDF extraction falls back to PDF::Reader when pdftotext is unavailable" do
    material = create_material_from_fixture(courses(:physics), "long_lecture.pdf")

    Open3.stub(:capture3, ->(*) { raise Errno::ENOENT }) do
      segments = Material::Extraction.new(material.file).extract_segments

      assert_equal (1..39).to_a, segments.map { |segment| segment[:page] }
      assert_includes segments.first[:text], "Introducción a los ecosistemas acuáticos"
    end
  end

  test "extracts a deck while retaining blank slide positions" do
    material = create_material_from_fixture(courses(:physics), "deck_with_blank_slides.pptx")

    segments = Material::Extraction.new(material.file).extract_segments

    assert_equal (1..11).to_a, segments.map { |segment| segment[:page] }
    assert_includes segments.first[:text], "El suelo como sistema vivo"
    assert_includes segments.fetch(8)[:text], "El ciclo del nitrógeno"
    assert_equal [ 3, 10, 11 ], segments.select { |segment| segment[:text].empty? }.map { |segment| segment[:page] }

    chunks = Course::Index.chunk_segments(segments)

    assert_equal [ 1, 2, 4, 5, 6, 7, 8, 9 ], chunks.map { |chunk| chunk[:page] }.uniq
    assert chunks.none? { |chunk| chunk[:content].blank? }
  end

  test "malformed slide XML is rejected instead of recovering partial text" do
    content = Zip::OutputStream.write_buffer do |archive|
      archive.put_next_entry("ppt/slides/slide1.xml")
      archive.write("<slide><t>Partial text</slide>")
    end.string
    material = create_material(courses(:physics), filename: "malformed.pptx", content: content)

    error = assert_raises(RuntimeError) { Material::Extraction.new(material.file).extract_segments }

    assert_equal "PowerPoint file is invalid", error.message
  end

  test "DOCX extraction keeps text runs in document order across namespaces" do
    xml = <<~XML
      <w:document xmlns:w="urn:word" xmlns:other="urn:other">
        <w:body>
          <w:p><w:r><w:t>Fuerza &amp; motion</w:t></w:r><w:r><w:t> café </w:t></w:r></w:p>
          <w:p><other:t>second paragraph</other:t><t>unprefixed</t><w:tab/></w:p>
          <w:p><w:t/><w:t> last&#10;line </w:t><w:instrText>ignored</w:instrText></w:p>
        </w:body>
      </w:document>
    XML

    assert_equal [{ text: "Fuerza & motion café second paragraph unprefixed last line", page: nil }], extract_docx(xml)
  end

  test "DOCX extraction includes a root text element and preserves direct text semantics" do
    # Deliberately unusual XML verifies the local-name traversal, including
    # parent and child text elements, without changing what a text run means.
    assert_equal [{ text: "before inner", page: nil }], extract_docx("<t>before<t>inner</t>after</t>")
    assert_equal [{ text: "", page: nil }], extract_docx("<document><p/></document>")
  end

  test "DOCX extraction still rejects malformed XML" do
    assert_raises(REXML::ParseException) { extract_docx("<document><t>unclosed</document>") }
  end

  test "DOCX extraction keeps the first direct text or CDATA run" do
    xml = "<document><t><!--comment--><![CDATA[café & motion]]>ignored</t><t><b>ignored</b>direct &amp; text<b/>also ignored</t></document>"

    assert_equal [{ text: "café & motion direct & text", page: nil }], extract_docx(xml)
  end

  test "DOCX extraction preserves declared entity text" do
    xml = '<!DOCTYPE document [<!ENTITY topic "force &amp; motion">]><document><t>Study &topic; today</t></document>'

    assert_equal [{ text: "Study force & motion today", page: nil }], extract_docx(xml)
  end

  test "DOCX extraction ignores a spoofed small entry size and enforces the real cap" do
    xml = "<t>#{'x' * (Material::Extraction::MAX_DOCX_XML_SIZE + 1)}</t>"
    archive = spoof_uncompressed_size(zip_with("word/document.xml", xml), 1)

    error = assert_raises(RuntimeError) { extract_docx_archive(archive) }

    assert_equal "Word document is too large to process", error.message
  end

  test "DOCX extraction reads an entry whose declared size understates its contents" do
    archive = spoof_uncompressed_size(zip_with("word/document.xml", "<t>short text</t>"), 1)

    assert_equal [{ text: "short text", page: nil }], extract_docx_archive(archive)
  end

  test "PPTX extraction ignores a spoofed small entry size and enforces the cumulative cap" do
    content = Zip::OutputStream.write_buffer do |archive|
      archive.put_next_entry("ppt/slides/slide1.xml")
      archive.write("<slide><t>")
      (Material::Extraction::MAX_PPTX_XML_SIZE / 1.megabyte + 1).times { archive.write("x" * 1.megabyte) }
      archive.write("</t></slide>")
    end.string
    archive = spoof_uncompressed_size(content, 1)
    file = fake_file("deck.pptx", Material::Intake::PPTX_TYPE, archive)

    error = assert_raises(RuntimeError) { Material::Extraction.new(file).extract_segments }

    assert_equal "PowerPoint is too large to process", error.message
  end

  private
    def extract_docx(xml)
      extract_docx_archive(zip_with("word/document.xml", xml))
    end

    def extract_docx_archive(archive)
      Material::Extraction.new(fake_file("notes.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", archive)).extract_segments
    end

    def fake_file(filename, content_type, data)
      Struct.new(:filename, :content_type, :download).new(filename, content_type, data)
    end

    def zip_with(entry_name, content)
      Zip::OutputStream.write_buffer do |zip|
        zip.put_next_entry(entry_name)
        zip.write(content)
      end.string
    end

    def spoof_uncompressed_size(archive, declared_size)
      data = archive.b
      offset = data.rindex("PK\x01\x02".b)
      data[offset + 24, 4] = [ declared_size ].pack("V")
      data
    end
end
