# frozen_string_literal: true

module Api
  module HostedForms
    # A person's side of a form: start it, send the sealed answers, and see what they have sent.
    #
    # Starting is where Login.gov does its part. The person is signed in, has verified their
    # identity if the form needs it, and has agreed to exactly what the form shares. A refusal says
    # what is missing and, when there is a page for it, where to go.
    class SubmissionsController < ApplicationController
      include HostedFormsPersonConcern
      include RememberDeviceConcern
      include VerifyProfileConcern

      SUBMIT_STATUSES = { too_large: :content_too_large, keys_changed: :conflict }.freeze

      def index
        submissions = current_user.hosted_form_submissions.sent
          .includes(hosted_form_version: :hosted_form).order(submitted_at: :desc)
        waiting = HostedFormMessage.from_agency.waiting
          .where(hosted_form_submission_id: submissions.map(&:id))
          .group(:hosted_form_submission_id).count

        render json: {
          submissions: submissions.map do |submission|
            submission_body(submission).merge(messages_waiting: waiting.fetch(submission.id, 0))
          end,
        }
      end

      def create
        refusal = refusal_to_start
        track_start(success: refusal.nil?, error: refusal&.dig(:error))
        return render_error(refusal[:error], refusal[:status], **refusal[:details]) if refusal

        submission = ::HostedForms::StartSubmission.new(
          version:,
          agency:,
          user: current_user,
          shared_attributes: version.prefill,
          attributes: shared_attributes.slice(version.prefill),
        ).call
        render json: {
          id: submission.uuid,
          issuer: submission.issuer,
          subject: submission.subject,
          form: version.reference,
          keys: submission.agency_keys,
          prefill: shared_attributes.slice(
            version.prefill - [::HostedForms::SharedAttributes::SOCIAL_SECURITY_NUMBER],
          ),
          expires_at: submission.expires_at.iso8601,
        }, status: :created
      end

      def update
        submission = find_submission(params[:id])
        return if submission.nil?

        submission.with_lock do
          if submission.status == HostedFormSubmission::STARTED
            send_answers(submission)
          elsif sent_already?(submission)
            render json: submission_body(submission)
          else
            render_error('already_sent', :conflict)
          end
        end
      end

      private

      def send_answers(submission)
        reason = reason_to_start_again(submission)
        return refuse_answers(submission, reason, :conflict) if reason

        form = HostedFormAnswersForm.new(
          submission:,
          device: params.permit(device: {})[:device].to_h,
          envelopes: envelopes_param,
        )
        result = form.submit
        if !result.success?
          return refuse_answers(
            submission, form.error, SUBMIT_STATUSES.fetch(form.error, :unprocessable_content)
          )
        end

        analytics.hosted_form_submitted(
          success: true, **result.extra, **submission_analytics(submission),
        )
        render json: submission_body(submission)
      end

      def refuse_answers(submission, error, status)
        analytics.hosted_form_submitted(
          success: false, error: error.to_s, **submission_analytics(submission),
        )
        render_error(error, status)
      end

      # Answers are only good for what the person was told when they started. If that has changed
      # since, they start again, and their device still has what they filled in. Starting is also
      # where someone who may no longer use this finds out why.
      def reason_to_start_again(submission)
        version = submission.hosted_form_version
        agency = ::HostedForms::Agency.find(submission.issuer)

        if submission.expires_at.past? || current_user.suspended? || banned?(submission.issuer)
          'start_expired'
        elsif version.hosted_form.retired? || !agency&.publishes? then 'retired'
        elsif submission.agency_keys != agency.keys then 'keys_changed'
        elsif version.verified_identity_required? && !same_verification?(submission)
          'identity_changed'
        end
      end

      def same_verification?(submission)
        current_user.active_profile&.verified_at == submission.verified_at
      end

      # A device that didn't hear back sends the same thing again, and gets the same answer.
      def sent_already?(submission)
        envelopes = submission.envelopes
        envelopes.present? && envelopes == envelopes_param
      end

      # @return [Hash, nil] the error, its status and anything that helps the person fix it
      def refusal_to_start
        if current_user.suspended?
          refusal('account_suspended', url: user_please_call_url)
        elsif agency.nil? || banned?(form.issuer)
          refusal('not_found', :not_found)
        elsif version.nil?
          refusal('retired', :gone)
        elsif params[:version] != version.number
          refusal('version_changed', :conflict, version: version.number)
        else
          refusal_for_sign_in || refusal_for_identity || refusal_for_consent || refusal_for_limits
        end
      end

      # A form can ask everyone to prove again that it is them, whatever they signed in to before.
      def refusal_for_sign_in
        if version.sign_in_again && !auth_methods_session.recently_authenticated_2fa?
          refusal('sign_in_again')
        elsif version.verified_identity_required? && remembered_device_too_old?
          refusal('second_factor_needed', url: user_two_factor_authentication_url)
        end
      end

      def refusal_for_identity
        return if !version.verified_identity_required?

        if !current_user.identity_verified?
          refusal('identity_verification_needed', url: identity_verification_url)
        elsif verified_attributes_requested? && pii.nil?
          refusal('password_needed', url: capture_password_url)
        end
      end

      # The list has to be the one the person saw. If the form asks for something else by now, they
      # haven't agreed to it.
      def refusal_for_consent
        return if agreed_to&.sort == version.prefill.sort

        refusal('consent_needed', :unprocessable_content, prefill: version.prefill)
      end

      # @return [Array<String>, nil]
      def agreed_to
        consent = params[:consent]
        consent if consent.is_a?(Array) && consent.all?(String)
      end

      def refusal_for_limits
        if rate_limiter.limited? || form_over_limit? || agency_over_limit?
          return refusal('rate_limited', :too_many_requests)
        end

        rate_limiter.increment!
        nil
      end

      def refusal(error, status = :forbidden, **details)
        { error:, status:, details: }
      end

      def form_over_limit?
        over_limit?(
          "form:#{form.uuid}",
          max_requests: IdentityConfig.store.hosted_forms_submissions_per_form_per_minute,
        )
      end

      def agency_over_limit?
        over_limit?(
          "agency:#{form.issuer}",
          max_requests: IdentityConfig.store.hosted_forms_submissions_per_agency_per_minute,
        )
      end

      def rate_limiter
        @rate_limiter ||= RateLimiter.new(
          user: current_user, rate_limit_type: :hosted_form_submission,
        )
      end

      # Verified information needs the stronger sign-in, as it does for an agency that asks for it
      # at sign-in. A device that was remembered longer ago than that isn't enough.
      def remembered_device_too_old?
        expired_for_interval?(
          current_user, IdentityConfig.store.remember_device_expiration_minutes_aal_2.minutes
        )
      end

      def identity_verification_url
        if current_user.password_reset_profile.present? &&
           !pending_profile_newer_than_password_reset_profile?
          reactivate_account_url
        elsif user_has_pending_profile?
          url_for_pending_profile_reason
        else
          idv_url
        end
      end

      def verified_attributes_requested?
        (version.prefill & ::HostedForms::SharedAttributes::VERIFIED).any?
      end

      def banned?(issuer)
        BannedUserResolver.new(current_user).banned_for_sp?(issuer:)
      end

      def form
        @form ||= HostedForm.find_by(uuid: params[:form_id].to_s)
      end

      def version
        @version ||= form&.open_version
      end

      def agency
        return @agency if defined?(@agency)

        agency = ::HostedForms::Agency.find(form.issuer) if form
        @agency = (agency if agency&.publishes?)
      end

      def shared_attributes
        @shared_attributes ||= ::HostedForms::SharedAttributes.new(user: current_user, pii:)
      end

      def pii
        return @pii if defined?(@pii)

        profile = current_user.active_profile
        @pii = (Pii::Cacher.new(current_user, user_session).fetch(profile.id) if profile)
      end

      def track_start(success:, error:)
        analytics.hosted_form_started(
          success:,
          error:,
          issuer: form&.issuer,
          form_id: params[:form_id].to_s,
          form_version: version&.number,
        )
      end

      # Someone's forms mostly go to the same few agencies.
      def agency_name(issuer)
        @agency_names ||= Hash.new do |names, key|
          names[key] = ::HostedForms::Agency.find(key)&.name
        end
        @agency_names[issuer]
      end

      def submission_body(submission)
        version = submission.hosted_form_version
        {
          id: submission.uuid,
          form: version.reference.merge(name: version.name),
          agency: agency_name(submission.issuer),
          status: submission.status,
          submitted_at: submission.submitted_at.iso8601,
          expires_at: submission.expires_at.iso8601,
          acknowledged_at: submission.acknowledged_at&.iso8601,
          device: submission.device,
          statement: submission.statement,
        }.compact
      end
    end
  end
end
