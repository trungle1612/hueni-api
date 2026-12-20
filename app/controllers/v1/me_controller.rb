# Traveller login on hueni.me (#350): hue-ni gets a Zalo OAuth v4 code (PKCE) in the browser and posts it here with
# its code_verifier; we exchange it (the app secret stays here), read the Zalo profile, find or create the Traveler
# and answer our own bearer token. Zalo's tokens are not kept. Never a PMS Session or User, even for an owner's Zalo id.
class V1::MeController < V1::BaseController
  before_action :authenticate_traveler, except: :log_in
  rate_limit to: 10, within: 10.minutes, only: :log_in,
    with: -> { render json: { error: "rate_limited", message: "Thử lại sau ít phút." }, status: :too_many_requests }
  rate_limit to: 120, within: 10.minutes, only: :save_data, name: "data", by: -> { @traveler_token.traveler_id },
    with: -> { render json: { error: "rate_limited", message: "Thử lại sau ít phút." }, status: :too_many_requests }

  def log_in
    access_token = ZaloIdentity.access_token(params[:code].to_s, params[:code_verifier].to_s)
    return render json: { error: "zalo_refused", message: "Zalo chưa xác nhận đăng nhập. Thử lại." }, status: :unauthorized if access_token == :refused
    zalo = ZaloIdentity.me(access_token) if access_token
    return render json: { error: "zalo_unavailable", message: "Chưa kết nối được Zalo. Thử lại sau." }, status: :bad_gateway unless zalo

    traveler = Traveler.log_in(zalo)
    render json: { token: traveler.tokens.create!.token, name: traveler.name }
  end

  # Saved data (#351). It holds booking portal tokens: no-store, and `data` is filtered from logs and Rollbar.
  def show
    no_store
    traveler = @traveler_token.traveler
    render json: { name: traveler.name, data: traveler.data, version: traveler.data_version }
  end

  # PUT { data, version }: data is any JSON object (hue-ni's format, not checked), version = the one it was read at.
  # Parsed from the raw body, not params, so it is stored exactly as sent. The size check only limits what is stored:
  # Puma has read the body and the log line has parsed it by now; nginx's client_max_body_size (1 MB default) caps that.
  def save_data
    return render json: { error: "too_large", message: "Dữ liệu quá lớn." }, status: :content_too_large if (request.content_length || request.raw_post.bytesize) > Traveler::DATA_LIMIT
    body = JSON.parse(request.raw_post) rescue nil
    data, version = body.values_at("data", "version") if body.is_a?(Hash)
    return render json: { error: "invalid", message: "Dữ liệu không hợp lệ." }, status: :unprocessable_content unless data.is_a?(Hash) && version.is_a?(Integer) && version.between?(0, Traveler::MAX_VERSION)

    traveler = @traveler_token.traveler
    if traveler.save_data(data, version)
      render json: { version: traveler.data_version }
    else
      no_store
      render json: { error: "stale", data: traveler.data, version: traveler.data_version }, status: :conflict
    end
  end

  def log_out
    @traveler_token.destroy!
    head :no_content
  end

  def destroy
    @traveler_token.traveler.destroy!
    head :no_content
  end
end
