require 'rails_helper'
require 'rake'

RSpec.describe 'rotate' do
  let(:user) { create(:user, :with_phone, with: { phone: '703-555-5555' }) }
  before do
    Rake.application.rake_require('lib/tasks/rotate', [Rails.root.to_s])
    Rake::Task.define_task(:environment)
    ENV['PROGRESS'] = 'no'
  end
  after do
    ENV['PROGRESS'] = 'yes'
  end

  describe 'attribute_encryption_key' do
    it 'runs successfully' do
      auth_app = create(:auth_app_configuration, user: user)
      phone_number_opt_out = PhoneNumberOptOut.create_or_find_with_phone(
        Faker::PhoneNumber.cell_phone,
      )

      old_email = user.email_addresses.first.email
      old_phone = user.phone_configurations.first.phone
      old_otp_secret_key = auth_app.otp_secret_key
      old_encrypted_email_address_email = user.email_addresses.first.encrypted_email
      old_encrypted_phone = user.phone_configurations.first.encrypted_phone
      old_encrypted_otp_secret_key = auth_app.encrypted_otp_secret_key

      old_opt_out_phone = phone_number_opt_out.phone
      old_encrypted_opt_out_phone = phone_number_opt_out.encrypted_phone

      rotate_attribute_encryption_key

      Rake::Task['rotate:attribute_encryption_key'].execute

      user.reload
      user.phone_configurations.reload
      user.auth_app_configurations.reload
      expect(user.phone_configurations.first.phone).to eq old_phone
      expect(user.email_addresses.first.email).to eq old_email
      expect(user.auth_app_configurations.first.otp_secret_key).to eq old_otp_secret_key
      expect(user.email_addresses.first.encrypted_email).to_not eq old_encrypted_email_address_email
      expect(user.phone_configurations.first.encrypted_phone).to_not eq old_encrypted_phone
      expect(user.auth_app_configurations.first.encrypted_otp_secret_key).to_not eq(
        old_encrypted_otp_secret_key,
      )

      phone_number_opt_out.reload
      expect(phone_number_opt_out.phone).to eq old_opt_out_phone
      expect(phone_number_opt_out.encrypted_phone).to_not eq old_encrypted_opt_out_phone
    end

    it 'does not raise an exception when encrypting/decrypting a user' do
      allow_any_instance_of(EmailAddress).to receive(:email).and_raise(StandardError)

      expect do
        Rake::Task['rotate:attribute_encryption_key'].execute
      end.to_not raise_error
    end

    it 'outputs diagnostic information on users that throw exceptions ' do
      allow_any_instance_of(EmailAddress).to receive(:email).and_raise(StandardError)

      expect do
        Rake::Task['rotate:attribute_encryption_key'].execute
      end.to output(/Error with user id:#{user.id}/).to_stdout
    end
  end

  describe 'attribute_encryption_key with a phone number opt out that raises' do
    it 'outputs the opt out id and rotates the rest' do
      opt_outs = ['+1 703-555-0100', '+1 703-555-0101'].map do |phone|
        PhoneNumberOptOut.create_or_find_with_phone(phone)
      end
      old_values = opt_outs.map(&:encrypted_phone)
      rotate_attribute_encryption_key
      allow(KeyRotator::AttributeEncryption).to receive(:new).and_wrap_original do |method, model|
        raise 'rotate error' if model == opt_outs.first
        method.call(model)
      end

      expect { Rake::Task['rotate:attribute_encryption_key'].execute }.to output(
        /Error with phone number opt out id:#{opt_outs.first.id} rotate error/,
      ).to_stdout

      expect(opt_outs.first.reload.encrypted_phone).to eq(old_values.first)
      expect(opt_outs.second.reload.encrypted_phone).to_not eq(old_values.second)
    end
  end

  describe 'attribute_encryption_key with an in-person notification phone' do
    it 're-encrypts the phone with the new key' do
      notification_phone = create(:notification_phone_configuration, phone: '+1 703-555-0102')
      old_encrypted_phone = notification_phone.encrypted_phone

      rotate_attribute_encryption_key
      Rake::Task['rotate:attribute_encryption_key'].execute

      # Once the old key leaves the queue, only the new key can read the phone
      allow(IdentityConfig.store).to receive(:attribute_encryption_key_queue).and_return([])
      notification_phone = NotificationPhoneConfiguration.find(notification_phone.id)
      expect(notification_phone.formatted_phone).to eq('+1 703-555-0102')
      expect(notification_phone.encrypted_phone).to_not eq(old_encrypted_phone)
    end
  end

  describe 'hmac_fingerprinter_key' do
    it 'runs successfully' do
      old_email = user.email_addresses.first.email
      old_email_fingerprint = user.email_addresses.first.email_fingerprint

      rotate_hmac_key

      Rake::Task['rotate:hmac_fingerprinter_key'].execute
      user.reload

      expect(user.email_addresses.first.email).to eq old_email
      expect(user.email_addresses.first.email_fingerprint).to_not eq(old_email_fingerprint)
      expect(EmailAddress.find_by(email_fingerprint: old_email_fingerprint)).to eq nil
      expect(
        EmailAddress.find_by(email_fingerprint: user.email_addresses.first.email_fingerprint).id,
      ).to eq user.email_addresses.first.id
    end
  end

  describe 'hmac_fingerprinter_key with phone number opt outs' do
    it 'fingerprints the opted out numbers with the new key' do
      opt_out = PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')

      rotate_hmac_key
      Rake::Task['rotate:hmac_fingerprinter_key'].execute

      # Once the old key leaves the queue, only the new fingerprint finds the number
      allow(IdentityConfig.store).to receive(:hmac_fingerprinter_key_queue).and_return([])
      expect(PhoneNumberOptOut.find_with_phone('+1 703-555-0100')).to eq(opt_out)
    end

    it 'keeps the newer row of a number that opted out again after the key changed' do
      PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')
      rotated = PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0101')
      rotate_hmac_key
      again = PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')

      expect { Rake::Task['rotate:hmac_fingerprinter_key'].execute }.to_not output.to_stdout

      allow(IdentityConfig.store).to receive(:hmac_fingerprinter_key_queue).and_return([])
      expect(PhoneNumberOptOut.find_with_phone('+1 703-555-0100')).to eq(again)
      expect(PhoneNumberOptOut.find_with_phone('+1 703-555-0101')).to eq(rotated)
    end

    it 'lets a number with an older row opt back in while the old key is still in the queue' do
      PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')
      rotate_hmac_key
      again = PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')

      Rake::Task['rotate:hmac_fingerprinter_key'].execute
      again.opt_in

      expect(PhoneNumberOptOut.find_with_phone('+1 703-555-0100')).to be_nil
    end

    it 'rotates the rest of the batch when a number is added while it runs' do
      added = PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')
      rotated = PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0101')
      rotate_hmac_key
      PhoneNumberOptOut.create_or_find_with_phone('+1 703-555-0100')
      # The row isn't there yet when the task looks
      allow(PhoneNumberOptOut).to receive(:exists?).and_return(false)

      expect { Rake::Task['rotate:hmac_fingerprinter_key'].execute }.to output(
        /\AError with phone number opt out id:#{added.id} (?!.*Error with)/m,
      ).to_stdout

      allow(IdentityConfig.store).to receive(:hmac_fingerprinter_key_queue).and_return([])
      expect(PhoneNumberOptOut.find_with_phone('+1 703-555-0101')).to eq(rotated)
    end
  end
end
