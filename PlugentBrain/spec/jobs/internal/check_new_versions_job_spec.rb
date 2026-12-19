require 'rails_helper'

RSpec.describe Internal::CheckNewVersionsJob do
  it 'leaves the cached version untouched for jobs in existing queues' do
    expect(Redis::Alfred).not_to receive(:set)

    expect(described_class.perform_now(refresh_billing: true)).to be(false)
  end
end
