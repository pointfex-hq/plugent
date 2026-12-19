# frozen_string_literal: true

class Plugent::RequestError < StandardError
  attr_reader :status, :code, :fields

  def initialize(status, code, fields = [])
    @status = status
    @code = code
    @fields = fields
    super(code)
  end
end
