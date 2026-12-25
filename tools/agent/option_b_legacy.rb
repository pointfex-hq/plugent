# frozen_string_literal: true

# Only required from the guarded test process. Never load the diagnostic worker's global seed or its database.
require File.expand_path('db/plugent/knowledge_gaps_schema_v1', Dir.pwd)

class OptionB::LegacyShop
  Contract = Plugent::Assistant::ProviderContract
  Script = Struct.new(:calls, :direct, :rounds) do
    def model
      'scripted'
    end

    def configured?
      true
    end

    def supports_tools?
      true
    end

    def complete(request)
      self.rounds += 1
      raise 'unexpected scripted round' if rounds > 3

      if calls.any?
        name, args = calls.shift
        call = Contract::ToolCall.new("read#{rounds}", name, args, JSON.generate(args), false)
        return Contract::Response.new(nil, [call], 'tool_calls', {}, model, model, model, {})
      end

      text = direct || quote_text(request)
      Contract::Response.new(text, [], 'stop', {}, model, model, model, {})
    end

    private

    def quote_text(request)
      result = JSON.parse(request.messages.last.content)
      quote = result.fetch('data')
      JSON.generate(quote.slice('lines', 'subtotal_bdt', 'total_bdt', 'conditional_totals_bdt'))
    end
  end

  attr_reader :account, :rounds

  def initialize
    @account = Account.create!(name: 'Fictional development kits')
    @owner = User.create!(name: 'Fictional owner', email: "dev-#{SecureRandom.hex(8)}@example.invalid",
                          password: "Test9!#{SecureRandom.hex(12)}", confirmed_at: Time.current)
    AccountUser.create!(account: account, user: @owner, role: :administrator)
    write { seed }
    publish_fixture!
    @context = Plugent::AssistantContext.for_owner_preview(account_id: account.id, actor: @owner)
  end

  def close
    write do
      Plugent::CatalogueItem.where(account_id: account.id).delete_all
      Plugent::BusinessSetting.where(account_id: account.id).delete_all
    end
    @owner.account_users.where(account: account).delete_all
    @owner.destroy!
    account.destroy!
  end

  def reprice(sku, amount)
    write { @items.fetch(sku).update!(price_bdt: amount, revision: @items.fetch(sku).revision + 1) }
    publish_fixture!
  end

  def check_setup
    write { Api::V1::Accounts::Plugent::SetupController.new.send(:readiness, account) }
  end

  def details(sku, id_for: nil)
    args = { 'sku' => sku }
    args['item_id'] = @items.fetch(id_for).id if id_for
    Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: args, context: @context).dig(:data, :item)
  end

  def print_quote(quantity)
    packs, remainder = quantity.divmod(100)
    return unless remainder.zero?

    item = write do
      Plugent::CatalogueItem.create!(account_id: account.id, kind: 'product', name: 'Labels, pack of 100', sku: 'PRINT',
                                     status: 'visible', price_mode: 'fixed', price_bdt: 450, stock: 20)
    end
    publish_fixture!
    args = { 'lines' => [{ 'item_id' => item.id, 'quantity' => packs }], 'location' => 'Mirpur' }
    Plugent::Assistant::Tools::CalculateQuote.new.call(arguments: args, context: @context).fetch(:data)
  end

  def reply(message, cart: nil, previous: nil, direct: nil, **options)
    language = options.fetch(:language, 'en')
    details_first = options.fetch(:details_first, false)
    script = Script.new(cart ? calls(cart, details_first) : [], direct, 0)
    @previous = previous
    runtime = Plugent::Assistant::AgentRuntime.new(memory: self, provider: script, budget: Object.new, rate_limiter: nil)
    result = runtime.call(context: @context, session_key: SecureRandom.uuid, message: message, language: language, persist: false,
                          policy_revision: 1)
    @rounds = script.rounds
    result
  end

  # Use only the designated predecessor. No Redis commit or server acceptance is simulated here.
  def read_snapshot(**)
    return { state: {}, history: [], version: 0 } unless @previous

    { state: @previous.fetch(:state), version: 1,
      history: [{ role: 'user', content: @previous[:user_message] }, { role: 'assistant', content: @previous[:assistant_message] }] }
  end

  private

  def write(&)
    Plugent::ShopContext.with(account_id: account.id, actor: @owner, write: true, &)
  end

  def publish_fixture!
    db = Account.connection
    revision = Plugent::PublicationVersion.find_by!(account_id: account.id)
    db.execute(<<~SQL)
      INSERT INTO plugent.publication_requests(account_id, actor_id, expected)
      VALUES (#{account.id}, #{@owner.id}, #{revision.version})
    SQL
    raise 'fixture publication failed' unless db.select_value('SELECT plugent.consume_publication()')
  end

  def seed
    Plugent::BusinessSetting.create!(account_id: account.id, language: 'bn', tone: 'friendly',
                                     delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 120)
    prices = { 'AB-1' => 950, 'AB-2' => 950, 'ND-৬' => 730, 'ND-6' => 910 }
    @items = prices.to_h do |sku, price|
      item = Plugent::CatalogueItem.create!(account_id: account.id, kind: 'product', status: 'visible', name: "Kit #{sku}",
                                            sku: sku, price_mode: 'fixed', price_bdt: price, stock: 11)
      [sku, item]
    end
  end

  def calls(cart, details_first)
    sku, quantity, area = cart
    id = @items.fetch(sku).id
    reads = []
    reads << ['get_product_details', { 'item_id' => id }] if details_first
    reads << ['calculate_quote', { 'lines' => [{ 'item_id' => id, 'quantity' => quantity }], 'location' => area }]
  end
end
