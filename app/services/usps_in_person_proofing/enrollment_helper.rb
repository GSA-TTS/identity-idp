# frozen_string_literal: true

module UspsInPersonProofing
  class EnrollmentHelper
    class << self
      # Creates a USPS enrollment using the USPS API. This also updates the user's
      # InPersonEnrollment to be pending.
      #
      # @param [User] user The user to create a USPS enrollment for
      # @param [Pii::UspsApplicant] applicant_pii The data used for creating the usps applicant.
      # @param [Boolean] is_enhanced_ipp Whether the enrollment is an EIPP enrollment.
      # @param [Boolean] opt_in Whether the user opted in to IPP.
      def schedule_in_person_enrollment(user:, applicant_pii:, is_enhanced_ipp:, opt_in: nil)
        enrollment = user.establishing_in_person_enrollment
        return unless enrollment

        enrollment_code = create_usps_enrollment(enrollment, applicant_pii, is_enhanced_ipp)
        return unless enrollment_code

        # update the enrollment to status pending
        enrollment.enrollment_code = enrollment_code
        enrollment.current_address_matches_id = applicant_pii.current_address_same_as_id
        enrollment.status = :pending
        enrollment.enrollment_established_at = Time.zone.now
        enrollment.save!

        analytics(user: user).usps_ippaas_enrollment_created(
          enrollment_code: enrollment.enrollment_code,
          enrollment_id: enrollment.id,
          second_address_line_present: applicant_pii.address_line2_present?,
          service_provider: enrollment.service_provider&.issuer,
          opted_in_to_in_person_proofing: opt_in,
          tmx_status: enrollment.profile&.tmx_status,
          enhanced_ipp: enrollment.enhanced_ipp?,
        )

        send_ready_to_verify_email(user, enrollment)
      end

      def cancel_stale_establishing_enrollments_for_user(user)
        user
          .in_person_enrollments
          .where(status: :establishing)
          .find_each(&:cancelled!)
      end

      # Cancel a user's associated establishing, pending, and in_fraud_review in-person enrollments.
      #
      # @param user [User] The user model
      def cancel_establishing_and_in_progress_enrollments(user)
        user
          .in_person_enrollments
          .where(status:
            [InPersonEnrollment::STATUS_ESTABLISHING] +
            InPersonEnrollment::IN_PROGRESS_ENROLLMENT_STATUSES.to_a)
          .find_each(&:cancel)
      end

      def usps_proofer
        if IdentityConfig.store.usps_mock_fallback
          UspsInPersonProofing::Mock::Proofer.new
        else
          UspsInPersonProofing::Proofer.new
        end
      end

      def localized_location(location)
        {
          address: location.address,
          city: location.city,
          distance: location.distance,
          name: location.name,
          saturday_hours: EnrollmentHelper.localized_hours(location.saturday_hours),
          state: location.state,
          sunday_hours: EnrollmentHelper.localized_hours(location.sunday_hours),
          weekday_hours: EnrollmentHelper.localized_hours(location.weekday_hours),
          zip_code_4: location.zip_code_4,
          zip_code_5: location.zip_code_5,
        }
      end

      def localized_hours(hours)
        return nil if hours.nil?
        return I18n.t('in_person_proofing.body.barcode.retail_hours_closed') if closed_hours?(hours)

        times = parse_hours(hours)
        return hours if times.nil?

        times.map { |time| time.strftime(I18n.t('time.formats.event_time')) }.join(' – ') # Endash
      end

      # Hours as USPS sends them ("9:00 AM - 5:00 PM", "Closed"). The browser sends back the hours
      # that the location search showed, which are in the language of the search, for example
      # "9 h 00 AM – 5 h 00 PM" or "Fermé". Hours that can't be read are returned unchanged.
      def usps_hours(hours)
        return hours unless hours.is_a?(String)
        return 'Closed' if closed_hours?(hours)

        times = parse_hours(hours)
        return hours if times.nil?

        times.map { |time| time.strftime('%-l:%M %p') }.join(' - ') # Hyphen
      end

      private

      def handle_bad_request_error(err, enrollment)
        body = err.response_body
        message = (body['responseMessage'] if body.is_a?(Hash)) || err.message

        handle_duplicate_unique_id_error(message, enrollment)

        raise Exception::RequestEnrollException.new(message, err, enrollment.id)
      end

      def handle_duplicate_unique_id_error(message, enrollment)
        return unless message.include?('uniqueID has already been used')

        enrollment.regenerate_unique_id!
      end

      def handle_standard_error(err, enrollment)
        raise Exception::RequestEnrollException.new(err.message, err, enrollment.id)
      end

      def analytics(user: AnonymousUser.new)
        Analytics.new(user: user, request: nil, session: {}, sp: nil)
      end

      def create_usps_enrollment(enrollment, applicant_pii, is_enhanced_ipp)
        applicant = create_enrollment_applicant(applicant_pii, enrollment)
        response = usps_proofer.request_enroll(applicant, is_enhanced_ipp)

        response.enrollment_code
      rescue Faraday::BadRequestError => err
        handle_bad_request_error(err, enrollment)
      rescue StandardError => err
        handle_standard_error(err, enrollment)
      end

      def create_enrollment_applicant(applicant, enrollment)
        UspsInPersonProofing::Applicant.from_usps_applicant_and_enrollment(applicant, enrollment)
      end

      def send_ready_to_verify_email(user, enrollment)
        user.confirmed_email_addresses.each do |email_address|
          UserMailer
            .with(user: user, email_address: email_address)
            .in_person_ready_to_verify(enrollment:)
            .deliver_now_or_later
        end
      end

      def closed_hours?(hours)
        hours == 'Closed' || I18n.available_locales.any? do |locale|
          hours == I18n.t('in_person_proofing.body.barcode.retail_hours_closed', locale:)
        end
      end

      # Returns the opening and closing times, or nil if the hours can't be read
      def parse_hours(hours)
        times = hours.split(/ [-–] /).map { |time| parse_hours_time(time) } # Hyphen or endash
        times if times.length == 2 && times.none?(&:nil?)
      end

      # Reads "9:00 AM", "9 AM", "17:00", and the times of time.formats.event_time in each locale
      # ("9 h 00 AM", and "9:00 p. m." or "9:00 下午" with the translated time.am and time.pm)
      def parse_hours_time(time)
        match = /\A(\d{1,2})(?:\s*(?::|h)\s*(\d{2}))?\s*(.*)\z/.match(time.strip)
        return nil if match.nil?

        hour = match[1].to_i
        minute = match[2].to_i
        period = hours_period(match[3])
        return nil if period == :unknown || minute > 59

        if period
          return nil unless (1..12).cover?(hour)
          hour = (hour % 12) + (period == :pm ? 12 : 0)
        elsif hour > 23
          return nil
        end

        Time.utc(2000, 1, 1, hour, minute)
      end

      def hours_period(text)
        return nil if text.empty?

        normalize = ->(value) { value.downcase.gsub(/[[:space:].]/, '') }
        text = normalize.call(text)
        [:am, :pm].find do |period|
          text == period.to_s || I18n.available_locales.any? do |locale|
            text == normalize.call(I18n.t("time.#{period}", locale:))
          end
        end || :unknown
      end
    end
  end
end
