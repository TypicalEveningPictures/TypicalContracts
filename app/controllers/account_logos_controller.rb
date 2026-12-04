# frozen_string_literal: true

# Typical Contracts: upload or remove the company logo (Settings > Personalization).
class AccountLogosController < ApplicationController
  before_action do
    authorize!(:manage, AccountConfig.new(account: current_account))
  end

  def update
    file = params[:file]

    return redirect_to settings_personalization_path, alert: 'Choose an image first.' if file.blank?

    AccountLogos.save!(current_account, file)

    redirect_to settings_personalization_path, notice: 'Logo saved.'
  rescue AccountLogos::InvalidLogo => e
    redirect_to settings_personalization_path, alert: e.message
  end

  def destroy
    AccountLogos.remove!(current_account)

    redirect_to settings_personalization_path, notice: 'Logo removed.'
  end
end
