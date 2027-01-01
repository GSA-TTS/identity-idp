# frozen_string_literal: true

# An account made from an ID checked in the native app starts with no email address
# (Idv::AccountFromDigitalIdConcern). An agency is given one with every sign-in, so the person adds
# and confirms one before they go on to an agency. Every other account already has one.
module EmailAddressRequiredConcern
  extend ActiveSupport::Concern

  private

  def confirm_email_address_added
    return if current_user.confirmed?
    redirect_to add_email_url
  end
end
