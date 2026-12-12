require 'rails_helper'

RSpec.describe ChatwootHub do
  it 'persists a stable installation identifier locally' do
    identifier = described_class.installation_identifier

    expect(identifier).to be_present
    expect(described_class.installation_identifier).to eq(identifier)
    expect(InstallationConfig.find_by!(name: 'INSTALLATION_IDENTIFIER').value).to eq(identifier)
  end

  it 'reports the local Community Edition configuration' do
    expect(described_class.pricing_plan).to eq('community')
    expect(described_class.pricing_plan_quantity).to eq(0)
    expect(described_class.billing_url).to be_nil
  end
end
