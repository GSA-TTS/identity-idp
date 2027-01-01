# frozen_string_literal: true

class UpdatePasswordPresenter
  attr_reader :user, :required_password_change

  alias_method :required_password_change?, :required_password_change
  def initialize(user:, required_password_change: false)
    @user = user
    @required_password_change = required_password_change
  end

  def forbidden_passwords
    user.email_addresses.flat_map do |email_address|
      ForbiddenPasswords.new(email_address.email).call
    end.uniq
  end

  # An account made from an ID in the native app has no password until one is set here.
  def first_password?
    !user.password_set?
  end

  def submit_text
    if required_password_change?
      I18n.t('forms.passwords.edit.buttons.submit')
    elsif first_password?
      I18n.t('forms.buttons.continue')
    else
      I18n.t('forms.buttons.submit.update')
    end
  end
end
