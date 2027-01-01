# frozen_string_literal: true

module SiteKeys
  # Another session changed the stored site key while this session was rewrapping it.
  class ConcurrentChangeError < StandardError
  end
end
