# frozen_string_literal: true

module JobHelpers
  # Runs a job again later if RiskOS was unavailable or limited our requests. Only for jobs that are
  # safe to repeat.
  module RiskosRetryHelper
    MAX_RETRIES = 3
    MAX_RETRY_WAIT_IN_SECONDS = 60

    # @param [Exception, nil] err
    # @return [Boolean] whether the job will run again
    def retry_riskos_later(err)
      return false if executions > MAX_RETRIES || !riskos_retryable?(err)

      retry_job(wait: riskos_retry_wait(err), error: err)
      true
    end

    private

    def riskos_retryable?(err)
      case err
      when Proofing::TimeoutError then true
      when Proofing::Socure::Riskos::RequestError then err.retryable?
      else false
      end
    end

    # Waits as long as RiskOS asks, up to the maximum, or about 5, 15 and 45 seconds. The random
    # part keeps jobs that failed together from all running again at once.
    def riskos_retry_wait(err)
      requested = err.retry_after if err.is_a?(Proofing::Socure::Riskos::RequestError)
      wait = requested || 5 * 3.pow([executions - 1, 0].max)
      [wait, MAX_RETRY_WAIT_IN_SECONDS].min * (1 + (rand * 0.5))
    end
  end
end
