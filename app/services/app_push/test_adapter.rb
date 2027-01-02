# frozen_string_literal: true

module AppPush
  # Keeps alerts instead of sending them, for specs and local development.
  class TestAdapter
    Delivery = Data.define(:push_device, :message)

    def self.deliveries
      @deliveries ||= []
    end

    # @return [Response]
    def deliver(push_device:, message:)
      self.class.deliveries << Delivery.new(push_device:, message:)
      Response.new(status: :sent, extra: {})
    end
  end
end
