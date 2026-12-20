# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc, :url,
  :last4, :door_code, # guest portal (#326)
  :code_verifier, /\Acode\z/, # traveller Zalo login (#350); a regex: :code alone would hide every key containing "code"
  /\Adata\z/, # traveller saved data (#351): holds booking portal tokens. A regex: :data alone would hide "metadata" too
  /\Aq\z/ # Tìm đặt phòng (#143): guest names and phones. A regex: :q alone would hide every key containing "q"
]
