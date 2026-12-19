# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'SuperAdmin::PlugentLlmControls', type: :request do
  self.use_transactional_tests = false

  let!(:super_admin) { create(:super_admin) }
  let!(:shop) { create(:account, name: 'Shop Admin Test') }
  let!(:shop_admin) { create(:user, account: shop, role: :administrator) }
  let(:store) { Plugent::Assistant::LlmControlStore.new }
  let(:profiles_json) do
    JSON.generate([
                    {
                      key: 'economy', provider: 'groq', model: 'openai/gpt-oss-20b',
                      base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_GROQ_KEY',
                      input_rate_usd_per_m: '0.075', output_rate_usd_per_m: '0.30'
                    }
                  ])
  end

  before { clean_controls }

  after do
    clean_controls
    shop_admin.account_users.delete_all
    shop_admin.destroy!
    shop.destroy!
    super_admin.destroy!
  end

  def clean_controls
    store.with_control_tx do
      Plugent::LlmControlAudit.delete_all
      Plugent::LlmRuntimeControl.delete_all
    end
  end

  def with_env(overrides)
    previous = overrides.keys.index_with { |k| ENV.fetch(k, nil) }
    overrides.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  it 'denies unauthenticated users and shop admins on the server' do
    get '/super_admin/plugent_llm_controls'
    expect(response).to redirect_to(new_super_admin_session_path)

    post '/super_admin/plugent_llm_controls/pause', params: { lock_version: 0 }, headers: shop_admin.create_new_auth_token
    expect(response).to redirect_to(new_super_admin_session_path)
    expect(store.current(role: 'super_admin').paused?).to be(false)
  end

  it 'allows authenticated Super Admin to inspect read-only profiles without secrets and control runtime', :aggregate_failures do
    with_env('PLUGENT_LLM_PROFILES_JSON' => profiles_json, 'SYN_GROQ_KEY' => 'top-secret-never-render') do
      sign_in(super_admin, scope: :super_admin)

      get '/super_admin/plugent_llm_controls'
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Plugent LLM Runtime Controls', 'openai/gpt-oss-20b')
      expect(response.body).not_to include('top-secret-never-render')

      service = Plugent::Assistant::LlmRuntimeControlService.new
      service.verify_profile!(profile_key: 'economy', actor_id: super_admin.id) { |_p, _r| true }

      post '/super_admin/plugent_llm_controls/activate', params: {
        profile_key: 'economy', lock_version: store.current(role: 'super_admin').lock_version
      }
      expect(response).to redirect_to(super_admin_plugent_llm_controls_path)
      expect(store.current(role: 'super_admin').active_profile_key).to eq('economy')

      post '/super_admin/plugent_llm_controls/pause', params: { lock_version: store.current(role: 'super_admin').lock_version }
      expect(store.current(role: 'super_admin').paused?).to be(true)

      post '/super_admin/plugent_llm_controls/resume', params: { lock_version: store.current(role: 'super_admin').lock_version }
      expect(store.recent_audits.map(&:action)).to include('verify', 'activate', 'pause', 'resume')
    end
  end
end
