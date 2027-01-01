require 'rails_helper'

RSpec.describe EventDisavowal::PasswordResetFromDisavowalForm, type: :model do
  let(:user) { create(:user, password: 'salty pickles') }
  let(:new_password) { 'saltier pickles' }
  let(:event) { create(:event, user: user) }

  subject { described_class.new(event) }

  it_behaves_like 'password validation'

  context 'with a valid password' do
    it 'resets the users password' do
      subject.submit(password: new_password)

      expect(user.reload.valid_password?(new_password)).to eq(true)
    end

    it 'deletes the site key, which cannot be rewrapped without the old password' do
      create_site_key(user, password: 'salty pickles')

      subject.submit(password: new_password)

      expect(user.reload.site_key).to be_nil
    end
  end

  context 'when the user has an active profile' do
    let(:user) { create(:user, :proofed) }

    it 'deactivates the profile' do
      profile = user.active_profile

      subject.submit(password: new_password)

      expect(profile.reload).to have_attributes(
        active: false,
        deactivation_reason: 'password_reset',
      )
    end
  end

  context 'when the user has a profile pending in person verification' do
    let!(:profile) { create(:profile, :in_person_verification_pending, user: user) }

    it 'marks the profile as password reset and leaves the enrollment pending' do
      subject.submit(password: new_password)

      expect(profile.reload.deactivation_reason).to eq('password_reset')
      expect(profile.in_person_enrollment.status).to eq('pending')
    end

    context 'when the password is not valid' do
      let(:new_password) { 'too short' }

      it 'does not change the profile' do
        subject.submit(password: new_password)

        expect(profile.reload.deactivation_reason).to be_nil
      end
    end
  end

  context 'with a password confirmation' do
    it 'resets the users password when the confirmation matches' do
      subject.submit(password: new_password, password_confirmation: new_password)

      expect(user.reload.valid_password?(new_password)).to eq(true)
    end

    it 'does not reset the users password when the confirmation does not match' do
      result = subject.submit(password: new_password, password_confirmation: 'different pickles')

      expect(result.success?).to eq(false)
      expect(result.errors[:password_confirmation]).to eq([t('errors.messages.password_mismatch')])
      expect(user.reload.valid_password?(new_password)).to eq(false)
    end
  end

  context 'with an invalid password' do
    let(:new_password) { 'too short' }

    it 'does not reset the users passowrd' do
      subject.submit(password: new_password)

      expect(user.reload.valid_password?(new_password)).to eq(false)
    end
  end
end
