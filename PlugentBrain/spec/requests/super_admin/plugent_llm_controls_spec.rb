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

  describe 'prompt cache today' do
    let(:today) { Time.current.in_time_zone('Asia/Dhaka').to_date.iso8601 }

    def platform_tx(&)
      ActiveRecord::Base.transaction do
        ActiveRecord::Base.connection.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        ActiveRecord::Base.connection.execute("SELECT set_config('plugent.account_id', '#{shop.id}', true)")
        ActiveRecord::Base.connection.execute("SELECT set_config('plugent.actor_id', '', true)")
        yield
      end
    end

    # Other examples settle spend into today's platform window, so start each example from an empty one.
    before { platform_tx { Plugent::LlmPlatformBudget.delete_all } }
    after { platform_tx { Plugent::LlmPlatformBudget.delete_all } }

    it 'shows the daily cache-hit figure in English and Bangla without reading shop ledgers', :aggregate_failures do
      sign_in(super_admin, scope: :super_admin)
      get '/super_admin/plugent_llm_controls'
      expect(response.body).to include('No provider has reported cached prompt tokens today.')

      platform_tx do
        Plugent::LlmPlatformBudget.create!(period_kind: 'daily', period_key: today,
                                           cache_reported_input_tokens: 12_000, cached_input_tokens: 8_448)
      end
      get '/super_admin/plugent_llm_controls'
      section = Nokogiri::HTML(response.body).at_css('[data-testid="prompt-cache-today"]').text.squish
      expect(response.body).to include('preview-operations', 'Provider errors', 'BDT per verified unit')
      expect(section).to include('Prompt cache today', "Date: #{today} (Bangladesh time)",
                                 '70% of reported prompt tokens were reused from the provider cache (8,448 of 12,000).',
                                 'Spend is reserved at the full input rate.')

      get '/super_admin/plugent_llm_controls', params: { locale: 'bn' }
      expect(response.body).to include('<html lang="bn">')
      section = Nokogiri::HTML(response.body).at_css('[data-testid="prompt-cache-today"]').text.squish
      expect(response.body).to include('আজকের চ্যাট পরীক্ষা')
      expect(section).to include('আজকের প্রম্পট ক্যাশ', "তারিখ: #{today} (বাংলাদেশ সময়)", 'জানানো প্রম্পট টোকেনের 70%',
                                 '12,000টির মধ্যে 8,448টি')

      tables = Nokogiri::HTML(response.body).css('table')
      expect(tables.map { |table| table.parent['data-testid'] }).to eq(%w[table-scroll table-scroll])

      get '/super_admin/plugent_llm_controls', params: { locale: 'xx' }
      expect(response.body).to include('<html lang="en">', '70% of reported prompt tokens')
    end

    it 'keeps the figure away from shop admins and signed-out visitors' do
      get '/super_admin/plugent_llm_controls', params: { locale: 'bn' }, headers: shop_admin.create_new_auth_token
      expect(response).to redirect_to(new_super_admin_session_path)
      expect(response.body).not_to include('prompt-cache-today', 'preview-operations')
    end
  end
end
