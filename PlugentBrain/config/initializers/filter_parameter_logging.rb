# Be sure to restart your server when you modify this file.

# Generated or edited knowledge titles can contain the seller's private source text.
Rails.application.config.filter_parameters << proc do |key, value, params|
  next unless key == 'title' && value.is_a?(String)
  next unless params&.[]('controller') == 'api/v1/accounts/plugent/knowledge'

  value.replace('[FILTERED]')
end

# Configure sensitive parameters which will be filtered from the log file.
Rails.application.config.filter_parameters += [
  :password, :secret, :_key, :auth, :crypt, :salt, :certificate, :otp, :access, :private, :protected, :ssn,
  :install_url, :otp_secret, :otp_code, :backup_code, :mfa_token, :otp_backup_codes
]

# Uploaded photos can expose the original filename and temporary path when logged.
Rails.application.config.filter_parameters += [/\A(?:body|instructions|file|mapping|columns|photo|text|previous_text|replacement|preview_session_id)\z/]

Rails.application.config.filter_parameters += [/\A(?:conditions|exceptions)\z/]

# Canned response `files` are signed blob ids, which open the file without a session.
Rails.application.config.filter_parameters += [/\Afiles\z/]

# Regex to filter all occurrences of 'token' in keys except for 'website_token'
filter_regex = /\A(?!.*\bwebsite_token\b).*token/i

# Apply the regex for filtering
Rails.application.config.filter_parameters += [filter_regex]

# ActiveRecord filters binds on Base. Cover staged CSV payloads and the SKU conflict lookup.
ActiveSupport.on_load(:active_record) do
  self.filter_attributes += [/\A(?:conditions|exceptions|rows|accepted|normalized_sku)\z/]
end
