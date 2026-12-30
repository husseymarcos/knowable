require "test_helper"

class TurnstileTest < ActiveSupport::TestCase
  test "lets everyone through until both keys are set" do
    assert Turnstile.human?(nil, remote_ip: "127.0.0.1")
  end

  test "a missing or malformed token fails without asking Cloudflare" do
    with_keys(->(_) { flunk "asked Cloudflare" }) do
      refute Turnstile.human?(nil, remote_ip: "127.0.0.1")
      refute Turnstile.human?("", remote_ip: "127.0.0.1")
      refute Turnstile.human?({ "a" => "b" }, remote_ip: "127.0.0.1")
    end
  end

  test "sends the token with the secret and trusts the answer" do
    sent = nil
    with_keys(->(fields) { sent = fields; { "success" => true } }) do
      assert Turnstile.human?("token", remote_ip: "203.0.113.1")
    end
    assert_equal({ "secret" => "secret", "response" => "token", "remoteip" => "203.0.113.1" }, sent)
  end

  test "a rejected or reused token fails" do
    %w[ invalid-input-response timeout-or-duplicate ].each do |code|
      with_keys(->(_) { { "success" => false, "error-codes" => [ code ] } }) do
        refute Turnstile.human?("token", remote_ip: "127.0.0.1")
      end
    end
  end

  test "a Cloudflare outage or a wrong secret does not close signup" do
    [ ->(_) { raise Net::ReadTimeout }, ->(_) { { "success" => false, "error-codes" => [ "invalid-input-secret" ] } } ].each do |transport|
      with_keys(transport) { assert Turnstile.human?("token", remote_ip: "127.0.0.1") }
    end
  end

  private
    def with_keys(transport, &)
      Turnstile.stub(:site_key, "site") do
        Turnstile.stub(:secret_key, "secret") do
          Turnstile.stub(:transport, -> { transport }, &)
        end
      end
    end
end
