# Public, unauthenticated /v1 for hueni.me. Not ApplicationController: allow_browser would block curl and uptime checks.
# CORS for hueni's origins only; the booking page's JSON POST gets a preflight answer here.
# /v1/me* (#350) take a traveller's bearer token (POST /v1/me/session), see authenticate_traveler.
class V1::BaseController < ActionController::API
  ALLOWED_ORIGINS = %w[https://hueni.me http://localhost:5173].freeze

  before_action :allow_cors

  def preflight
    response.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, DELETE"
    response.headers["Access-Control-Allow-Headers"] = "Content-Type, X-Booking-Unlock, Authorization"
    response.headers["Access-Control-Max-Age"] = "3600"
    head :no_content
  end

  private
    # A traveller's token reaches only /v1/me*; nothing else here reads it.
    def authenticate_traveler
      @traveler_token = TravelerToken.authenticate(request.authorization.to_s[/\ABearer (\S+)\z/, 1])
      return render json: { error: "unauthorized", message: "Đăng nhập lại bằng Zalo." }, status: :unauthorized unless @traveler_token
      @traveler_token.traveler.seen
    end

    def allow_cors
      response.headers["Vary"] = "Origin"
      origin = request.headers["Origin"]
      response.headers["Access-Control-Allow-Origin"] = origin if ALLOWED_ORIGINS.include?(origin)
    end
end
