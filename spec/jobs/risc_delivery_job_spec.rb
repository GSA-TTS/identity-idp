require 'rails_helper'

RSpec.describe RiscDeliveryJob do
  include ActiveJob::TestHelper
  around do |ex|
    REDIS_THROTTLE_POOL.with { |client| client.flushdb }
    ex.run
    REDIS_THROTTLE_POOL.with { |client| client.flushdb }
  end

  describe '#perform' do
    let(:event_type) { PushNotification::PasswordResetEvent::EVENT_TYPE }
    let(:issuer) { 'issuer1' }
    let(:job) { RiscDeliveryJob.new }
    let(:job_analytics) { FakeAnalytics.new }
    let(:jwt) { JWT.encode({ foo: 'bar', exp: 12.hours.from_now.to_i }, 'a') }
    let(:now) { 5.hours.ago }
    let(:push_notification_url) { 'https://push.example.gov' }

    let(:risc_event_payload) do
      {
        client_id: issuer,
        event_type: event_type,
        success: false,
        attempts: 1,
      }
    end

    subject(:perform) do
      job.perform(
        push_notification_url: push_notification_url,
        jwt: jwt,
        event_type: event_type,
        issuer: issuer,
        now: now,
      )
    end

    before do
      allow(job).to receive(:analytics).and_return(job_analytics)
      ActiveJob::Base.queue_adapter = :test
    end

    it 'POSTs the jwt to the given URL' do
      req = stub_request(:post, push_notification_url)
        .with(
          body: jwt,
          headers: {
            'Content-Type' => 'application/secevent+jwt',
            'Accept' => 'application/json',
          },
        )

      perform

      expect(req).to have_been_requested
      expect(job_analytics).to have_logged_event(
        :risc_security_event_pushed,
        risc_event_payload.merge(
          success: true,
          status: 200,
        ),
      )
    end

    context 'when the job fails due to a Faraday::SSLError' do
      before do
        stub_request(:post, push_notification_url).to_raise(Faraday::SSLError)
        allow_any_instance_of(described_class).to receive(:analytics).and_return(job_analytics)
      end

      context 'when the job fails for the 1st time' do
        it 'raises and retries via ActiveJob' do
          expect { perform }.to raise_error(RiscDeliveryJob::DeliveryError)

          expect(job_analytics).not_to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              error: 'Exception from WebMock',
            ),
          )
        end
      end

      context 'when the job fails past the configured retry attempts' do
        it 'logs an event' do
          perform_enqueued_jobs do
            RiscDeliveryJob.perform_later(
              push_notification_url: push_notification_url,
              jwt: jwt,
              event_type: event_type,
              issuer: issuer,
            )
          end

          expect(a_request(:post, push_notification_url)).to have_been_made.times(11)
          expect(job_analytics).to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              attempts: 11,
              error: 'Exception from WebMock',
            ),
          )
        end
      end
    end

    context 'when the job fails due to a Faraday::ConnectionFailed' do
      before do
        stub_request(:post, push_notification_url).to_raise(Faraday::ConnectionFailed)
        allow_any_instance_of(described_class).to receive(:analytics).and_return(job_analytics)
      end

      context 'when the job fails for the 1st time' do
        it 'raises and retries via ActiveJob' do
          expect { perform }.to raise_error(RiscDeliveryJob::DeliveryError)

          expect(job_analytics).not_to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              error: 'Exception from WebMock',
            ),
          )
        end
      end

      context 'when the job fails past the configured retry attempts' do
        it 'logs an event' do
          perform_enqueued_jobs do
            RiscDeliveryJob.perform_later(
              push_notification_url: push_notification_url,
              jwt: jwt,
              event_type: event_type,
              issuer: issuer,
            )
          end

          expect(a_request(:post, push_notification_url)).to have_been_made.times(11)
          expect(job_analytics).to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              attempts: 11,
              error: 'Exception from WebMock',
            ),
          )
        end
      end
    end

    context 'when the job fails due to an Errno::ECONNREFUSED error' do
      before do
        allow_any_instance_of(described_class).to receive(:analytics).and_return(job_analytics)
        # stub_request().to_raise wraps this in Faraday::ConnectionFailed, but
        # in actual usage, the original error is unwrapped
        @connection = instance_double(Faraday::Connection)
        allow(@connection).to receive(:post).and_raise(Errno::ECONNREFUSED)
        allow(Faraday).to receive(:new).and_return(@connection)
      end

      context 'when the job fails for the 1st time' do
        it 'raises and retries via ActiveJob' do
          expect { perform }.to raise_error(RiscDeliveryJob::DeliveryError)

          expect(job_analytics).not_to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              error: 'Connection refused',
            ),
          )
        end
      end

      context 'when the job fails past the configured retry attempts' do
        it 'logs an event' do
          perform_enqueued_jobs do
            RiscDeliveryJob.perform_later(
              push_notification_url: push_notification_url,
              jwt: jwt,
              event_type: event_type,
              issuer: issuer,
            )
          end

          expect(@connection).to have_received(:post).exactly(11)
          expect(job_analytics).to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              attempts: 11,
              error: 'Connection refused',
            ),
          )
        end
      end
    end

    context 'non-200 response' do
      before do
        stub_request(:post, push_notification_url).to_return(status: 403)
      end

      it 'logs an event' do
        expect { perform }.to_not raise_error
        expect(job_analytics).to have_logged_event(
          :risc_security_event_pushed,
          risc_event_payload.merge(
            error: 'http_push_error',
            status: 403,
          ),
        )
      end

      context 'it has already failed twice' do
        before do
          allow(job).to receive(:executions).and_return 2
        end

        it 'logs an event' do
          expect { perform }.to_not raise_error

          expect(job_analytics).to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              error: 'http_push_error',
              status: 403,
            ),
          )
        end
      end
    end

    context 'when the job encounters rate limiting' do
      before do
        allow_any_instance_of(described_class).to receive(:analytics).and_return(job_analytics)
        @redis_rate_limiter = instance_double(RedisRateLimiter)
        allow(@redis_rate_limiter).to receive(:attempt!).and_raise(RedisRateLimiter::LimitError)
        allow(RedisRateLimiter).to receive(:new).and_return(@redis_rate_limiter)
      end

      context 'when the job fails for the 1st time' do
        it 'raises and retries via ActiveJob' do
          expect { perform }.to raise_error(RedisRateLimiter::LimitError)

          expect(job_analytics).not_to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              error: 'RedisRateLimiter::LimitError',
            ),
          )
        end
      end

      context 'when the job fails past the configured retry attempts' do
        it 'logs an event' do
          perform_enqueued_jobs do
            RiscDeliveryJob.perform_later(
              push_notification_url: push_notification_url,
              jwt: jwt,
              event_type: event_type,
              issuer: issuer,
            )
          end

          expect(@redis_rate_limiter).to have_received(:attempt!).exactly(10)
          expect(job_analytics).to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              attempts: 0,
              error: 'RedisRateLimiter::LimitError',
            ),
          )
        end
      end
    end

    context 'rate limiting' do
      before do
        REDIS_THROTTLE_POOL.with do |redis|
          redis.set(job.rate_limiter(push_notification_url).build_key(now), 9999)
        end
      end

      context 'when the rate limit is overridden' do
        before do
          allow(IdentityConfig.store).to receive(:risc_notifications_rate_limit_overrides)
            .and_return({ push_notification_url => { 'max_requests' => 1e6, 'interval' => 500 } })
        end

        it 'allows the request' do
          req = stub_request(:post, push_notification_url)
          perform

          expect(req).to have_been_requested
          expect(job_analytics).to have_logged_event(
            :risc_security_event_pushed,
            risc_event_payload.merge(
              success: true,
              status: 200,
            ),
          )
        end
      end
    end
  end

  describe 'trying again' do
    let(:job_analytics) { FakeAnalytics.new }
    let(:url) { 'https://push.example.gov' }
    let(:sent_at) { Time.zone.now.change(usec: 0) }
    let(:jwt) { JWT.encode({ jti: 'abc', exp: (sent_at + 12.hours).to_i }, 'a') }
    let(:event) { { client_id: 'issuer1', event_type: 'password-reset' } }
    let(:queue) { ActiveJob::Base.queue_adapter.enqueued_jobs }

    before do
      ActiveJob::Base.queue_adapter = :test
      allow_any_instance_of(described_class).to receive(:analytics).and_return(job_analytics)
      travel_to(sent_at)
    end

    def deliver_later
      described_class.perform_later(
        push_notification_url: url,
        jwt:,
        event_type: 'password-reset',
        issuer: 'issuer1',
      )
    end

    # Runs each waiting job at the time it is due, the way a worker would
    # @return [Array<Float>] how long each job waited after the one before it
    def work_until_done
      waits = []
      while (next_job = queue.min_by { |job| job[:at].to_f })
        queue.delete(next_job)
        due = next_job[:at] ? Time.zone.at(next_job[:at]) : Time.zone.now
        waits << (due - Time.zone.now) if next_job[:at]
        travel_to(due, with_usec: true) if due > Time.zone.now
        ActiveJob::Base.execute(next_job.except(:job, :args, :queue, :at, :priority))
      end
      waits
    end

    it 'sends the same token again until the server recovers' do
      request = stub_request(:post, url).with(body: jwt)
        .to_return({ status: 503 }, { status: 500 }, { status: 202 })

      deliver_later
      waits = work_until_done

      expect(request).to have_been_requested.times(3)
      expect(waits).to match([be_between(3, 3.2), be_between(18, 20.5)])
      expect(job_analytics.events[:risc_security_event_pushed].length).to eq(1)
      expect(job_analytics).to have_logged_event(
        :risc_security_event_pushed,
        event.merge(success: true, status: 202, attempts: 3),
      )
    end

    it 'gives up after eleven tries over about seven hours and logs one failure' do
      request = stub_request(:post, url).to_return(status: 503)

      deliver_later
      waits = work_until_done

      expect(request).to have_been_requested.times(11)
      expect(waits.sum).to be_between(7.hours, 8.2.hours)
      expect(job_analytics.events[:risc_security_event_pushed].length).to eq(1)
      expect(job_analytics).to have_logged_event(
        :risc_security_event_pushed,
        event.merge(success: false, error: 'http_push_error', status: 503, attempts: 11),
      )
    end

    [408, 429, 500, 502, 503, 504].each do |status|
      it "tries again after a #{status}" do
        stub_request(:post, url).to_return({ status: }, { status: 202 })

        deliver_later
        work_until_done

        expect(a_request(:post, url)).to have_been_made.twice
      end
    end

    [400, 401, 403, 404, 410].each do |status|
      it "does not try again after a #{status}" do
        stub_request(:post, url).to_return(status:)

        deliver_later
        work_until_done

        expect(a_request(:post, url)).to have_been_made.once
        expect(job_analytics).to have_logged_event(
          :risc_security_event_pushed,
          event.merge(success: false, error: 'http_push_error', status:, attempts: 1),
        )
      end
    end

    context 'when the server says how long to wait' do
      def waits_after(retry_after)
        stub_request(:post, url).to_return(
          { status: 503, headers: { 'Retry-After' => retry_after } },
          { status: 202 },
        )
        deliver_later
        work_until_done
      end

      it 'waits that number of seconds' do
        expect(waits_after('600')).to eq([600])
      end

      it 'waits until that date' do
        expect(waits_after((sent_at + 20.minutes).httpdate)).to eq([20.minutes])
      end

      it 'uses the usual wait when the answer is sooner, in the past or unreadable' do
        ['1', (sent_at - 1.hour).httpdate, 'soon', '-5'].each do |value|
          expect(waits_after(value)).to match([be_between(3, 3.2)])
        end
      end

      it 'gives up at once when the token would expire first' do
        expect(waits_after(13.hours.to_i.to_s)).to eq([])
        expect(job_analytics).to have_logged_event(
          :risc_security_event_pushed,
          event.merge(success: false, error: 'http_push_error', status: 503, attempts: 1),
        )
      end
    end

    context 'when an account is suspended and then reinstated' do
      let(:disabled) { PushNotification::AccountDisabledEvent::EVENT_TYPE }
      let(:enabled) { PushNotification::AccountEnabledEvent::EVENT_TYPE }

      def account_event(event_type, issued_at:, sub: 'person-1', to: url)
        {
          push_notification_url: to,
          jwt: JWT.encode(
            {
              iat: issued_at.to_i,
              exp: (issued_at + 12.hours).to_i,
              events: { event_type => { subject: { sub: } } },
            }, 'a'
          ),
          event_type:,
          issuer: 'issuer1',
        }
      end

      it 'does not send the older event after the newer one' do
        old_event = account_event(disabled, issued_at: sent_at)
        new_event = account_event(enabled, issued_at: sent_at + 1.hour)
        stub_request(:post, url).with(body: old_event[:jwt]).to_return(status: 503)
        stub_request(:post, url).with(body: new_event[:jwt]).to_return(status: 202)

        described_class.perform_later(**old_event)
        perform_enqueued_jobs(at: Time.zone.now)
        travel_to(sent_at + 1.hour)
        described_class.perform_now(**new_event)
        work_until_done

        expect(a_request(:post, url).with(body: old_event[:jwt])).to have_been_made.once
        expect(a_request(:post, url).with(body: new_event[:jwt])).to have_been_made.once
        expect(job_analytics).to have_logged_event(
          :risc_security_event_pushed,
          client_id: 'issuer1',
          event_type: disabled,
          success: false,
          error: 'superseded',
          attempts: 1,
        )
      end

      it 'still sends events in order, and about other people or to other addresses' do
        other_url = 'https://other.example.gov'
        request = stub_request(:post, url).to_return(status: 202)
        other_request = stub_request(:post, other_url).to_return(status: 202)

        described_class.perform_now(**account_event(disabled, issued_at: sent_at - 2.minutes))
        described_class.perform_now(**account_event(enabled, issued_at: sent_at))
        older = { issued_at: sent_at - 1.minute }
        described_class.perform_now(**account_event(disabled, **older, sub: 'person-2'))
        described_class.perform_now(**account_event(disabled, **older, to: other_url))

        expect(request).to have_been_requested.times(3)
        expect(other_request).to have_been_requested.once
      end
    end

    it 'does not send a token that has already expired' do
      request = stub_request(:post, url)

      deliver_later
      travel_to(sent_at + 12.hours + 1.second)
      work_until_done

      expect(request).to_not have_been_requested
      expect(job_analytics).to have_logged_event(
        :risc_security_event_pushed,
        event.merge(success: false, error: 'token_expired', attempts: 0),
      )
    end

    context 'when many deliveries to an address fail in a row' do
      let(:health) { PushNotification::AddressHealth.new(url) }

      before do
        allow(IdentityConfig.store).to receive(:risc_notifications_pause_after_failures)
          .and_return(3)
        3.times { health.record_failure }
      end

      it 'waits for the pause to end without contacting the server or using up a try' do
        request = stub_request(:post, url).to_return(status: 202)

        deliver_later
        perform_enqueued_jobs(at: Time.zone.now)

        expect(request).to_not have_been_requested
        expect(queue.length).to eq(1)
        expect(queue.first[:at] - Time.zone.now.to_f).to be_between(15.minutes, 30.minutes)
        expect(queue.first['attempts_made']).to eq(0)

        health.record_answer
        work_until_done

        expect(request).to have_been_requested.once
        expect(job_analytics).to have_logged_event(
          :risc_security_event_pushed,
          event.merge(success: true, status: 202, attempts: 1),
        )
      end

      it 'spreads the waiting events over the length of a pause instead of waking them together' do
        100.times { deliver_later }
        perform_enqueued_jobs(at: Time.zone.now)

        waits = queue.map { |job| job[:at] - Time.zone.now.to_f }
        expect(waits.length).to eq(100)
        expect(waits).to all(be_between(14.minutes, 30.minutes))
        expect(waits.map { |wait| (wait / 1.minute).floor }.tally.values.max).to be < 30
      end

      it 'logs the event as undelivered when the address stays paused until the token expires' do
        request = stub_request(:post, url)
        allow_any_instance_of(PushNotification::AddressHealth).to receive(:paused_for)
          .and_return(900)

        deliver_later
        work_until_done

        expect(request).to_not have_been_requested
        expect(job_analytics.events[:risc_security_event_pushed].length).to eq(1)
        expect(job_analytics).to have_logged_event(
          :risc_security_event_pushed,
          event.merge(success: false, error: 'address_paused', attempts: 0),
        )
      end

      it 'still sends to other addresses' do
        request = stub_request(:post, 'https://other.example.gov').to_return(status: 202)

        described_class.perform_now(
          push_notification_url: 'https://other.example.gov',
          jwt:,
          event_type: 'password-reset',
          issuer: 'issuer2',
        )

        expect(request).to have_been_requested.once
      end
    end
  end

  describe '.warning_error_classes' do
    it 'is the errors that lead to another try' do
      expect(described_class.warning_error_classes).to match_array(
        [
          RiscDeliveryJob::DeliveryError,
          RiscDeliveryJob::AddressPausedError,
          RedisRateLimiter::LimitError,
        ],
      )
    end
  end
end
