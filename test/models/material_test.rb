require "test_helper"

class MaterialTest < ActiveSupport::TestCase
  test "retry checks the current status even when the loaded material failed" do
    material = create_material(courses(:physics), status: :error)
    Material.find(material.id).update!(status: :ready)

    assert_no_enqueued_jobs do
      assert_not material.retry_later
    end
    assert material.reload.ready?
  end

  test "a PowerPoint created without the preview flag enqueues no preview job" do
    assert_no_enqueued_jobs only: PrepareMaterialPreviewJob do
      create_material_from_fixture(courses(:physics), "lecture_deck.pptx")
    end
  end

  test "retrying a flagged PowerPoint re-enqueues its preview from the persisted flag" do
    upload = Rack::Test::UploadedFile.new(StringIO.new("x" * 64), Material::Intake::PPTX_TYPE, true, original_filename: "lecture.pptx")
    result = Material::Intake.new(courses(:physics)).submit([ upload ], preview: true)
    material = result.materials.first
    material.update!(status: :error)

    assert_enqueued_jobs 1, only: PrepareMaterialPreviewJob do
      assert Material.find(material.id).retry_later
    end
  end

  test "retrying an unflagged PowerPoint enqueues no preview job" do
    material = create_material_from_fixture(courses(:physics), "lecture_deck.pptx", status: :error)

    assert_no_enqueued_jobs only: PrepareMaterialPreviewJob do
      assert Material.find(material.id).retry_later
    end
  end

  test "processes text into overlapping chunks" do
    content = file_fixture("long_notes.txt").read
    material = create_material_from_fixture(courses(:physics), "long_notes.txt")

    material.process!

    assert material.ready?
    assert_equal "long_notes.txt", material.filename
    assert_equal "text/plain", material.file.content_type
    assert_equal content.bytesize, material.file.byte_size
    assert_operator material.material_chunks.count, :>, 1
    assert_equal 0, material.material_chunks.order(:position).first.position
    assert_equal 1_300, material.material_chunks.order(:position).second.position
  end

  test "processes a PDF and preserves its page numbers on chunks" do
    material = create_material_from_fixture(courses(:physics), "short_lecture.pdf")

    material.process!

    assert material.ready?
    assert_equal (1..15).to_a, material.material_chunks.distinct.order(:page).pluck(:page)
    assert_includes material.material_chunks.where(page: 1).order(:position).map(&:content).join, "Historia de la navegación"
    assert_includes material.material_chunks.where(page: 15).order(:position).map(&:content).join, "Seguir navegando con curiosidad"
  end

  test "publishing stores chunks without embeddings and preserves their content" do
    material = create_material_from_fixture(courses(:physics), "long_notes.txt")

    Ai::Embeddings.stub(:embed, ->(*) { flunk "embedded a chunk at index time" }) do
      material.process!
    end

    chunks = material.material_chunks.order(:position).to_a
    assert_operator chunks.size, :>, 1
    chunks.each do |chunk|
      assert_equal material.course_id, chunk.course_id
      assert chunk.created_at.present?
      assert_equal 0, Material.connection.select_value("SELECT COUNT(*) FROM chunk_embeddings WHERE chunk_id = #{chunk.id}")
    end
    assert_includes chunks.map(&:content).join, "course material"
    assert_includes material.course.index.notes_for([ material.id ]).text, "course material"
  end

  test "processes PowerPoint slide text in numeric slide order" do
    material = create_material_from_fixture(courses(:physics), "lecture_deck.pptx", content_type: "application/zip")

    material.process!

    chunks = material.material_chunks.order(:id)
    assert material.ready?
    assert_equal "PPTX", material.file_type
    assert_equal [ 1, 2, 3, 4, 5, 7, 8, 9, 10, 13, 18, 19, 20 ], chunks.pluck(:page).uniq
    assert_includes chunks.where(page: 1).first.content, "Introducción a la astronomía"
    assert_includes chunks.where(page: 10).first.content, "La luz es, ante todo, un mensajero"
    assert_includes chunks.where(page: 20).first.content, "Preguntas para la próxima clase"
  end

  test "rejects a malformed PowerPoint during processing" do
    material = create_material_from_fixture(courses(:physics), "broken.pptx", content_type: Material::Intake::PPTX_TYPE)

    error = assert_raises(RuntimeError) { material.process! }

    assert_equal "PowerPoint file is invalid", error.message
    assert material.error?
  end

  test "preloaded PowerPoint previews probe no attachments per thumbnail" do
    course = courses(:physics)
    decks = Array.new(2) { create_material_from_fixture(course, "lecture_deck.pptx") }
    materials = Material.preload_preview_images(course.materials.where(id: decks.map(&:id)).with_attached_file.load)

    assert_queries_match(/"active_storage_attachments"/, count: 0) do
      materials.each(&:thumbnail)
    end
  end

  test "preview preload skips its query when no loaded material is a PowerPoint" do
    course = courses(:physics)
    note = create_material(course, filename: "notes.txt")
    materials = course.materials.where(id: note.id).with_attached_file.load

    assert_queries_match(/"active_storage_attachments".*preview_image|preview_image.*"active_storage_attachments"/, count: 0) do
      Material.preload_preview_images(materials)
    end
  end

  test "thumbnail is an unprocessed preview for PDFs" do
    material = create_material_from_fixture(courses(:physics), "short_lecture.pdf")

    assert_no_difference -> { ActiveStorage::VariantRecord.count } do
      assert_instance_of ActiveStorage::Preview, material.thumbnail
    end
  end

  test "PDF thumbnails fill the requested dimensions as PNG" do
    material = create_material_from_fixture(courses(:physics), "short_lecture.pdf")
    data = material.thumbnail.processed.download

    assert_equal "image/png", Marcel::MimeType.for(StringIO.new(data))
    assert_equal [ 480, 640 ], Vips::Image.new_from_buffer(data, "").size
  end

  test "PowerPoint thumbnails use and cache the embedded cover image" do
    image = file_fixture("slide_cover.jpeg").binread
    material = create_material_from_fixture(courses(:physics), "lecture_deck.pptx")

    assert_nil material.thumbnail
    assert_not material.file.blob.metadata["pptx_thumbnail_checked"]
    PrepareMaterialPreviewJob.perform_now(material)
    thumbnail = material.reload.thumbnail

    assert_equal image, material.file.blob.preview_image.download
    assert_equal "image/jpeg", material.file.blob.preview_image.content_type
    assert_equal [ 480, 640 ], thumbnail.variation.transformations[:resize_to_limit]
    cover = material.file.blob.preview_image.blob
    cover.analyze
    assert_equal [ 256, 144 ], cover.metadata.values_at("width", "height")
    data = thumbnail.processed.download
    assert_equal "image/jpeg", Marcel::MimeType.for(StringIO.new(data))
    assert_equal [ 256, 144 ], Vips::Image.new_from_buffer(data, "").size
    assert_no_difference -> { ActiveStorage::Blob.count } do
      material.reload.thumbnail
    end
  end

  test "oversized embedded PowerPoint covers are ignored" do
    material = create_powerpoint_preview("x" * (5.megabytes + 1))

    PrepareMaterialPreviewJob.perform_now(material)
    assert_nil material.reload.thumbnail
    assert_not material.file.blob.preview_image.attached?
  end

  test "embedded covers that are not images keep the file type fallback" do
    material = create_powerpoint_preview("not an image")

    PrepareMaterialPreviewJob.perform_now(material)
    assert_nil material.reload.thumbnail
    assert_not material.file.blob.preview_image.attached?
  end

  test "processing material with no extractable text marks it as errored" do
    material = create_material_from_fixture(courses(:physics), "empty.txt", content_type: "text/plain")

    assert_raises(RuntimeError) { material.process! }
    assert material.error?
    assert material.error_message.present?
  end

  test "a ready material is not extracted again" do
    material = create_material_from_fixture(courses(:physics), "long_notes.txt")

    material.process!
    chunks = material.material_chunks.order(:position).pluck(:id)

    Ai::Embeddings.stub(:embed, ->(*) { flunk "embedded a ready material" }) do
      material.process!
    end

    assert material.ready?
    assert_equal chunks, material.material_chunks.order(:position).pluck(:id)
  end

  test "a superseded run cannot replace the retry's chunks" do
    material = create_material(courses(:physics), content: "Forces and motion")
    published_chunks = nil
    retry_succeeded = nil
    interleaved = false
    extraction = Object.new
    extraction.define_singleton_method(:extract_segments) do
      unless interleaved
        interleaved = true
        retrying = Material.find(material.id)
        retrying.update_columns(updated_at: Generatable::STALE_AFTER.ago - 1.minute)
        retry_succeeded = retrying.retry_later
        retrying.process!
        published_chunks = retrying.material_chunks.order(:id).pluck(:id, :content)
      end
      [ { text: "Forces and motion", page: nil } ]
    end

    assert_enqueued_jobs 1, only: SyncCourseLearningPathJob do
      Material::Extraction.stub(:new, ->(_file) { extraction }) { material.process! }
    end

    assert retry_succeeded
    assert material.reload.ready?
    assert_equal published_chunks, material.material_chunks.order(:id).pluck(:id, :content)
  end

  test "failed index publication restores previous chunks and vectors" do
    material = create_material(courses(:physics), content: "Forces and motion " * 180)
    previous = material.material_chunks.create!(course: material.course, content: "Previous coursework", position: 0)
    VectorStore.store!(chunk_id: previous.id, course_id: material.course_id, embedding: Array.new(1_536, 0.5))
    previous_vector = Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{previous.id}")

    assert_no_enqueued_jobs only: SyncCourseLearningPathJob do
      fail_chunk_insert(on_batch: 1) do
        assert_raises(RuntimeError) { material.process! }
      end
    end

    assert material.reload.error?
    assert_equal Generatable::GENERIC_ERROR_MESSAGE, material.error_message
    assert_equal [[previous.id, "Previous coursework"]], material.material_chunks.pluck(:id, :content)
    assert_equal previous_vector, Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{previous.id}")
  end

  test "failed index publication after the first chunk batch restores previous chunks and vectors" do
    material = create_material(courses(:physics), content: "Forces and motion " * 40_000)
    previous = material.material_chunks.create!(course: material.course, content: "Previous coursework", position: 0)
    VectorStore.store!(chunk_id: previous.id, course_id: material.course_id, embedding: Array.new(1_536, 0.5))
    previous_vector = Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{previous.id}")

    assert_no_enqueued_jobs only: SyncCourseLearningPathJob do
      fail_chunk_insert(on_batch: 2) do
        assert_raises(RuntimeError) { material.process! }
      end
    end

    assert material.reload.error?
    assert_equal Generatable::GENERIC_ERROR_MESSAGE, material.error_message
    assert_equal [[previous.id, "Previous coursework"]], material.material_chunks.pluck(:id, :content)
    assert_equal previous_vector, Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{previous.id}")
  end

  test "destroying a material removes its chunks and stored embeddings" do
    material = create_material(courses(:physics), content: "Forces and motion")
    chunks = 3.times.map do |position|
      material.material_chunks.create!(course: material.course, content: "Chunk #{position}", position: position)
    end
    chunks.each { |chunk| chunk.store_embedding!([ 0.5, 0.5 ] + Array.new(1_534, 0.0)) }
    chunks.each { |chunk| assert_equal 1, embedding_count_for(chunk) }

    material.destroy!

    assert_equal 0, MaterialChunk.where(material_id: material.id).count
    chunks.each { |chunk| assert_equal 0, embedding_count_for(chunk) }
  end

  test "destroying a material removes embeddings in one batch instead of per chunk" do
    material = create_material(courses(:physics), content: "Forces and motion")
    chunks = 3.times.map do |position|
      material.material_chunks.create!(course: material.course, content: "Chunk #{position}", position: position)
    end
    chunks.each { |chunk| chunk.store_embedding!([ 0.5, 0.5 ] + Array.new(1_534, 0.0)) }
    original_remove_chunks = VectorStore.method(:remove_chunks)
    captured_ids = nil

    VectorStore.stub(:remove, ->(*) { flunk "removed a chunk embedding per chunk on material destroy" }) do
      VectorStore.stub(:remove_chunks, ->(ids) { captured_ids = ids; original_remove_chunks.call(ids) }) do
        material.destroy!
      end
    end

    assert_equal chunks.map(&:id).sort, Array(captured_ids).sort
    assert_equal 0, MaterialChunk.where(material_id: material.id).count
    chunks.each { |chunk| assert_equal 0, embedding_count_for(chunk) }
  end

  private
    def embedding_count_for(chunk)
      MaterialChunk.connection.select_value(
        "SELECT COUNT(*) FROM chunk_embeddings WHERE chunk_id = ?",
        "COUNT(*)",
        [ chunk.id ]
      )
    end

    def fail_chunk_insert(on_batch:)
      connection = Material.connection
      original_insert = connection.method(:exec_insert_all)
      batches = 0
      failing_insert = lambda do |sql, name = nil, *args|
        if sql.to_s.include?("material_chunks")
          batches += 1
          raise "Chunk publication failed" if batches == on_batch
        end
        original_insert.call(sql, name, *args)
      end
      connection.stub(:exec_insert_all, failing_insert) { yield }
    end

    def create_powerpoint_preview(image)
      content = Zip::OutputStream.write_buffer do |archive|
        archive.put_next_entry("ppt/slides/slide1.xml")
        archive.write("<slide/>")
        if image
          archive.put_next_entry("docProps/thumbnail.png")
          archive.write(image)
        end
      end.string
      create_material(courses(:physics), filename: "lecture.pptx", content: content)
    end
end
