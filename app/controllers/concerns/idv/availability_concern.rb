# frozen_string_literal: true

module Idv
  module AvailabilityConcern
    extend ActiveSupport::Concern

    include TestAccountConcern

    included do
      before_action :redirect_if_idv_unavailable
      before_action :refuse_test_account_in_idv
    end

    def redirect_if_idv_unavailable
      return if FeatureManagement.idv_available?

      redirect_to idv_unavailable_url
    end

    # A test account's person is made up, and must never be sent to a proofing vendor.
    def refuse_test_account_in_idv
      refuse_test_account(:identity_verification) if current_test_account
    end
  end
end
