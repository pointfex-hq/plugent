# frozen_string_literal: true

class Plugent::PublicationChange
  def initialize(account, actor)
    @account = account
    @actor = actor
    @data = Plugent::PublishedShopData.new(account.id)
  end

  def review(**options)
    lock_review
    version = revision
    result = @data.preview(**options)
    return result unless version && version.published_version < version.version

    draft = @data.render_page(**options)
    result[:owner][:draft] = draft[:published]
    result[:owner][:draft_meta] = draft[:meta]
    result[:owner][:review] = signature(version, result[:published], draft[:published]) if complete?(result) && complete?(draft) && options.values.all?(&:zero?)
    result
  end

  def submit!(token)
    expected = review.dig(:owner, :review)
    raise stale unless expected && ActiveSupport::SecurityUtils.secure_compare(expected, token.to_s)

    version = revision

    ApplicationRecord.connection.execute(<<~SQL)
      INSERT INTO plugent.publication_requests(account_id, actor_id, expected)
      VALUES (#{@account.id}, #{@actor.id}, #{version.version})
    SQL
    version.version
  rescue ActiveRecord::RecordNotUnique
    raise stale
  end

  private

  def revision
    Plugent::PublicationVersion.find_by(account_id: @account.id)
  end

  def complete?(page)
    page[:meta].values.all?(&:nil?)
  end

  def lock_review
    key = ApplicationRecord.connection.quote("plugent.publication/#{@account.id}")
    ApplicationRecord.connection.execute("SELECT pg_advisory_xact_lock_shared(hashtextextended(#{key}, 0))")
  end

  def signature(version, published, draft)
    payload = JSON.generate([@account.id, @actor.id, version.version, version.published_version, published, draft])
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.key_generator.generate_key('plugent-publication-v1'), payload)
  end

  def stale
    Plugent::RequestError.new(:conflict, 'stale_publication')
  end
end
