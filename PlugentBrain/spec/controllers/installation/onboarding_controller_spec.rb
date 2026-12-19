require 'rails_helper'

RSpec.describe 'Installation::Onboarding API', type: :request do
  describe 'GET /installation/onboarding' do
    context 'when CHATWOOT_INSTALLATION_ONBOARDING redis key is not set' do
      it 'redirects back' do
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
        get '/installation/onboarding'
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when CHATWOOT_INSTALLATION_ONBOARDING redis key is set' do
      it 'returns onboarding page' do
        Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
        get '/installation/onboarding'
        expect(response).to have_http_status(:success)
        Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
      end
    end
  end

  describe 'POST /installation/onboarding' do
    let(:account_builder) { instance_double(AccountBuilder, perform: true) }

    before do
      allow(AccountBuilder).to receive(:new).and_return(account_builder)
      Redis::Alfred.set(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING, true)
    end

    after do
      Redis::Alfred.delete(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)
    end

    context 'when onboarding succeeds' do
      it 'creates the account and clears the onboarding flag' do
        post '/installation/onboarding', params: { user: {} }

        expect(account_builder).to have_received(:perform)
        expect(response).to redirect_to('/')
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end

      it 'finishes local onboarding when an older form submits the updates checkbox' do
        post '/installation/onboarding', params: { user: {}, subscribe_to_updates: 1 }

        expect(account_builder).to have_received(:perform)
        expect(response).to redirect_to('/')
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).to be_nil
      end
    end

    context 'when onboarding fails' do
      it 'preserves the onboarding flag so the owner can retry' do
        allow(account_builder).to receive(:perform).and_raise('error')
        post '/installation/onboarding', params: { user: {} }
        expect(Redis::Alfred.get(Redis::Alfred::CHATWOOT_INSTALLATION_ONBOARDING)).not_to be_nil
      end
    end
  end
end
