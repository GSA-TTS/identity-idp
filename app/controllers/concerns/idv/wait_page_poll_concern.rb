# frozen_string_literal: true

module Idv
  # Wait pages (shared/wait and the Socure wait page) poll in the background with JavaScript
  # instead of reloading with a meta refresh (WCAG 2.2.1, failure technique F41). The script
  # re-requests the wait page URL with this header. While the result is still pending, the
  # controller renders the wait page exactly as it did for a refresh. Once it is not pending, the
  # controller answers the poll with { ready: true } without processing anything, and the script
  # reloads the page so the real request does the work, as the old meta refresh did.
  module WaitPagePollConcern
    WAIT_PAGE_POLL_HEADER = 'X-Wait-Page-Poll'

    def wait_page_poll_request?
      request.headers[WAIT_PAGE_POLL_HEADER] == '1'
    end

    def render_wait_page_poll_ready
      render json: { ready: true }
    end
  end
end
