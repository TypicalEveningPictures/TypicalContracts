# frozen_string_literal: true

class PasswordsController < Devise::PasswordsController
  # rubocop:disable-next Rails/LexicallyScopedActionFilter
  skip_before_action :require_no_authentication, only: %i[edit update]

  around_action :with_browser_locale

  # Typical Contracts: no passwords of its own (Hub login only), so nothing to reset.
  before_action { redirect_to tep_auth_start_path }

  class Current < ActiveSupport::CurrentAttributes
    attribute :user
  end

  def create
    super do |resource|
      resource.errors.clear unless Docuseal.multitenant?
    end
  end

  def update
    super do |resource|
      Current.user = resource
    end
  end

  private

  def after_resetting_password_path_for(_)
    new_session_path(resource_name)
  end
end
