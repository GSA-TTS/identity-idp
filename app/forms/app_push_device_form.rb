# frozen_string_literal: true

class AppPushDeviceForm
  include ActiveModel::Model

  # An APNs token is hexadecimal and an FCM token is URL-safe text. Neither has a documented length.
  TOKEN_FORMAT = /\A[A-Za-z0-9_:.-]{16,2048}\z/

  attr_reader :user, :device, :platform, :environment, :token, :previous, :kinds, :previews

  validates :platform, inclusion: { in: AppPushDevice::PLATFORMS }
  validates :token, format: { with: TOKEN_FORMAT, message: :format_mismatch }
  validate :validate_kinds_listed

  # @param device [Device, nil] the known device this request came from
  def initialize(user:, device:)
    @user = user
    @device = device
  end

  # @param previous [String, nil] the token this one replaces, when Apple or Google issues a new one
  def submit(platform:, token:, kinds:, environment: nil, previews: nil, previous: nil)
    @platform = platform
    @token = token
    @kinds = kinds && AppPushDevice::KINDS.intersection(kinds)
    @environment = environment == 'development' ? 'development' : 'production'
    @previews = previews == true
    @previous = previous

    success = valid?
    save_device if success

    FormResponse.new(
      success:,
      errors:,
      extra: {
        platform: AppPushDevice::PLATFORMS.include?(platform) ? platform : nil,
        environment: self.environment,
        kinds: self.kinds,
        previews: self.previews,
        replaced: @replaced,
      },
    )
  end

  private

  # An empty list is an answer: every switch is off. No list is not.
  def validate_kinds_listed
    errors.add(:kinds, :blank, message: :blank) if kinds.nil?
  end

  def save_device
    AppPushDevice.transaction do
      @replaced = previous.present? && previous != token &&
                  user.app_push_devices.where(token: previous).destroy_all.any?
      # A token belongs to one phone, so no other account keeps it. This phone then starts with
      # nothing unread.
      AppPushDevice.where(token:).where.not(user:).destroy_all
      # rubocop:disable Rails/SkipsModelValidations
      AppPushDevice.upsert(
        {
          token:,
          user_id: user.id,
          device_id: device&.id,
          platform:,
          environment:,
          kinds:,
          previews:,
        },
        unique_by: :token,
      )
      # rubocop:enable Rails/SkipsModelValidations
      user.app_push_devices.order(updated_at: :desc, id: :desc)
        .offset(AppPushDevice::MAX_PER_USER).destroy_all
    end
  end
end
