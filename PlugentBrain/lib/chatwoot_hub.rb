class ChatwootHub
  def self.installation_identifier
    identifier = InstallationConfig.find_by(name: 'INSTALLATION_IDENTIFIER')&.value
    identifier ||= InstallationConfig.create!(name: 'INSTALLATION_IDENTIFIER', value: SecureRandom.uuid).value
    identifier
  end

  def self.pricing_plan
    'community'
  end

  def self.pricing_plan_quantity
    0
  end

  def self.billing_url
    nil
  end
end
