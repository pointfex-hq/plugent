# frozen_string_literal: true

# Test data goes through the same locked snapshot replacement as the publisher.
# Invoke only after fixture setup, never from production readers or callbacks.
module PlugentPublication
  def publish_fixture(account, actor)
    db = Account.connection
    revision = Plugent::PublicationVersion.find_by(account_id: account.id)
    return unless revision && revision.version > revision.published_version

    db.execute(<<~SQL)
      INSERT INTO plugent.publication_requests(account_id, actor_id, expected)
      VALUES (#{account.id}, #{actor.id}, #{revision.version})
    SQL
    expect(db.select_value('SELECT plugent.consume_publication()')).to be(true)
  end
end
