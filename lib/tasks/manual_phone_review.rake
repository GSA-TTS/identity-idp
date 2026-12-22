# frozen_string_literal: true

namespace :manual_phone_review do
  find_user = lambda do
    if ENV['UUID'].blank?
      puts 'uuid must be provided'
      next
    end

    User.find_by(uuid: ENV['UUID']) || puts('No user found with that uuid')
  end

  format_expiration = lambda do |score|
    duration = IdentityConfig.store.idv_phone_confirmation_manual_review_validity_hours.hours.to_i
    Time.zone.at(score) + duration
  end

  desc 'Confirm manual phone review for a user'
  task add_user: :environment do
    # Implementation for adding user to manually reviewed phone set
    next unless (user = find_user.call)

    user_uuid = user.uuid
    manually_reviewed_phone_user_set = Idv::ManuallyReviewedPhoneUserSet.new
    manually_reviewed_phone_user_set.add_user!(user_uuid: user_uuid)
    score = manually_reviewed_phone_user_set.fetch_member_score(user_uuid: user_uuid)
    expiration = format_expiration.call(score)
    puts "User #{user_uuid} added to manually reviewed users. Expiration: #{expiration}"
  end

  desc 'Remove manual phone review for a user'
  task remove_user: :environment do
    # Implementation for removing user from manually reviewed phone set
    next unless (user = find_user.call)

    user_uuid = user.uuid
    manually_reviewed_phone_user_set = Idv::ManuallyReviewedPhoneUserSet.new
    manually_reviewed_phone_user_set.remove_user!(user_uuid: user_uuid)
    puts "User #{user_uuid} removed from manually reviewed users"
  end

  desc 'Total count of manually phone reviewed users'
  task users_count: :environment do
    # Implementation for listing all users in the manually reviewed phone set
    puts "There are #{Idv::ManuallyReviewedPhoneUserSet.new.count} manually reviewed users"
  end

  desc 'Check user manual phone review status'
  task user_status: :environment do
    # Implementation for checking if a user is in the manually reviewed phone set
    next unless (user = find_user.call)

    user_uuid = user.uuid
    manually_reviewed_phone_user_set = Idv::ManuallyReviewedPhoneUserSet.new

    if user.active_profile?
      profile = user.active_profile
      verified_at = profile.verified_at
      idv_level = profile.idv_level
      puts "User #{user.uuid} was verified at #{verified_at} with an IdV level of #{idv_level}."
    elsif (score = manually_reviewed_phone_user_set.fetch_member_score(user_uuid: user_uuid))
      puts "User #{user_uuid} found. Expiration: #{format_expiration.call(score)}"
    else
      puts "User #{user_uuid} was not manually reviewed"
    end
  end
end
