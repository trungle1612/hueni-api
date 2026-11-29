# hueni's plain GET needs no CORS preflight, so the Allow-Origin header is enough.
class V1::VacancyController < V1::BaseController
  rate_limit to: 60, within: 1.minute

  # ?from=&to= (YYYY-MM-DD) &guests= (#311): that stay; none or invalid = tonight, 1 guest, cached.
  def show
    expires_in 1.minute, public: true
    from, to = date_param(:from), date_param(:to)
    guests = [ params[:guests].to_i, 1 ].max
    stay = from && to&.after?(from) && to - from <= Place::SITE_MAX_NIGHTS && from >= Date.current
    render json: stay || guests > 1 ? Vacancy.response(stay ? from : Date.current, stay ? to : Date.tomorrow, guests) : Vacancy.cached
  end

  private
    def date_param(name) = Date.iso8601(params[name].to_s) rescue nil
end
