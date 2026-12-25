# frozen_string_literal: true

class SuperAdmin::PlugentLlmControlsController < SuperAdmin::ApplicationController
  layout 'super_admin/plugent_llm_controls'

  def show
    load_view_state
  end

  def activate
    result = control_service.activate!(
      profile_key: params[:profile_key].to_s,
      actor_id: current_super_admin.id,
      expected_lock_version: params[:lock_version]
    )
    if result[:ok]
      redirect_to super_admin_plugent_llm_controls_path, notice: "Activated profile #{params[:profile_key]}."
    else
      redirect_to super_admin_plugent_llm_controls_path, alert: "Drain timed out (#{result[:reason_code]}); runtime paused."
    end
  rescue Plugent::Assistant::LlmRuntimeControlService::Error => e
    redirect_to super_admin_plugent_llm_controls_path, alert: "Profile activation rejected: #{e.message}."
  end

  def restore
    result = control_service.restore_previous!(
      actor_id: current_super_admin.id,
      expected_lock_version: params[:lock_version]
    )
    if result[:ok]
      redirect_to super_admin_plugent_llm_controls_path, notice: "Restored profile #{result[:control].active_profile_key}."
    else
      redirect_to super_admin_plugent_llm_controls_path, alert: "Drain timed out (#{result[:reason_code]}); runtime paused."
    end
  rescue Plugent::Assistant::LlmRuntimeControlService::Error => e
    redirect_to super_admin_plugent_llm_controls_path, alert: "Restore rejected: #{e.message}."
  end

  def pause
    control = control_service.pause!(actor_id: current_super_admin.id, expected_lock_version: params[:lock_version])
    redirect_to super_admin_plugent_llm_controls_path, notice: "LLM runtime paused (generation #{control.generation})."
  rescue Plugent::Assistant::LlmRuntimeControlService::Error => e
    redirect_to super_admin_plugent_llm_controls_path, alert: "Pause rejected: #{e.message}."
  end

  def resume
    control = control_service.resume!(actor_id: current_super_admin.id, expected_lock_version: params[:lock_version])
    redirect_to super_admin_plugent_llm_controls_path, notice: "LLM runtime resumed (generation #{control.generation})."
  rescue Plugent::Assistant::LlmRuntimeControlService::Error => e
    redirect_to super_admin_plugent_llm_controls_path, alert: "Resume rejected: #{e.message}."
  end

  private

  def load_view_state
    @registry = Plugent::Assistant::LlmProfileRegistry.new
    @profiles = @registry.all
    @store = Plugent::Assistant::LlmControlStore.new
    @control = @store.current(role: 'super_admin')
    @audits = @store.recent_audits(limit: 15)
    # The cache section follows ?locale=bn. Anything else shows English.
    @page_locale = Plugent::Assistant::CacheUsage::LOCALES.include?(params[:locale].to_s) ? params[:locale].to_s : 'en'
    @operations = Plugent::Assistant::PreviewOperations.today
    @cache_lines = Plugent::Assistant::CacheUsage.today.lines(@page_locale)
  end

  def control_service
    Plugent::Assistant::LlmRuntimeControlService.new
  end
end
