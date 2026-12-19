# frozen_string_literal: true

class Plugent::PublicationChange
  def initialize(account, actor)
    @account = account
    @actor = actor
    @data = Plugent::PublishedShopData.new(account.id)
  end

  def review(continuation: nil, **options)
    lock_review
    version = revision
    if continuation
      state = verifier.verified(continuation, purpose: 'review-page')
      raise stale unless version && state && state.first(3) == [@account.id, @actor.id, version.version]

      return comparison(version, state[3], state[4])
    end
    return @data.preview(**options) unless version && version.published_version < version.version && options.values.all?(&:zero?)

    comparison(version, 0, nil)
  end

  def submit!(token)
    raise stale unless token.is_a?(String) && token.match?(/\A[0-9a-f]{64}\z/)

    page = review
    while page[:owner][:continuation]
      page = review(continuation: page[:owner][:continuation])
    end
    expected = page[:owner][:review]
    raise stale unless expected && ActiveSupport::SecurityUtils.secure_compare(expected, token)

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

  def comparison(version, offset, previous)
    result = @data.preview(offset: offset)
    draft = @data.render_page(offset: offset)
    extra, more = review_details(offset)
    digest = signature(version, previous, result[:published], draft[:published], extra)
    owner = result[:owner]
    owner[:draft] = draft[:published]
    owner[:details] = extra
    if more || result[:meta].values.any? || draft[:meta].values.any?
      state = [@account.id, @actor.id, version.version, offset + Plugent::PublishedShopData::PAGE_SIZE, digest]
      owner[:continuation] = verifier.generate(state, purpose: 'review-page', expires_in: 30.minutes)
    else
      owner[:review] = digest
    end
    result
  end

  def review_details(offset)
    size = Plugent::PublishedShopData::PAGE_SIZE
    fields = Plugent::ShopField.where(account_id: @account.id, publication: 'published').order(:id).offset(offset).limit(size + 1).to_a
    scheduled = Plugent::KnowledgeEntry.where(account_id: @account.id, active: true, private_entry: false, lost_variant: false)
                                      .where('starts_at > ?', Time.current).order(:id).offset(offset).limit(size + 1).to_a
    extra = {
      fields: fields.first(size).map { |field| field.definition.slice('label', 'aliases', 'meaning', 'uses').merge(id: field.id) },
      scheduled: scheduled.first(size).map { |entry| entry.slice(:id, :title, :body, :starts_at, :expires_at, :catalogue_item_id, :variant_id, :topic_id) }
    }
    [extra, fields.size > size || scheduled.size > size]
  end

  def verifier
    Rails.application.message_verifier('plugent-review-pages')
  end

  def lock_review
    key = ApplicationRecord.connection.quote("plugent.publication/#{@account.id}")
    ApplicationRecord.connection.execute("SELECT pg_advisory_xact_lock_shared(hashtextextended(#{key}, 0))")
  end

  def signature(version, previous, published, draft, extra)
    payload = JSON.generate([@account.id, @actor.id, version.version, version.published_version, previous, published, draft, extra])
    OpenSSL::HMAC.hexdigest('SHA256', Rails.application.key_generator.generate_key('plugent-publication-v1'), payload)
  end

  def stale
    Plugent::RequestError.new(:conflict, 'stale_publication')
  end
end
