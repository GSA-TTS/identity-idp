# frozen_string_literal: true

module AppPush
  # One alert in the shape the app reads, version 1. Apart from the body, all it tells Apple, Google
  # and the lock screen is which kind it is.
  class Message
    VERSION = 1
    TITLE = 'Login'
    # The app makes these channels, so a person can silence one in Android's settings.
    ANDROID_CHANNELS = {
      'sign_in' => 'security',
      'account_change' => 'account',
      'sign_in_approval' => 'security',
    }.freeze

    attr_reader :kind, :id, :badge, :body, :expires_at

    # i18n-tasks-use t('app_push.account_change')
    # i18n-tasks-use t('app_push.sign_in')
    # i18n-tasks-use t('app_push.sign_in_approval')
    def self.fixed_line(kind)
      I18n.t("app_push.#{kind}")
    end

    def initialize(kind:, id:, badge:, body:, expires_at:)
      @kind = kind
      @id = id
      @badge = badge
      @body = body
      @expires_at = expires_at
    end

    def apns
      {
        aps: {
          alert: { title: TITLE, body: },
          sound: 'default',
          badge:,
          'thread-id': kind,
          'interruption-level': 'active',
        }.compact,
        login:,
      }
    end

    def fcm
      {
        message: {
          notification: { title: TITLE, body: },
          data: { login: login.to_json },
          android: {
            ttl: "#{seconds_left}s",
            collapse_key: id,
            priority: 'HIGH',
            notification: {
              channel_id: ANDROID_CHANNELS.fetch(kind),
              notification_count: badge,
            }.compact,
          },
        },
      }
    end

    def seconds_left
      (expires_at - Time.zone.now).ceil
    end

    private

    def login
      { v: VERSION, kind:, id: }
    end
  end
end
