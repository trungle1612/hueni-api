require "test_helper"

# Traveller Zalo login on hueni.me (#350).
class V1::MeControllerTest < ActionDispatch::IntegrationTest
  setup do
    @zalo = Rails.configuration.x.zalo_app_id, Rails.configuration.x.zalo_app_secret
    Rails.configuration.x.zalo_app_id, Rails.configuration.x.zalo_app_secret = "test-app", "test-secret"
    Rails.cache = ActiveSupport::Cache::MemoryStore.new # rate_limit
  end

  teardown do
    Rails.configuration.x.zalo_app_id, Rails.configuration.x.zalo_app_secret = @zalo
    Rails.cache = ActiveSupport::Cache::NullStore.new
  end

  def zalo_token(code, body, status: 200)
    stub_request(:post, "https://oauth.zaloapp.com/v4/access_token")
      .with(headers: { "secret_key" => "test-secret" },
        body: { "app_id" => "test-app", "code" => code, "code_verifier" => "verifier-#{code}", "grant_type" => "authorization_code" })
      .to_return(status:, body: body.to_json)
  end

  def zalo_me(token, body)
    stub_request(:get, "https://graph.zalo.me/v2.0/me?fields=id,name")
      .with(headers: { "access_token" => token, "appsecret_proof" => OpenSSL::HMAC.hexdigest("SHA256", "test-secret", token) })
      .to_return(body: body.to_json)
  end

  def log_in_as_traveler(code, zalo_id, name: "Hoa")
    zalo_token(code, { access_token: "at-#{code}", refresh_token: "rt-#{code}", expires_in: 3600 })
    zalo_me("at-#{code}", { id: zalo_id, name: })
    post v1_me_session_path, params: { code:, code_verifier: "verifier-#{code}" }, as: :json, headers: { "Origin" => "https://hueni.me" }
  end

  def bearer(token) = { "Authorization" => "Bearer #{token}" }

  test "a code creates the traveller on first login, reuses it after, one token per device; nothing from Zalo leaks" do
    assert_difference "Traveler.count", 1 do
      log_in_as_traveler("c1", "zalo-hoa")
    end
    assert_response :success
    assert_equal %w[name token], response.parsed_body.keys.sort
    assert_equal "Hoa", response.parsed_body["name"]
    assert_equal "https://hueni.me", response.headers["Access-Control-Allow-Origin"]
    assert_no_match(/at-c1|rt-c1|verifier-c1|test-secret/, response.body)
    first = response.parsed_body["token"]

    assert_no_difference "Traveler.count" do
      log_in_as_traveler("c2", "zalo-hoa", name: "Hoa Nguyễn")
    end
    traveler = Traveler.sole
    assert_equal "Hoa Nguyễn", traveler.name
    assert_equal 2, traveler.tokens.count
    assert_not TravelerToken.exists?(token_digest: first) # only the digest is kept
    assert_not_equal first, response.parsed_body["token"]
  end

  test "a code Zalo refuses is 401 zalo_refused; Zalo down or a profile without an id is 502; nothing is created" do
    zalo_token("bad", { error: -14019, error_name: "Invalid code" })
    assert_no_difference [ "Traveler.count", "TravelerToken.count" ] do
      post v1_me_session_path, params: { code: "bad", code_verifier: "verifier-bad" }, as: :json
      assert_response :unauthorized
      assert_equal "zalo_refused", response.parsed_body["error"]

      post v1_me_session_path, params: { code: "" }, as: :json
      assert_response :unauthorized

      zalo_token("down", {}, status: 503)
      post v1_me_session_path, params: { code: "down", code_verifier: "verifier-down" }, as: :json
      assert_response :bad_gateway
      assert_equal "zalo_unavailable", response.parsed_body["error"]

      stub_request(:post, "https://oauth.zaloapp.com/v4/access_token").with(body: hash_including("code" => "timeout")).to_timeout
      post v1_me_session_path, params: { code: "timeout", code_verifier: "verifier-timeout" }, as: :json
      assert_response :bad_gateway

      zalo_token("noid", { access_token: "at-noid" })
      zalo_me("at-noid", { error: 452, message: "Invalid" })
      post v1_me_session_path, params: { code: "noid", code_verifier: "verifier-noid" }, as: :json
      assert_response :bad_gateway
    end
  end

  test "code and code_verifier are filtered from the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "code" => "[FILTERED]", "code_verifier" => "[FILTERED]", "invite_code" => "MA-1" },
      filter.filter("code" => "c", "code_verifier" => "v", "invite_code" => "MA-1"))
  end

  test "an owner's Zalo id logging in as a traveller gets no Session or cookie; the owner login makes no traveller" do
    users(:owner).update!(zalo_id: "zalo-chi-lan")
    assert_no_difference [ "Session.count", "User.count", "ApiToken.count" ] do
      log_in_as_traveler("c1", "zalo-chi-lan")
    end
    assert_response :success
    assert_nil response.headers["Set-Cookie"]
    assert_nil cookies[:session_id].presence

    get pms_today_path, headers: bearer(response.parsed_body["token"])
    assert_redirected_to new_session_url

    assert_no_difference "Traveler.count" do
      mock_zalo("zalo-chi-lan")
      post "/auth/zalo2"
      follow_redirect!
    end
    assert_equal 1, users(:owner).sessions.count
  end

  test "log out revokes only this token; deleting the account removes the traveller and every token" do
    log_in_as_traveler("c1", "zalo-hoa")
    phone = response.parsed_body["token"]
    log_in_as_traveler("c2", "zalo-hoa")
    laptop = response.parsed_body["token"]

    delete v1_me_session_path, headers: bearer(phone)
    assert_response :no_content
    delete v1_me_session_path, headers: bearer(phone)
    assert_response :unauthorized
    assert_equal "unauthorized", response.parsed_body["error"]

    assert_difference [ "Traveler.count", "TravelerToken.count" ], -1 do
      delete v1_me_path, headers: bearer(laptop)
    end
    assert_response :no_content
    delete v1_me_path, headers: bearer(laptop)
    assert_response :unauthorized
  end

  test "a token lasts 30 days from its last use; prune deletes expired ones" do
    log_in_as_traveler("c1", "zalo-hoa")
    token = response.parsed_body["token"]
    log_in_as_traveler("c2", "zalo-hoa")
    other = response.parsed_body["token"]

    travel 29.days
    delete v1_me_session_path, headers: bearer(other) # used on day 29: renewed, then logged out
    assert_response :no_content
    log_in_as_traveler("c3", "zalo-hoa")
    fresh = TravelerToken.order(:id).last

    travel 2.days # day 31: the first token was never used
    delete v1_me_path, headers: bearer(token)
    assert_response :unauthorized
    assert_equal 1, TravelerToken.prune
    assert_equal [ fresh ], TravelerToken.all
  end

  test "no token or a made-up one is 401" do
    delete v1_me_path
    assert_response :unauthorized
    delete v1_me_session_path, headers: bearer("made-up")
    assert_response :unauthorized
  end

  test "the preflight from hueni.me allows Authorization and PUT" do
    process :options, "/v1/me/session", headers: { "Origin" => "https://hueni.me", "Access-Control-Request-Headers" => "authorization" }
    assert_response :no_content
    assert_equal "https://hueni.me", response.headers["Access-Control-Allow-Origin"]
    assert_includes response.headers["Access-Control-Allow-Headers"], "Authorization"
    assert_includes response.headers["Access-Control-Allow-Methods"], "PUT"
  end
end
