# frozen_string_literal: true

namespace :rotate do
  # benchmark: 100k updates in 00:28:35 with cost '800$8$1$'
  # e.g.
  #  bundle exec rake rotate:email_encryption_key
  #
  desc 'attribute encryption key'
  task attribute_encryption_key: :environment do
    num_users = User.count
    num_phone_opt_outs = PhoneNumberOptOut.count
    num_notification_phones = NotificationPhoneConfiguration.count
    progress = new_progress_bar('Users', num_users)
    progress_phone_number_opt_outs = new_progress_bar('PhoneNumberOptOuts', num_phone_opt_outs)
    progress_notification_phones = new_progress_bar(
      'NotificationPhoneConfigurations', num_notification_phones
    )

    User.find_in_batches.with_index do |users, _batch|
      User.transaction do
        users.each do |user|
          user.phone_configurations.each do |phone_configuration|
            rotator = KeyRotator::AttributeEncryption.new(phone_configuration)
            rotator.rotate
          end

          user.email_addresses.each do |email_address|
            rotator = KeyRotator::AttributeEncryption.new(email_address)
            rotator.rotate
          end

          user.auth_app_configurations.each do |auth_app_configuration|
            rotator = KeyRotator::AttributeEncryption.new(auth_app_configuration)
            rotator.rotate
          end
          progress&.increment
        rescue StandardError => err # Don't use user.email in output...
          Kernel.puts "Error with user id:#{user.id} #{err.message} #{err.backtrace}"
        end
      end
    end

    PhoneNumberOptOut.find_in_batches.with_index do |phone_number_opt_outs, _batch|
      PhoneNumberOptOut.transaction do
        phone_number_opt_outs.each do |phone_number_opt_out|
          rotator = KeyRotator::AttributeEncryption.new(phone_number_opt_out)
          rotator.rotate
          progress_phone_number_opt_outs&.increment
        rescue StandardError => err # Don't use the phone number in output...
          Kernel.puts "Error with phone number opt out id:#{phone_number_opt_out.id} " \
                      "#{err.message} #{err.backtrace}"
        end
      end
    end

    NotificationPhoneConfiguration.find_in_batches do |notification_phones|
      NotificationPhoneConfiguration.transaction do
        notification_phones.each do |notification_phone|
          rotator = KeyRotator::AttributeEncryption.new(notification_phone)
          rotator.rotate
          progress_notification_phones&.increment
        rescue StandardError => err # Don't use the phone number in output...
          Kernel.puts "Error with notification phone configuration id:#{notification_phone.id} " \
                      "#{err.message} #{err.backtrace}"
        end
      end
    end
  end

  desc 'hmac fingerprinter key'
  task hmac_fingerprinter_key: :environment do
    num_users = User.count
    num_phone_opt_outs = PhoneNumberOptOut.count
    progress = new_progress_bar('Users', num_users)
    progress_phone_number_opt_outs = new_progress_bar('PhoneNumberOptOuts', num_phone_opt_outs)

    User.find_in_batches.with_index do |users, _batch|
      User.transaction do
        users.each do |user|
          KeyRotator::HmacFingerprinter.new.rotate(user: user)
          progress&.increment
        rescue StandardError => err # Don't use user.email in output...
          Kernel.puts "Error with user id:#{user.id} #{err.message} #{err.backtrace}"
        end
      end
    end

    PhoneNumberOptOut.find_in_batches do |phone_number_opt_outs|
      PhoneNumberOptOut.transaction do
        phone_number_opt_outs.each do |phone_number_opt_out|
          next if phone_number_opt_out.phone.blank?
          fingerprint = Pii::Fingerprinter.fingerprint(phone_number_opt_out.formatted_phone)
          next if phone_number_opt_out.phone_fingerprint == fingerprint

          # A savepoint, so a number added in the meantime doesn't undo the rest of the batch
          PhoneNumberOptOut.transaction(requires_new: true) do
            if PhoneNumberOptOut.exists?(phone_fingerprint: fingerprint)
              # The number has a newer row. Left in place, this one would still be found with the
              # old key and block a person who opts back in.
              phone_number_opt_out.destroy!
            else
              # rubocop:disable Rails/SkipsModelValidations
              phone_number_opt_out.update_columns(phone_fingerprint: fingerprint)
              # rubocop:enable Rails/SkipsModelValidations
            end
          end
        rescue StandardError => err # Don't use the phone number in output...
          Kernel.puts "Error with phone number opt out id:#{phone_number_opt_out.id} " \
                      "#{err.message} #{err.backtrace}"
        ensure
          progress_phone_number_opt_outs&.increment
        end
      end
    end
  end

  def new_progress_bar(label, num)
    return if ENV['PROGRESS'] == 'no'
    ProgressBar.create(
      title: label,
      total: num,
      format: '%t: |%B| %j%% [%a / %e]',
    )
  end
end
