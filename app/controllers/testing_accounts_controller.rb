# frozen_string_literal: true

# Typical Contracts has no test mode (no separate test account or test API
# keys). Both actions only make sure nobody is left in one.
class TestingAccountsController < ApplicationController
  skip_authorization_check

  def create
    stop_impersonating_user

    redirect_back(fallback_location: root_path)
  end

  def destroy
    stop_impersonating_user

    redirect_back(fallback_location: root_path)
  end
end
