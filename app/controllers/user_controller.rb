# frozen_string_literal: true

class UserController < ApplicationController
  include RememberDeviceConcern

  before_action :confirm_two_factor_authenticated
  before_action :confirm_user_is_not_suspended
  before_action :confirm_password_change_not_required
end
