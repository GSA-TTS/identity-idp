# frozen_string_literal: true

module Api
  module HostedForms
    module Agency
      # What people sent an agency. The list says only that something was sent, and when. Picking
      # one up gives the sealed answers with Login.gov's statement, and confirming that the agency
      # has them deletes them here.
      class SubmissionsController < ApplicationController
        include HostedFormsAgencyConcern

        PAGE_SIZE = 100

        def index
          page = filtered.includes(hosted_form_version: :hosted_form)
            .order(:submitted_at, :id).limit(PAGE_SIZE + 1).to_a
          more = page.size > PAGE_SIZE
          page = page.first(PAGE_SIZE)
          waiting = HostedFormMessage.from_person.waiting
            .where(hosted_form_submission_id: page.map(&:id))
            .group(:hosted_form_submission_id).count

          render json: {
            submissions: page.map do |submission|
              summary(submission).merge(messages_waiting: waiting.fetch(submission.id, 0))
            end,
            next: (page.last.uuid if more),
          }
        end

        def show
          submission = find_submission(params[:id])
          return if submission.nil?
          return render_error(submission.status, :gone) if submission.envelopes.nil?

          first_time = submission.picked_up_at.nil?
          submission.update!(picked_up_at: Time.zone.now) if first_time
          analytics.hosted_form_picked_up(
            via:, first_time:, **submission_analytics(submission),
          )
          render json: {
            **summary(submission),
            subject: submission.subject,
            keys: submission.agency_keys,
            statement: submission.statement,
            envelopes: submission.envelopes,
            device_jwk: submission.device_jwk,
            identity_envelopes: submission.identity_envelopes,
            identity_signing_jwk: submission.identity_signing_jwk,
          }.compact
        end

        # Deleting can't be undone, so it has to follow a pickup.
        def acknowledge
          submission = find_submission(params[:id])
          return if submission.nil?

          submission.with_lock do
            if submission.status == HostedFormSubmission::SUBMITTED
              return render_error('not_picked_up', :conflict) if submission.picked_up_at.nil?

              submission.acknowledge!
              analytics.hosted_form_acknowledged(via:, **submission_analytics(submission))
            elsif submission.status == HostedFormSubmission::EXPIRED
              return render_error('expired', :gone)
            end
          end
          render json: summary(submission)
        end

        private

        def filtered
          submissions = agency.submissions
          submissions = submissions.where(status: params[:status].to_s) if params[:status].present?
          if params[:form].present?
            submissions = submissions.where(
              hosted_form_version: HostedFormVersion.joins(:hosted_form).where(
                hosted_forms: { uuid: params[:form].to_s, issuer: agency.issuer },
              ),
            )
          end
          last = agency.submissions.find_by(uuid: params[:after].to_s) if params[:after].present?
          return submissions if last.nil?

          submissions.where(
            '(submitted_at, hosted_form_submissions.id) > (?, ?)',
            last.submitted_at, last.id
          )
        end

        def summary(submission)
          {
            id: submission.uuid,
            form: submission.hosted_form_version.reference
              .merge(name: submission.hosted_form_version.name),
            status: submission.status,
            sealed_to: submission.key_ids,
            byte_size: submission.byte_size,
            submitted_at: submission.submitted_at.iso8601,
            picked_up_at: submission.picked_up_at&.iso8601,
            acknowledged_at: submission.acknowledged_at&.iso8601,
            expires_at: submission.expires_at.iso8601,
            expired_at: submission.expired_at&.iso8601,
          }.compact
        end
      end
    end
  end
end
