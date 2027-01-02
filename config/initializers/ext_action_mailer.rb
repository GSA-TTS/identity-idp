# frozen_string_literal: true

# Monkeypatches the MessageDelivery to add deliver_now_or_later that
# can route between #deliver_now and #deliver_later
module DeliverLaterArgumentChecker
  def deliver_later(...)
    MailerSensitiveInformationChecker.check_for_sensitive_pii!(@params, @args, @action)
    super(...)
  end
end

# Queues an email under the mailer class that its `queued_as` names. The job then calls `.with` on
# that class, which chooses the version again from the stored params.
module DeliverLaterQueuedMailer
  private

  def enqueue_delivery(delivery_method, options = {})
    return super unless @mailer_class.respond_to?(:queued_as)

    ActionMailer::Parameterized::MessageDelivery
      .new(@mailer_class.queued_as, @action, @params, *@args)
      .send(:enqueue_delivery, delivery_method, options)
  end
end

module ActionMailer
  module Parameterized
    class MessageDelivery
      prepend DeliverLaterQueuedMailer
    end
  end

  class MessageDelivery
    prepend DeliverLaterArgumentChecker

    def deliver_now_or_later(opts = {})
      if IdentityConfig.store.deliver_mail_async
        deliver_later(opts)
      else
        deliver_now
      end
    end
  end
end
