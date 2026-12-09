# The guest's link (#325) carries its token in the path, which filter_parameters does not reach: hide it in the
# request lines Rails logs (and forwards to New Relic).
module FilterTokenPaths
  def filtered_path = super.sub(%r{\A(/v1/bookings/)[^/?]+}, '\1[FILTERED]')
end

ActiveSupport.on_load(:action_dispatch_request) { prepend FilterTokenPaths }
