# frozen_string_literal: true

# State for the current request. Rails clears it after each request and job.
class Current < ActiveSupport::CurrentAttributes
  # Set by ApplicationController. The service provider that can decide the UI may only be known
  # partway through a request, so this is a callable that is not called until an email is sent.
  attribute :nds_layout_check

  # Whether the current request is using the NDS UI. False outside of a request.
  def nds_layout?
    !!nds_layout_check&.call
  end
end
