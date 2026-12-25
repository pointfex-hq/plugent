# frozen_string_literal: true

# Evaluation metadata only. Read the same public projection as the assistant
# with an Owner context. Never query draft rows after switching to the restricted role.
module Pass6PublishedVariants
  def self.for_items(account:, owner:, items:)
    context = Plugent::AssistantContext.for_owner_preview(account_id: account.id, actor: owner)
    reader = Plugent::Assistant::Tools::AgenticDetails.new
    items.each_with_object({}) do |item, index|
      args = { 'item_id' => item.id }
      loop do
        result = reader.call(arguments: args, context: context)
        page = result.fetch(:data).fetch(:item)
        raise 'unexpected published item' unless page.fetch(:id) == item.id

        page.fetch(:variants).each { |variant| index[variant.fetch(:id)] = variant.fetch(:options) }
        break unless page[:next_cursor]

        args['cursor'] = page.fetch(:next_cursor)
      end
    end
  end
end
