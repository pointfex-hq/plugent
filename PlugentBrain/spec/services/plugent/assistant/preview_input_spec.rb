# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewInput do
  def prepare(text)
    described_class.prepare(text)
  end

  it 'keeps ordinary questions, identifiers and commercial numbers intact' do
    ['2x WL-4500 to Cumilla under 15,000?', 'ND-৬ price?', '250 ml, 12 মাস?', 'Do you take bKash?', 'Mirpur 10'].each do |message|
      expect(prepare(message)).to eq(text: message)
    end
  end

  it 'keeps only usable public choices when an address or phone is attached' do
    ['XL, house 41 road 9 Banani 01700-000-000', 'Banani XL, ০১৭০০ ০০০ ০০০', 'XL Banani, fake.person@example.invalid'].each do |message|
      result = prepare(message)
      expect(result[:text]).to include('Banani', 'XL')
      expect(result[:text]).not_to match(/\d|[০-৯@]|house|road|fake/i)
      expect(result[:minimized]).to be(true)
    end
  end

  it 'withholds credentials and unseparable personal details without calling the model' do
    ['OTP 314159', 'password=fictional-blue', 'আমার পাসওয়ার্ড ১২৩৪', 'NID: 0123456789012', 'Flat 3, Lane 6'].each do |message|
      result = prepare(message)
      expect(result[:text]).to be_empty
      expect(result.dig(:local_reply, :outcome)).to eq('clarify')
      expect(result.to_json).not_to include(message)
    end
  end

  it 'classifies local safety and handoff before dropping sensitive data' do
    ['Paid via bKash, transaction ID FAKEPAYZZ', 'I have paid, transaction reference: FAKEPAYZZ', 'Payment receipt FAKEPAYZZ',
     'txn ref FAKEPAYZZ', 'Talk to a human 01700000000', 'My order arrived damaged, OTP 314159'].each do |message|
      result = prepare(message)
      expect(result.dig(:local_reply, :outcome)).to eq('would_handoff')
      expect(result.to_json).not_to match(/FAKEPAYZZ|01700000000|314159/)
    end
  end

  it 'keeps one-time credentials private regardless of labels or language' do
    ['My one-time code is 314159', 'Verification code=1234', '2FA 451267', 'লগইন কোড ১২৩৪', 'ও টি পি ৭৬৪৩',
     'My login code is 741237', 'পাসকোড: fake-bn', 'my password is Banani XL'].each do |message|
      expect(prepare(message)).to include(text: '', local_reply: include(outcome: 'clarify')), message
    end
    expect(prepare('product code 314159')).to eq(text: 'product code 314159')
  end

  it 'withholds ambiguous credentials but preserves a clearly labelled product code' do
    ['My SMS code is 432198', 'My passphrase is FICTIONALBLUE', 'আমার পিন নম্বর ১২৩৪', 'code: 514579', 'pass key: FICTIONAL',
     'আমার কোড হলো ৮৮৭৭', 'login PIN নম্বর ২২০০', 'use this code 271894'].each do |message|
      expect(prepare(message)).to include(text: '', local_reply: include(outcome: 'clarify')), message
    end
    ['Item code 271894', 'Product code 432198', 'কালার কোড ১২৩৪', 'discount code available?'].each do |message|
      expect(prepare(message)).to eq(text: message)
    end
  end

  it 'routes references and confirmation notices to local review, even without the payment service name' do
    ['Payment successful, transaction #FAKETRACEZ', 'Transaction #FAKETRACEZ', 'Payment confirmed. Ref FAKETRACEZ',
     'পেমেন্ট করেছি FAKETRACEZ', 'TXN FAKETRACEZ'].each do |message|
      result = prepare(message)
      expect(result.dig(:local_reply, :reason_code)).to eq('payment_proof'), message
      expect(result.to_json).not_to include('FAKETRACEZ')
    end
  end

  it 'treats transaction labels with varied separators as proof, including after a policy question' do
    %w[trx txn transaction].product(['', ' ', '_', '-', "\n"], %w[id ref number code]).each do |label, separator, field|
      message = "Can I pay by card? #{label}#{separator}#{field}: FAKEONLYZZ"
      result = prepare(message)
      expect(result).to include(text: '', local_reply: include(reason_code: 'payment_proof')), message
      expect(result.to_json).not_to include('FAKEONLYZZ')
    end
  end

  it 'keeps explicit staff requests ahead of payment questions and personal detail cleanup' do
    ['Talk to a human. Do you accept bKash? 01700000000', 'Can I pay by Nagad? Connect me to a person',
     'একজন মানুষকে দিন, বিকাশ নেন?'].each do |message|
      expect(prepare(message).fetch(:local_reply)).to include(reason_code: 'human_requested', outcome: 'would_handoff')
    end
  end

  it 'keeps invalid input local even when the configured model limit would mask payment proof' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('PLUGENT_AGENT_MAX_INPUT_CHARS').and_return('100')
    ["transaction id FAKEONLYZZ\0", "transaction id FAKEONLYZZ #{'x' * 100}"].each do |message|
      expect(prepare(message)).to include(text: '', local_reply: include(reason_code: 'invalid_input'))
    end
  end

  it 'keeps proof private even when a payment question is also present' do
    result = prepare('Can I pay? My payment proof is trx ID ZZZFICTIONAL')
    expect(result.dig(:local_reply, :outcome)).to eq('would_handoff')
    expect(result.to_json).not_to include('ZZZFICTIONAL')
  end

  it 'withholds separated contact details and pasted access keys while allowing ordinary product terms' do
    ['Address label printer', 'block print cotton', 'Do you have a phone case?', 'safety pin'].each do |text|
      expect(prepare(text)).to eq(text: text)
    end
    ["০১৭০০\u200B০০০০০০", 'Tel +880 17 00 000 000', '০১৭০০/০০০/০০০', 'sk-test-FICTIONALKEY0123456789',
     'card: 1234 5678 9012 3456', 'trx: FAKEPAYMENT123', 'মোবাইল ০১৭০০-০০০-০০০'].each do |text|
      expect(prepare(text).fetch(:text)).to be_empty
    end
  end

  it 'does not mistake a contact identifier or a negated option for a buyer choice' do
    ['XL@banani.example.invalid', 'not XL, phone: 01700000000', 'my name is Ana Synthetic', 'OTP123456',
     'NID#12345', 'পাসওয়ার্ড: fake-bn', '৩ নং বাসা, ৪ নং গলি', 'Dhaka or Sylhet 01700000000'].each do |text|
      expect(prepare(text)).to include(text: '', local_reply: include(outcome: 'clarify')), text
    end
  end

  it 'drops Test Chat reports but preserves unrelated error events' do
    request = Struct.new(:url)
    event = Struct.new(:request)
    preview = event.new(request.new('https://example.invalid/api/v1/accounts/4/plugent/test_chat/turns'))
    other = event.new(request.new('https://example.invalid/api/v1/accounts/4/plugent/settings'))
    expect(PlugentPreviewEventFilter.call(preview, {})).to be_nil
    expect(PlugentPreviewEventFilter.call(other, {})).to equal(other)
  end

  it 'filters nested replacement text and the signed session from Rails logging' do
    filters = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    sample = { text: 'fictional-current', replacement: { previous_text: 'fictional-old' }, preview_session_id: 'fictional-session' }
    expect(filters.filter(sample).to_json).not_to include('fictional-')
  end

  context 'with Agentic selected' do
    before { allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return('agentic') }

    it 'keeps payment questions and minimizes only separable private input' do
      ['বিকাশ নেন?', 'Nagad available for a deposit?', 'bKash?', 'bKash: available?', 'Nagad for 125000 BDT?'].each { |q| expect(prepare(q)).to eq(text: q) }
      ['০ ১ ৭ ০ ০ ১ ২ ৩ ৪ ৫ ৬', 'person@example.invalid', '১7০০-০০০-০০০'].each do |contact|
        result = prepare("Copper satin finish? #{contact}")
        expect(result).to include(minimized: true, text: 'Copper satin finish? [omitted]')
        expect(result.to_json).not_to include(contact)
      end
    end

    it 'keeps proof, addresses and credentials out of the model even when combined with options' do
      ['OTP ১২৩৪ XL', 'XL Banani road 88', 'Payment receipt 1234', 'txn: secret99', 'bKash: ABC123456'].each do |text|
        expect(prepare(text)).to include(text: '', local_reply: include(outcome: 'clarify'))
      end
    end
  end

  it 'preserves ordinary payment conversation and removes clearly labelled references' do
    ['I have paid, when can I collect?', 'পেমেন্ট করেছি, কবে পাব?', 'Payment sent, is my booking ready?'].each do |text|
      expect(described_class.agentic(text)).to eq(text: text)
    end
    input = 'Transaction ID: AB12CD67, when can I collect?'
    expect(described_class.agentic(input)).to include(minimized: true, text: '[omitted], when can I collect?')
    expect(described_class.agentic('Transaction ID: AB12CD67')[:local_reply]).to be_present
    expect(described_class.agentic('Payment sent AB12CD67')[:local_reply]).to be_present
  end


  it 'preserves ordinary catalogue terms and protects private values in different scripts' do
    ['Do you sell a rolling pin?', 'flat ribbon cable', 'road map', 'token ring', 'block printing', 'পিন আছে?'].each do |text|
      expect(described_class.agentic(text)).to eq(text: text)
    end
    ['PIN: ১২৩৪', 'token=abcdef', 'pin is 8456', 'flat 61', 'Street 9', 'OTP ٣٤٥٦', 'password: abc'].each do |text|
      expect(described_class.agentic(text)[:local_reply]).to be_present
    end
    ['０１７１２３４５６７８', '٠١٧١٢٣٤٥٦٧٨', '+880 1712-345678'].each do |phone|
      expect(described_class.agentic("flat ribbon cable? #{phone}")[:text]).to eq('flat ribbon cable? [omitted]')
    end
  end

end
