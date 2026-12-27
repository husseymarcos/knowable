require "test_helper"

class WebPushTest < ActiveSupport::TestCase
  test "encrypted payloads decrypt back to the message for the subscriber key" do
    client = WebPush.generate_key
    auth = Base64.urlsafe_encode64(SecureRandom.random_bytes(16))
    encrypted = WebPush.encrypt("hello push", client.public_key, auth)

    assert_equal "hello push", decrypt(encrypted, client, auth)
  end

  test "payload_send posts aes128gcm with a verifiable VAPID JWT" do
    server = LocalHttpServer.new([ [ 201, "" ] ])
    client = WebPush.generate_key
    auth = Base64.urlsafe_encode64(SecureRandom.random_bytes(16))
    vapid = WebPush.generate_key

    WebPush.payload_send(
      endpoint: server.url("/push/abc"),
      p256dh: client.public_key,
      auth: auth,
      message: "Class moved",
      vapid: { subject: "mailto:test@example.com", public_key: vapid.public_key, private_key: vapid.private_key },
      ttl: 60
    )
    server.finish

    request = server.requests.fetch(0)
    assert_equal "aes128gcm", request.headers["content-encoding"]
    assert_equal "60", request.headers["ttl"]
    assert_equal "Class moved", decrypt(request.body.b, client, auth)

    scheme, _, credentials = request.headers["authorization"].partition(" ")
    assert_equal "vapid", scheme
    jwt, public_part = credentials.split(",k=")
    jwt = jwt.sub(/\At=/, "")
    assert_equal vapid.public_key_for_push_header, public_part
    verify_jwt(jwt, vapid)
  end

  test "a 410 response raises ExpiredSubscription" do
    server = LocalHttpServer.new([ [ 410, "" ] ])
    client = WebPush.generate_key
    vapid = WebPush.generate_key

    assert_raises(WebPush::ExpiredSubscription) do
      WebPush.payload_send(
        endpoint: server.url("/push/gone"),
        p256dh: client.public_key,
        auth: Base64.urlsafe_encode64(SecureRandom.random_bytes(16)),
        message: "hi",
        vapid: { subject: "mailto:test@example.com", public_key: vapid.public_key, private_key: vapid.private_key }
      )
    end
  ensure
    server&.finish
  end

  private
    def decrypt(body, client, auth)
      salt = body[0, 16]
      record_size = body[16, 4].unpack1("N")
      id_length = body[20].ord
      server_public_bytes = body[21, id_length]
      ciphertext = body[21 + id_length..]

      group = OpenSSL::PKey::EC::Group.new("prime256v1")
      server_point = OpenSSL::PKey::EC::Point.new(group, OpenSSL::BN.new(server_public_bytes, 2))
      client_curve = WebPush::VapidKey.from_keys(client.public_key, client.private_key).curve
      shared_secret = client_curve.dh_compute_key(server_point)
      client_public_bn = OpenSSL::BN.new(Base64.urlsafe_decode64(client.public_key), 2)
      server_public_bn = OpenSSL::BN.new(server_public_bytes, 2)
      info = "WebPush: info\0".b + client_public_bn.to_s(2) + server_public_bn.to_s(2)
      prk = OpenSSL::KDF.hkdf(shared_secret, salt: Base64.urlsafe_decode64(auth), info: info, hash: "SHA256", length: 32)
      key = OpenSSL::KDF.hkdf(prk, salt: salt, info: "Content-Encoding: aes128gcm\0", hash: "SHA256", length: 16)
      nonce = OpenSSL::KDF.hkdf(prk, salt: salt, info: "Content-Encoding: nonce\0", hash: "SHA256", length: 12)

      cipher = OpenSSL::Cipher.new("aes-128-gcm")
      cipher.decrypt
      cipher.key = key
      cipher.iv = nonce
      cipher.auth_tag = ciphertext[-16, 16]
      record = cipher.update(ciphertext[0...-16]) + cipher.final
      message = record.split("\x02".b, 2).first
      assert_operator record.bytesize, :>=, message.bytesize + 1
      assert_equal 2, record.getbyte(message.bytesize)
      assert_equal record_size, ciphertext.bytesize
      message
    end

    def verify_jwt(jwt, vapid)
      header, payload, signature = jwt.split(".")
      claims = JSON.parse(Base64.urlsafe_decode64(payload))
      assert_equal "http://127.0.0.1", claims["aud"]
      assert_equal "mailto:test@example.com", claims["sub"]
      assert_includes (Time.now.to_i - 60)..(Time.now.to_i + (12 * 60 * 60) + 60), claims["exp"]

      raw = Base64.urlsafe_decode64(signature)
      der = OpenSSL::ASN1::Sequence([
        OpenSSL::ASN1::Integer.new(OpenSSL::BN.new(raw[0, 32], 2)),
        OpenSSL::ASN1::Integer.new(OpenSSL::BN.new(raw[32, 32], 2))
      ]).to_der
      curve = WebPush::VapidKey.from_keys(vapid.public_key, vapid.private_key).curve
      assert curve.verify("SHA256", der, "#{header}.#{payload}")
      assert_equal JSON.parse(Base64.urlsafe_decode64(header)), { "typ" => "JWT", "alg" => "ES256" }
    end
end
