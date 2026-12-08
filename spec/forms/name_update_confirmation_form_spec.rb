require 'rails_helper'

RSpec.describe NameUpdateConfirmationForm do
  subject(:form) do
    described_class.new(user:, password:, pending_update:, user_session:)
  end

  let(:user) { create(:user, :proofed) }
  let(:profile) { user.active_profile }
  let(:password) { user.password }
  let(:user_session) { {} }
  let(:issuer) { 'urn:gov:gsa:openidconnect:sp:ssa' }
  let(:payload) do
    {
      first_name: 'FAKEY',
      middle_name: 'Q',
      last_name: 'NEWNAME',
      prior_first_name: 'Fakey',
      prior_last_name: 'McFakerson',
      dob: '1938-10-06',
    }
  end
  let(:occurred_at) { 1.day.ago.change(usec: 0) }
  let(:pending_update) do
    PendingNameUpdate.record!(user:, issuer:, jti: SecureRandom.uuid, occurred_at:, payload:)
  end

  before do
    allow(IdentityConfig.store).to receive(:name_update_from_agency_enabled).and_return(true)
  end

  describe '#submit' do
    context 'with the correct password and a matching update' do
      it 'updates the middle and last name and keeps everything else' do
        original = profile.decrypt_pii(password)

        result = form.submit

        expect(result.success?).to eq(true)
        updated = profile.reload.decrypt_pii(password)
        expect(updated.first_name).to eq(original.first_name)
        expect(updated.middle_name).to eq('Q')
        expect(updated.last_name).to eq('NEWNAME')
        expect(updated.ssn).to eq(original.ssn)
        expect(updated.dob).to eq(original.dob)
        expect(updated.address1).to eq(original.address1)
        expect(updated.phone).to eq(original.phone)
      end

      it 'keeps the profile verification metadata' do
        verified_at = profile.verified_at
        activated_at = profile.activated_at
        idv_level = profile.idv_level

        expect { form.submit }.not_to change { user.profiles.count }

        profile.reload
        expect(profile.active).to eq(true)
        expect(profile.verified_at).to eq(verified_at)
        expect(profile.activated_at).to eq(activated_at)
        expect(profile.idv_level).to eq(idv_level)
        expect(profile.proofing_components['name_of_record_update']).to include(
          'issuer' => issuer,
          'occurred_at' => occurred_at.iso8601,
        )
      end

      it 'issues a new personal key that recovers the updated PII' do
        form.submit

        expect(form.personal_key).to be_present
        expect(PersonalKeyGenerator.new(user.reload).verify(form.personal_key)).to eq(true)
        recovered = profile.reload.recover_pii(
          PersonalKeyGenerator.new(user).normalize(form.personal_key),
        )
        expect(recovered.last_name).to eq('NEWNAME')
      end

      it 'refreshes the compound PII fingerprint' do
        expect { form.submit }.to(change { profile.reload.name_zip_birth_year_signature })
      end

      it 'updates the PII cached in the session' do
        form.submit

        cached = Pii::Cacher.new(user, user_session).fetch(profile.id)
        expect(cached.last_name).to eq('NEWNAME')
      end

      it 'deletes the pending update' do
        form.submit

        expect(PendingNameUpdate.exists?(pending_update.id)).to eq(false)
      end

      it 'treats a missing middle name as removing it' do
        payload[:middle_name] = nil

        form.submit

        expect(profile.reload.decrypt_pii(password).middle_name).to be_nil
      end

      it 'accepts a prior date of birth stored in the legacy American format' do
        pii = profile.decrypt_pii(password)
        pii.dob = '10/06/1938'
        profile.encrypt_pii(pii, password)
        profile.save!

        expect(form.submit.success?).to eq(true)
      end

      context 'with saved verification history' do
        let(:attempt_events) { [{ 'event' => 'example' }] }

        before do
          allow(IdentityConfig.store).to receive(:historical_attempts_api_enabled).and_return(true)
          profile.create_user_proofing_event(
            password:,
            personal_key: PersonalKeyGenerator.new(user).generate!,
            attempt_events:,
          )
        end

        it 're-encrypts it with the new personal key' do
          form.submit

          recovered = profile.reload.recover_attempt_events(personal_key: form.personal_key)
          expect(JSON.parse(recovered)).to eq(attempt_events)
        end
      end
    end

    context 'with the wrong password' do
      let(:password) { 'not the password' }

      it 'fails and changes nothing' do
        original_pii = profile.encrypted_pii_multi_region

        result = form.submit

        expect(result.success?).to eq(false)
        expect(result.to_h[:error_details]).to eq(password: { password_incorrect: true })
        expect(form.mismatch?).to eq(false)
        expect(profile.reload.encrypted_pii_multi_region).to eq(original_pii)
        expect(PendingNameUpdate.exists?(pending_update.id)).to eq(true)
      end
    end

    shared_examples 'a discarded update' do |reason|
      it "discards the update as a #{reason} mismatch without changing the profile" do
        original_pii = profile.encrypted_pii_multi_region

        result = form.submit

        expect(result.success?).to eq(false)
        expect(result.to_h[:mismatch_reason]).to eq(reason)
        expect(form.mismatch?).to eq(true)
        expect(profile.reload.encrypted_pii_multi_region).to eq(original_pii)
        expect(PendingNameUpdate.exists?(pending_update.id)).to eq(false)
      end
    end

    context 'when the prior last name does not match the profile' do
      before { payload[:prior_last_name] = 'SOMEONEELSE' }

      it_behaves_like 'a discarded update', :prior_name
    end

    context 'when the first name changes' do
      before { payload[:first_name] = 'DIFFERENT' }

      it_behaves_like 'a discarded update', :first_name_changed
    end

    context 'when the date of birth does not match the profile' do
      before { payload[:dob] = '1990-01-01' }

      it_behaves_like 'a discarded update', :dob
    end
  end
end
