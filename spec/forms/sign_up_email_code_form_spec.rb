require 'rails_helper'

RSpec.describe SignUpEmailCodeForm do
  let(:email) { 'new.person@example.com' }
  let(:code) { '123456' }
  let(:email_code) { SignUpEmailCode.new({}) }
  let(:max_attempts) { 3 }

  before do
    allow(IdentityConfig.store).to receive(:sign_up_email_code_max_attempts)
      .and_return(max_attempts)
    email_code.store(email:, terms_accepted: true, code:, email_address_id: nil)
  end

  def submit(code, email_code: self.email_code)
    described_class.new(email_code:).submit(code:)
  end

  def error(result)
    result.to_h[:error_details]&.dig(:code)&.keys
  end

  it 'accepts the right code, with spaces around it' do
    expect(submit(' 123456 ').to_h).to include(success: true)
  end

  it 'refuses a wrong code' do
    expect(error(submit('654321'))).to eq([:incorrect])
  end

  it 'does not count something that is not a code as a guess' do
    (max_attempts + 1).times do
      [nil, '', '12345', '1234567', 'abcdef', "123456\n1"].each do |value|
        expect(error(submit(value))).to eq([:pattern_mismatch])
      end
    end

    expect(submit(code)).to be_success
  end

  it 'refuses an expired code' do
    travel_to(16.minutes.from_now) do
      expect(error(submit(code))).to eq([:expired])
    end
  end

  it 'refuses every guess for the email address after too many wrong ones' do
    max_attempts.times { expect(error(submit('000000'))).to eq([:incorrect]) }

    form = described_class.new(email_code:)
    expect(error(form.submit(code:))).to eq([:rate_limited])
    expect(form).to be_rate_limited

    other_session = SignUpEmailCode.new({})
    other_session.store(
      email: 'New.Person@example.com',
      terms_accepted: true, code: '111111', email_address_id: nil
    )
    expect(error(submit('111111', email_code: other_session))).to eq([:rate_limited])
  end

  it 'refuses guesses over the limit that were sent at the same time' do
    forms = Array.new(max_attempts + 1) { described_class.new(email_code:) }
    forms.each { |form| form.send(:rate_limiter).fetch_state! }

    results = forms.map { |form| error(form.submit(code: '000000')) }

    expect(results).to eq([[:incorrect]] * max_attempts + [[:rate_limited]])
  end

  it 'starts counting again after the right code' do
    (max_attempts - 1).times { submit('000000') }
    expect(submit(code)).to be_success

    (max_attempts - 1).times { submit('000000') }
    expect(submit(code)).to be_success
  end
end
