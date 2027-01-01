# frozen_string_literal: true

# Sends the NDS version of an email to someone who is using the NDS UI when the email is requested.
#
# An email has an NDS version if it has a template in `app/views/nds/<mailer_name>`. All other
# emails, and all emails sent by background jobs, are unchanged.
module NDSMailer
  extend ActiveSupport::Concern

  included do
    layout -> { nds_email? ? 'nds/mailer' : 'mailer' }
  end

  class_methods do
    # The choice is a param so that it is kept when the email is delivered asynchronously
    def with(params)
      super(Current.nds_layout? ? { nds: true, **params } : params)
    end
  end

  def mail(headers = {}, &)
    headers = { template_path: "nds/#{mailer_name}", **headers } if nds_email?
    super
  end

  private

  def nds_email?
    !!params&.dig(:nds) && template_exists?(action_name, ["nds/#{mailer_name}"])
  end

  def attach_images
    return super unless nds_email?
    attachments.inline['logo.png'] = File.read('app/assets/images/email/nds-logo.png')
  end
end
