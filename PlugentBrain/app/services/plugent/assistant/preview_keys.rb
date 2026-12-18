# frozen_string_literal: true

# Scoped session identifiers are signed before leaving Rails. Only hashed IDs enter Redis keys.
class Plugent::Assistant::PreviewKeys
  ROOT = "plugent:#{Rails.env}:test_chat".freeze
  VERSION = 'v2'
  LEGACY_ACTIVE_PATTERN = 'plugent:test_chat:active:*'
  ACTIVE_PATTERN = "#{ROOT}:#{VERSION}:*:active:*".freeze

  def initialize(account_id:, actor_id:)
    @identity = Plugent::Assistant::PreviewIdentity.new(account_id: account_id, actor_id: actor_id)
    @scope = "#{@identity.account_id}:#{@identity.actor_id}"
    @prefix = "#{ROOT}:#{VERSION}:#{@scope}"
  end

  def new_session
    "#{ROOT}:#{@scope}:#{SecureRandom.uuid}"
  end

  def valid_session?(session)
    return false unless session.is_a?(String)

    prefix, _, uuid = session.rpartition(':')
    prefix == "#{ROOT}:#{@scope}" && Plugent::Assistant::PreviewTurns::UUID.match?(uuid)
  end

  def turn_prefix
    "#{@prefix}:turn:"
  end

  def turn(id)
    "#{turn_prefix}#{id}"
  end

  def legacy_turn(id)
    "plugent:test_chat:#{@scope}:#{id}"
  end

  def tombstone(id)
    "#{ROOT}:#{@scope}:cancelled:#{id}"
  end

  def active(session)
    "#{@prefix}:active:#{Digest::SHA256.hexdigest(session)}"
  end

  def sequence(session)
    "#{@prefix}:sequence:#{Digest::SHA256.hexdigest(session)}"
  end

  def self.turn_for_active(key, id)
    prefix, _, digest = key.rpartition(':active:')
    return unless prefix.match?(/\A#{Regexp.escape(ROOT)}:#{VERSION}:\d+:\d+\z/o) && digest.match?(/\A[0-9a-f]{64}\z/)
    return unless Plugent::Assistant::PreviewTurns::UUID.match?(id.to_s)

    "#{prefix}:turn:#{id}"
  end

  def self.conversation(kind, account_id, session)
    digest = Digest::SHA256.hexdigest(session)
    return "plugent:assistant:#{kind}:#{account_id}:#{digest}" unless session.start_with?("preview:#{ROOT}:")

    # Keep human waits across changes to the transcript format. The signed scope includes the actor.
    namespace = kind == :conversation ? ROOT : "#{ROOT}:#{VERSION}"
    "#{namespace}:#{kind}:#{account_id}:#{digest}"
  end
end
