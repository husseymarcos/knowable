class Summaries::DownloadsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in_as users(:ada) }

  test "owner can download a ready summary as a PDF attachment" do
    Pdf.with_adapter(Pdf::FakeAdapter.new) do
      get summary_download_path(summaries(:physics_summary))
    end

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_includes response.headers["Content-Disposition"], 'attachment; filename="motion.pdf"'
    assert response.body.start_with?("%PDF-")
  end

  test "PDF renderer failure returns to the summary with a recovery option" do
    unavailable = Class.new do
      def render(html, **) = raise(Pdf::Error, "browser unavailable")
    end.new

    Pdf.with_adapter(unavailable) do
      get summary_download_path(summaries(:physics_summary))
    end

    assert_redirected_to summaries(:physics_summary)
    assert_includes flash[:alert], "use Print"
  end

  test "repeat downloads reuse the rendered PDF" do
    renders = 0
    adapter = Class.new do
      define_method(:render) do |html, **|
        renders += 1
        "%PDF-1.4\ncached #{html.bytesize} bytes\n"
      end
    end.new
    summary = summaries(:physics_summary)

    Pdf.with_adapter(adapter) do
      get summary_download_path(summary)
      assert_response :success
      get summary_download_path(summary)
      assert_response :success
    end

    assert_equal 1, renders
  end

  test "a changed summary renders a fresh PDF" do
    renders = 0
    adapter = Class.new do
      define_method(:render) do |html, **|
        renders += 1
        "%PDF-1.4\nfresh #{html.bytesize} bytes\n"
      end
    end.new
    summary = summaries(:physics_summary)

    Pdf.with_adapter(adapter) do
      get summary_download_path(summary)
      summary.update!(content: { "html" => "<article><h1>Motion</h1><p>Updated.</p></article>" })
      get summary_download_path(summary)
    end

    assert_equal 2, renders
  end

  test "downloads are rate limited per user" do
    summary = summaries(:physics_summary)

    Pdf.with_adapter(Pdf::FakeAdapter.new) do
      with_rate_limit_cache do
        5.times { get summary_download_path(summary) }
        assert_response :success
        get summary_download_path(summary)
      end
    end

    assert_response :too_many_requests
  end

  test "unfinished summaries cannot be downloaded" do
    get summary_download_path(summaries(:failed_physics_summary))

    assert_response :conflict
  end

  test "another user's summary is not found" do
    summary = summaries(:physics_summary)
    summary.update!(course: courses(:compilers))

    get summary_download_path(summary)

    assert_response :not_found
  end
end
