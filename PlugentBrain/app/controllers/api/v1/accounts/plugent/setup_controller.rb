# frozen_string_literal: true

class Api::V1::Accounts::Plugent::SetupController < Api::V1::Accounts::Plugent::BaseController
  def show
    data = with_shop { |account| snapshot(profile_for(account), account) }
    render json: { data: data }
  end

  def templates
    data = with_shop { ::Plugent::Templates.all }
    render json: { data: data }
  end

  def update
    body = request_body('revision', 'template_key', 'step', 'completed')
    data = with_shop(write: true) do |account|
      profile = profile_for(account)
      check_revision!(body['revision'], profile)
      save_step!(profile, account, body)
      snapshot(profile, account)
    end
    render json: { data: data }
  end

  private

  def profile_for(account)
    ::Plugent::SetupProfile.find_or_initialize_by(account_id: account.id)
  end

  def readiness(account)
    {
      settings: ::Plugent::BusinessSetting.exists?(account_id: account.id),
      catalogue: ::Plugent::CatalogueItem.exists?(account_id: account.id, status: 'visible'),
      knowledge: ::Plugent::KnowledgeEntry.eligible_for_assistant(account.id).exists?
    }
  end

  def snapshot(profile, account)
    progress = readiness(account)
    {
      template_key: profile.template_key, step: profile.step, revision: profile.persisted? ? profile.revision : 0,
      completed: profile.completed, readiness: progress
    }
  end

  def save_step!(profile, account, body)
    template = body.fetch('template_key', profile.template_key)
    step = body.fetch('step', profile.step)
    completed = body.fetch('completed', false)
    validate_step!(profile, step, completed)
    revision = profile.persisted? ? profile.revision + 1 : 1
    profile.update!(template_key: template, step: step, completed: completed, revision: revision)
    ::Plugent::ShopContext.mark_data_started!(account)
  end

  def validate_step!(profile, step, completed)
    invalid!('step') unless valid_step?(step, profile.step)
    invalid!('completed') unless [true, false].include?(completed) && (!completed || step == 4)
  end

  def valid_step?(step, previous)
    step.is_a?(Integer) && (1..4).cover?(step) && step <= previous + 1
  end
end
