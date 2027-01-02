# frozen_string_literal: true

module Pii
  class ReEncryptor
    def initialize(user: nil, user_session: nil)
      @user = user
      @user_session = user_session
    end

    def perform
      profile.encrypt_recovery_pii(cacher.fetch(profile.id))
      profile.save!
      re_encrypt_other_pending_profile
    end

    private

    attr_reader :user, :user_session

    # The new key replaces the user's previous one, so a pending profile has to use it as well.
    def re_encrypt_other_pending_profile
      pending_profile = user.pending_profile
      return if pending_profile.blank? || pending_profile == profile

      pending_pii = cacher.fetch(pending_profile.id)
      return if pending_pii.blank?

      pending_profile.encrypt_recovery_pii(pending_pii, personal_key: profile.personal_key)
      pending_profile.save!
    end

    def cacher
      @cacher ||= Pii::Cacher.new(user, user_session)
    end

    def profile
      @profile ||= user.active_or_pending_profile
    end
  end
end
