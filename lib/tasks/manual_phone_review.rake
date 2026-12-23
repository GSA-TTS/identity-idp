# frozen_string_literal: true

namespace :manual_phone_review do
  find_users = lambda do
    uuids = ENV['UUID'].to_s.split(',').map(&:strip).reject(&:blank?).uniq
    puts 'uuid must be provided' if uuids.empty?

    uuids.filter_map do |uuid|
      User.find_by(uuid: uuid) || puts('No user found with that uuid')
    end
  end

  format_expiration = lambda do |score|
    duration = IdentityConfig.store.idv_phone_confirmation_manual_review_validity_hours.hours.to_i
    Time.zone.at(score) + duration
  end

  desc 'Confirm manual phone review for one or more  users'
  task add_user: :environment do
    # Implementation for adding user to manually reviewed phone set
    manually_reviewed_phone_user_set = Idv::ManuallyReviewedPhoneUserSet.new

    find_users.call.each do |user|
      user_uuid = user.uuid
      manually_reviewed_phone_user_set.add_user!(user_uuid: user_uuid)
      score = manually_reviewed_phone_user_set.fetch_member_score(user_uuid: user_uuid)
      expiration = format_expiration.call(score)
      puts "User #{user_uuid} added to manually reviewed users. Expiration: #{expiration}"
    end
  end

  desc 'Remove manual phone review for one or more users'
  task remove_user: :environment do
    # Implementation for removing user from manually reviewed phone set
    manually_reviewed_phone_user_set = Idv::ManuallyReviewedPhoneUserSet.new

    find_users.call.each do |user|
      user_uuid = user.uuid
      manually_reviewed_phone_user_set.remove_user!(user_uuid: user_uuid)
      puts "User #{user_uuid} removed from manually reviewed users"
    end
  end

  desc 'Total count of manually phone reviewed users'
  task users_count: :environment do
    # Implementation for listing all users in the manually reviewed phone set
    puts "There are #{Idv::ManuallyReviewedPhoneUserSet.new.count} manually reviewed users"
  end

  desc 'Check manual phone review status for one or more users'
  task user_status: :environment do
    # Implementation for checking if a user is in the manually reviewed phone set
    manually_reviewed_phone_user_set = Idv::ManuallyReviewedPhoneUserSet.new

    find_users.call.each do |user|
      user_uuid = user.uuid

      if user.active_profile?
        profile = user.active_profile
        verified_at = profile.verified_at
        idv_level = profile.idv_level
        puts "User #{user_uuid} was verified at #{verified_at} with an IdV level of #{idv_level}."
      elsif (score = manually_reviewed_phone_user_set.fetch_member_score(user_uuid: user_uuid))
        puts "User #{user_uuid} found. Expiration: #{format_expiration.call(score)}"
      else
        puts "User #{user_uuid} was not manually reviewed"
      end
    end
  end
end
