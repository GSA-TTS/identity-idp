# frozen_string_literal: true

# Account activity as the native app lists it: the account's own events that are a sign-in or a
# change to the account. The website's account history shows the same events.
class AppNotices
  MAX_LISTED = 50

  # Left out are the steps on the way to one of these, such as a password accepted before the
  # second factor, and a failed second factor.
  EVENT_TYPES = {
    'sign_in' => %w[sign_in_after_2fa],
    'account_change' => %w[
      account_verified
      authenticator_disabled
      authenticator_enabled
      backup_codes_added
      backup_codes_removed
      email_changed
      email_deleted
      new_personal_key
      password_changed
      password_invalidated
      phone_added
      phone_changed
      phone_removed
      piv_cac_disabled
      piv_cac_enabled
      sp_user_consent_granted
      sp_user_consent_revoked
      webauthn_key_added
      webauthn_key_removed
      webauthn_platform_added
      webauthn_platform_removed
    ],
  }.freeze

  Notice = Data.define(:id, :kind, :at, :text)

  attr_reader :user

  def initialize(user)
    @user = user
  end

  # @return [Array<Notice>] newest first
  def list
    events.order(created_at: :desc, id: :desc).limit(MAX_LISTED).map do |event|
      Notice.new(
        id: id_for(event),
        kind: kind_of(event),
        at: event.created_at.utc.iso8601,
        text: event.decorate.event_type,
      )
    end
  end

  # How many came after the person last opened the list on any phone. The count is for the app's
  # icon, so with no phone to show it on there is nothing to count.
  def unread_count
    seen_at = user.app_push_devices.map { |phone| phone.notices_seen_at || phone.created_at }.min
    return 0 if seen_at.nil?
    events.where('created_at > ?', seen_at).limit(MAX_LISTED).count
  end

  def mark_seen
    # Not touching updated_at, which says when the phone last registered
    # rubocop:disable Rails/SkipsModelValidations
    user.app_push_devices.update_all(notices_seen_at: Time.zone.now)
    # rubocop:enable Rails/SkipsModelValidations
  end

  # Alerts the account's phones to an event that was just made, if it is one the app lists.
  def alert(event)
    kind = kind_of(event)
    return if kind.nil? || !IdentityConfig.store.native_app_push_enabled

    AppPush.notify(
      user:,
      kind:,
      id: id_for(event),
      badge: unread_count,
      # Someone signing in on their phone knows it. A change is worth saying everywhere.
      except_device: (event.device if kind == 'sign_in'),
    ) { event.decorate.event_type }
  end

  private

  def events
    user.events.where(event_type: EVENT_TYPES.values.flatten)
  end

  def kind_of(event)
    EVENT_TYPES.find { |_kind, event_types| event_types.include?(event.event_type) }&.first
  end

  # The same each time, so that a tap on an alert finds its line. It tells Apple and Google nothing.
  def id_for(event)
    Pii::Fingerprinter.fingerprint("app-notice-#{event.id}")
  end
end
