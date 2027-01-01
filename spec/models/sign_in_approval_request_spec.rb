require 'rails_helper'

RSpec.describe SignInApprovalRequest do
  let(:user) { create(:user) }

  describe '.start!' do
    it 'starts a request with a number that only the returned object has' do
      freeze_time
      device = create(:device, user:)

      request = SignInApprovalRequest.start!(user:, device:, issuer: 'urn:test')

      expect(request).to be_pending
      expect(request.expires_at).to eq(10.minutes.from_now)
      expect(request.number).to match(/\A\d{6}\z/)

      loaded = SignInApprovalRequest.find(request.id)
      expect(loaded.number).to be_nil
      expect(loaded.attributes.values).to_not include(request.number)
      expect(loaded.device).to eq(device)
      expect(loaded.issuer).to eq('urn:test')
    end

    it 'gives each request its own challenge' do
      challenges = Array.new(2) { SignInApprovalRequest.start!(user:).webauthn_challenge }

      expect(challenges.uniq.count).to eq(2)
      expect(challenges.map { Base64.urlsafe_decode64(it).bytesize }).to all eq(32)
    end

    it 'replaces a request that is still waiting' do
      replaced = SignInApprovalRequest.start!(user:)
      other_person = SignInApprovalRequest.start!(user: create(:user))

      request = SignInApprovalRequest.start!(user:)

      expect(user.sign_in_approval_requests.pending).to eq([request])
      expect(replaced.reload.status).to eq('cancelled')
      expect(other_person.reload).to be_pending
    end

    it 'replaces a request that expired without an answer' do
      create(:sign_in_approval_request, user:, expires_at: 1.minute.ago)

      expect { SignInApprovalRequest.start!(user:) }.to_not raise_error
    end
  end

  it 'allows one waiting request for each person' do
    create(:sign_in_approval_request, user:)

    expect { create(:sign_in_approval_request, user:) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  describe '#approve!' do
    let(:request) { create(:sign_in_approval_request, user:, shown_number: '012345') }

    it 'approves with the number on the computer' do
      expect(request.approve!(number: '012345')).to eq(:approved)
      expect(request.reload.status).to eq('approved')
    end

    it 'counts a wrong number and keeps waiting' do
      expect(request.approve!(number: '12345')).to eq(:wrong_number)
      expect(request.reload).to be_pending
      expect(request.wrong_number_count).to eq(1)
    end

    it 'ends the request at the last wrong number' do
      3.times { expect(request.approve!(number: '999999')).to eq(:wrong_number) }

      expect(request.reload.status).to eq('failed')
      expect(request.approve!(number: '012345')).to eq(:not_pending)
    end

    it 'refuses a number from another request' do
      other = create(:sign_in_approval_request, shown_number: '555555')
      other.update!(number_fingerprint: request.number_fingerprint)

      expect(other.approve!(number: '012345')).to eq(:wrong_number)
    end

    it 'refuses a request that expired' do
      request

      travel_to(11.minutes.from_now) do
        expect(request.approve!(number: '012345')).to eq(:not_pending)
      end
    end

    it 'refuses a request that was denied from another object' do
      SignInApprovalRequest.find(request.id).deny!

      expect(request.approve!(number: '012345')).to eq(:not_pending)
    end
  end

  describe '#deny!' do
    it 'ends a waiting request once' do
      request = create(:sign_in_approval_request)

      expect(request.deny!).to eq(true)
      expect(request.reload.status).to eq('denied')
      expect(request.deny!).to eq(false)
    end

    it 'leaves an approved request alone' do
      request = create(:sign_in_approval_request, :approved)

      expect(request.deny!).to eq(false)
      expect(request.reload.status).to eq('approved')
    end
  end

  describe '#cancel!' do
    it 'ends a waiting request' do
      request = create(:sign_in_approval_request)

      expect(request.cancel!).to eq(true)
      expect(request.reload.status).to eq('cancelled')
    end
  end

  describe '#complete!' do
    it 'uses an approval once' do
      request = create(:sign_in_approval_request, :approved)

      expect(SignInApprovalRequest.find(request.id).complete!).to eq(true)
      expect(request.complete!).to eq(false)
      expect(request.status).to eq('completed')
    end

    it 'refuses a request that nobody approved' do
      request = create(:sign_in_approval_request)

      expect(request.complete!).to eq(false)
      expect(request.reload).to be_pending
    end

    it 'refuses an approval that expired' do
      request = create(:sign_in_approval_request, :approved, expires_at: 1.second.ago)

      expect(request.complete!).to eq(false)
    end
  end

  it 'is deleted with the account' do
    request = create(:sign_in_approval_request, user:)

    user.destroy!

    expect(SignInApprovalRequest.exists?(request.id)).to eq(false)
  end
end
