# frozen_string_literal: true

# Lets go of what Login.gov was only ever holding for someone else. The agency chose how long its
# form's answers may wait. Once that has passed the sealed answers are deleted, and what is left is
# a record that they expired, which the agency sees in its list and the person sees in theirs.
#
# It runs whether or not the feature is on, so turning Forms off never leaves anything behind.
class ExpireHostedFormSubmissionsJob < ApplicationJob
  queue_as :low

  def perform(now)
    started_count = never_sent(now).in_batches.delete_all
    expired_count = expire_submissions(now)
    message_count = expire_messages(now)
    deleted_count = delete_old_records(now)

    analytics.hosted_form_submissions_expired(
      started_count:, expired_count:, message_count:, deleted_count:,
    )
  end

  private

  def never_sent(now)
    HostedFormSubmission.where(status: HostedFormSubmission::STARTED, expires_at: ..now)
  end

  # One at a time and under a lock, so an agency confirming at the same moment isn't told both.
  def expire_submissions(now)
    due = HostedFormSubmission.where(status: HostedFormSubmission::SUBMITTED, expires_at: ..now)
    due.find_each.count do |submission|
      submission.with_lock do
        submission.expire! if submission.status == HostedFormSubmission::SUBMITTED
      end
    end
  end

  # Messages nobody collected, and the copies of its own words that an agency never said it saved.
  def expire_messages(now)
    due = HostedFormMessage.where(expires_at: ..now)
    due.where.not(copies: nil).find_each(&:drop_copies!)
    due.waiting.find_each.count do |message|
      message.with_lock { message.expire! if message.waiting? }
    end
  end

  # Who sent what, and when, isn't kept for ever either.
  def delete_old_records(now)
    cutoff = now - IdentityConfig.store.hosted_forms_record_days.days
    HostedFormSubmission
      .where(status: [HostedFormSubmission::ACKNOWLEDGED, HostedFormSubmission::EXPIRED])
      .where(submitted_at: ..cutoff)
      .find_each.count(&:destroy!)
  end

  def analytics
    Analytics.new(user: AnonymousUser.new, request: nil, session: {}, sp: nil)
  end
end
