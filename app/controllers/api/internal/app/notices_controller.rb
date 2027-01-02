# frozen_string_literal: true

module Api
  module Internal
    module App
      # Account activity, for the list the native app opens from an alert
      class NoticesController < BaseController
        def index
          list = notices.list
          unread = notices.unread_count
          analytics.app_notices_visited(notice_count: list.length, unread_count: unread)

          render json: { notices: list.map(&:to_h), unread: }
        end

        def seen
          notices.mark_seen

          render json: { unread: 0 }
        end

        private

        def notices
          @notices ||= AppNotices.new(current_user)
        end
      end
    end
  end
end
