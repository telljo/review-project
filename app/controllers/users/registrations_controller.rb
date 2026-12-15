# frozen_string_literal: true

module Users
  class RegistrationsController < Devise::RegistrationsController
    limit_requests :signup, only: :create
  end
end
