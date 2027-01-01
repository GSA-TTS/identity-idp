# frozen_string_literal: true

module HostedForms
  # What each sealed envelope is for. The app, the Partner Portal and an agency's own system work
  # out the same text, so an envelope opens only as the thing it was sealed as.
  # docs/hosted-forms.md is the contract.
  module Contexts
    CATEGORY = 'status'

    module_function

    # A person's answers, sealed to the agency.
    def answers(submission, device:)
      form = submission.hosted_form_version.reference
      to_agency(submission, "form/#{form[:id]}/#{form[:version]}/#{submission.uuid}", device:)
    end

    # What the person agreed to share from their Login.gov account, sealed to one of the agency's
    # keys by Login.gov.
    def identity(submission, kid:)
      SealedEnvelope.notice_context(
        agency: submission.issuer,
        recipient: submission.subject,
        category: CATEGORY,
        template: "form/#{submission.uuid}/identity",
        device: kid,
      )
    end

    # What the agency writes to the person, sealed to the phone that sent the answers.
    def message_to_person(submission, message_id)
      SealedEnvelope.notice_context(
        agency: submission.issuer,
        recipient: submission.subject,
        category: CATEGORY,
        template: "form/#{submission.uuid}/#{message_id}",
        device: submission.device,
      )
    end

    # What the person writes back, sealed to the agency.
    def message_to_agency(submission, message_id)
      to_agency(submission, "form/#{submission.uuid}/#{message_id}", device: submission.device)
    end

    def to_agency(submission, reply, device:)
      SealedEnvelope.reply_context(
        agency: submission.issuer, recipient: submission.subject, reply:, device:,
      )
    end
    private_class_method :to_agency
  end
end
