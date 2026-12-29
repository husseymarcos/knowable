require "test_helper"

class PwaTest < ActionDispatch::IntegrationTest
  test "public pages link the web app manifest and installation metadata" do
    get root_path

    assert_response :success
    assert_select 'link[rel="manifest"][href="/manifest.json"]'
    assert_select 'link[rel="apple-touch-icon"][href="/icons/apple-touch-icon.png"]'
    assert_select 'meta[name="theme-color"][content="#1665d8"]'
    assert_select 'meta[name="application-name"][content="Knowable"]'
    assert_select 'meta[name="apple-mobile-web-app-title"][content="Knowable"]'
  end

  test "manifest exposes the standalone app and its rendered icons" do
    get pwa_manifest_path(format: :json)

    assert_response :success
    assert_includes response.media_type, "json"
    manifest = JSON.parse(response.body)
    assert_equal "Knowable", manifest["name"]
    assert_equal "/", manifest["start_url"]
    assert_equal "/", manifest["scope"]
    assert_equal "standalone", manifest["display"]
    assert_equal "#1665d8", manifest["theme_color"]

    icons = manifest.fetch("icons")
    assert_equal [
      [ "/icons/icon-192.png", "192x192", "any" ],
      [ "/icons/icon-512.png", "512x512", "any" ],
      [ "/icons/maskable-512.png", "512x512", "maskable" ]
    ], icons.map { |icon| [ icon["src"], icon["sizes"], icon["purpose"] ] }

    icons.each do |icon|
      file = Rails.public_path.join(icon["src"].delete_prefix("/"))
      assert file.file?, "#{icon["src"]} is missing"
      assert_equal icon["sizes"], File.binread(file, 8, 16).unpack("NN").join("x")
    end
  end

  test "service worker is served from the root with offline and push support" do
    get pwa_service_worker_path

    assert_response :success
    assert_equal "text/javascript", response.media_type
    assert_includes response.body, 'self.addEventListener("fetch"'
    assert_includes response.body, 'self.addEventListener("push"'
    assert_includes response.body, "/offline.html"
    assert_includes response.body, '"/offline.html?v=2"'
    assert_includes response.body, "await cache.put(request, response.clone())"
    assert_includes response.body, "const cached = await caches.match(request, { ignoreVary: true })"
    assert_includes response.body, 'url.pathname === "/manifest.json"'
    assert Rails.public_path.join("offline.html").file?
    service_worker = response.body

    get "/class-reminders-worker.js"
    assert_response :success
    assert_equal "text/javascript", response.media_type
    assert_equal service_worker, response.body
  end

  test "offline page reloads itself when the connection returns" do
    offline = Rails.public_path.join("offline.html").read

    assert_includes offline, 'addEventListener("online"'
    assert_includes offline, "location.reload()"
    assert_includes offline, "Lessons you opened are still saved on this device."
    assert_not_includes offline, "you downloaded"
  end
end
