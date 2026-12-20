# Traveller login on hueni.me (#350): hue-ni gets a Zalo OAuth v4 code (PKCE) in the browser and posts it here with
# its code_verifier; we exchange it (the app secret stays here), read the Zalo profile, find or create the Traveler
# and answer our own bearer token. Zalo's tokens are not kept. Never a PMS Session or User, even for an owner's Zalo id.
class V1::MeController < V1::BaseController
  before_action :authenticate_traveler, except: :log_in
  rate_limit to: 10, within: 10.minutes, only: :log_in,
    with: -> { render json: { error: "rate_limited", message: "Thử lại sau ít phút." }, status: :too_many_requests }

  def log_in
    access_token = ZaloIdentity.access_token(params[:code].to_s, params[:code_verifier].to_s)
    return render json: { error: "zalo_refused", message: "Zalo chưa xác nhận đăng nhập. Thử lại." }, status: :unauthorized if access_token == :refused
    zalo = ZaloIdentity.me(access_token) if access_token
    return render json: { error: "zalo_unavailable", message: "Chưa kết nối được Zalo. Thử lại sau." }, status: :bad_gateway unless zalo

    traveler = Traveler.log_in(zalo)
    render json: { token: traveler.tokens.create!.token, name: traveler.name }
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
