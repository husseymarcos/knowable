require "test_helper"

class MaterialTest < ActiveSupport::TestCase
  test "processes text into overlapping embedded chunks" do
    content = file_fixture("long_notes.txt").read
    material = create_material_from_fixture(courses(:physics), "long_notes.txt")

    stub_embeddings do
      material.process!
    end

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

    stub_embeddings { material.process! }

    assert material.ready?
    assert_equal (1..15).to_a, material.material_chunks.distinct.order(:page).pluck(:page)
    assert_includes material.material_chunks.where(page: 1).order(:position).map(&:content).join, "Historia de la navegación"
    assert_includes material.material_chunks.where(page: 15).order(:position).map(&:content).join, "Seguir navegando con curiosidad"
  end

  test "each published chunk retains its corresponding embedding" do
    material = create_material_from_fixture(courses(:physics), "long_notes.txt")

    material.process!

    chunks = material.material_chunks.order(:position).to_a
    assert_operator chunks.size, :>, 1
    chunks.each do |chunk|
      expected = Ai::Embeddings.embed([chunk.content]).first.pack("f*").unpack1("H*").upcase
      actual = Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{chunk.id}")
      assert_equal expected, actual
      assert_equal material.course_id, chunk.course_id
      assert chunk.created_at.present?
    end
    assert_equal chunks.map(&:id).sort, material.course.search_material_chunks("forces").map(&:id).sort
  end

  test "processes PowerPoint slide text in numeric slide order" do
    material = create_material_from_fixture(courses(:physics), "lecture_deck.pptx", content_type: "application/zip")

    stub_embeddings { material.process! }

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

  test "rejects unsupported attached file types" do
    [["lecture.mp4", "video/mp4"], ["photo.png", "image/png"]].each do |filename, content_type|
      material = courses(:physics).materials.new
      material.file.attach(io: StringIO.new("data"), filename: filename, content_type: content_type)

      assert_not material.valid?, filename
      assert material.errors[:file].any?, filename
    end
  end

  test "rejects files larger than the maximum size" do
    material = courses(:physics).materials.new
    material.file.attach(io: StringIO.new("x"), filename: "huge.txt", content_type: "text/plain")
    material.file.blob.update!(byte_size: 30.megabytes)

    assert_not material.valid?
    assert material.errors[:file].any?
  end

  test "thumbnail is an unprocessed preview for PDFs" do
    material = create_material_from_fixture(courses(:physics), "short_lecture.pdf")

    assert_no_difference -> { ActiveStorage::VariantRecord.count } do
      assert_instance_of ActiveStorage::Preview, material.thumbnail
    end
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
    assert thumbnail.processed
    assert_no_difference -> { ActiveStorage::Blob.count } do
      material.reload.thumbnail
    end
  end

  test "PowerPoint without an embedded cover keeps the file type fallback" do
    material = create_powerpoint_preview(nil)

    PrepareMaterialPreviewJob.perform_now(material)
    assert_nil material.reload.thumbnail
    assert material.reload.file.blob.metadata["pptx_thumbnail_checked"]
    assert_nil material.thumbnail
  end

  test "malformed PowerPoint keeps the file type fallback" do
    material = create_material_from_fixture(courses(:physics), "broken.pptx", content_type: Material::Intake::PPTX_TYPE)

    PrepareMaterialPreviewJob.perform_now(material)
    assert_nil material.reload.thumbnail
    assert material.file.blob.metadata["pptx_thumbnail_checked"]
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

  test "failed processing can be retried" do
    material = materials(:failed_physics_notes)

    assert_enqueued_with(job: GenerateJob, args: [ material ]) do
      assert material.retry_later
    end

    assert material.pending?
    assert_nil material.error_message
  end

  test "ready processing is not retried" do
    refute materials(:physics_notes).retry_later
  end

  test "needs attention covers failed and stuck materials, and the scope agrees" do
    failed = materials(:failed_physics_notes)
    stuck = materials(:physics_notes).dup
    stuck.status = :processing
    stuck.save!(validate: false)
    stuck.update_column(:updated_at, Generatable::STALE_AFTER.ago - 1.minute)

    assert failed.needs_attention?
    assert stuck.needs_attention?
    refute materials(:physics_notes).needs_attention?

    attention = Material.needs_attention.pluck(:id)
    assert_includes attention, failed.id
    assert_includes attention, stuck.id
    assert_not_includes attention, materials(:physics_notes).id
  end

  test "a ready material is not extracted or embedded again" do
    material = create_material_from_fixture(courses(:physics), "long_notes.txt")

    stub_embeddings { material.process! }
    chunks = material.material_chunks.order(:position).pluck(:id)

    Ai::Embeddings.stub(:embed, ->(*) { flunk "embedded a ready material" }) do
      material.process!
    end

    assert material.ready?
    assert_equal chunks, material.material_chunks.order(:position).pluck(:id)
  end

  test "a superseded run cannot replace the retry's chunks or vectors" do
    material = create_material(courses(:physics), content: "Forces and motion")
    published_chunks = nil
    published_vector = nil
    stale_embeddings = ->(inputs) do
      retrying = Material.find(material.id)
      retrying.update_columns(updated_at: Generatable::STALE_AFTER.ago - 1.minute)
      assert retrying.retry_later
      Ai::Embeddings.stub(:embed, ->(texts) { texts.map { Array.new(1_536, 0.7) } }) do
        retrying.process!
      end
      published_chunks = retrying.material_chunks.order(:id).pluck(:id, :content)
      published_vector = Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{published_chunks.first.first}")
      inputs.map { Array.new(1_536, 0.1) }
    end

    stale_adapter = Object.new
    stale_adapter.define_singleton_method(:embed) { |inputs| stale_embeddings.call(inputs) }
    assert_enqueued_jobs 1, only: SyncCourseLearningPathJob do
      Ai::Embeddings.with_adapter(stale_adapter) { material.process! }
    end

    assert material.reload.ready?
    assert_equal published_chunks, material.material_chunks.order(:id).pluck(:id, :content)
    assert_equal published_vector, Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{published_chunks.first.first}")
  end

  test "failed index publication restores previous chunks and vectors" do
    material = create_material(courses(:physics), content: "Forces and motion " * 180)
    previous = material.material_chunks.create!(course: material.course, content: "Previous coursework", position: 0)
    VectorStore.store!(chunk_id: previous.id, course_id: material.course_id, embedding: Array.new(1_536, 0.5))
    previous_vector = Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{previous.id}")
    store = VectorStore.method(:store!)
    calls = 0
    failing_store = ->(**attributes) do
      calls += 1
      raise "Vector publication failed" if calls == 2
      store.call(**attributes)
    end

    assert_no_enqueued_jobs only: SyncCourseLearningPathJob do
      VectorStore.stub(:store!, failing_store) do
        assert_raises(RuntimeError) { material.process! }
      end
    end

    assert material.reload.error?
    assert_equal Generatable::GENERIC_ERROR_MESSAGE, material.error_message
    assert_equal [[previous.id, "Previous coursework"]], material.material_chunks.pluck(:id, :content)
    assert_equal previous_vector, Material.connection.select_value("SELECT hex(embedding) FROM chunk_embeddings WHERE chunk_id = #{previous.id}")
  end

  private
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
