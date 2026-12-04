# frozen_string_literal: true

# Typical Contracts: sign-in through the Typical Evening Pictures Hub login.
#
# There is no password of its own. A signed-out visitor is sent here, then to
# login.typicaleveningpictures.com (the same login every Hub app uses). The
# login server sends back a one-time code, which this server exchanges for a
# token (OAuth 2 authorization code flow with PKCE, client "tep-default",
# whose callback list includes this host). The token is used once, server
# side, to check the person has the "contracts" Hub app (admins always do),
# and is then dropped: the Rails session is the only thing kept.
#
# People are matched to users by email. Anyone with the Hub grant who has no
# user yet gets one on their first sign-in, in the single account.
class TepAuthController < ApplicationController
  skip_before_action :authenticate_user!
  skip_before_action :maybe_redirect_to_setup
  skip_authorization_check

  LOGIN_URL = TepLogin::URL
  CLIENT_ID = TepLogin::CLIENT_ID
  HUB_URL = TepLogin::HUB_URL

  # GET /auth/start: send the browser to the Hub login.
  def start
    return redirect_to(safe_redir || root_path) if signed_in?

    verifier = SecureRandom.urlsafe_base64(48)
    state = SecureRandom.urlsafe_base64(24)
    session[:tep_auth] = { 'state' => state, 'verifier' => verifier, 'redir' => safe_redir }

    query = {
      client_id: CLIENT_ID,
      redirect_uri: callback_url,
      response_type: 'code',
      state:,
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false),
      code_challenge_method: 'S256'
    }

    redirect_to "#{LOGIN_URL}/sso/authorize?#{query.to_query}", allow_other_host: true
  end

  # GET /auth/callback: the login server returns here with ?code=&state=.
  def callback
    pending = session.delete(:tep_auth)

    if pending.blank? || params[:state].blank? ||
       !ActiveSupport::SecurityUtils.secure_compare(pending['state'].to_s, params[:state].to_s)
      return render_problem('That sign-in link has expired', 'Start again and it will go through.')
    end

    return render_problem('Sign-in was cancelled', 'Start again when you are ready.') if params[:code].blank?

    token = exchange_code(params[:code].to_s, pending['verifier'].to_s)
    profile = token['user'] || {}
    email = profile['email'].to_s.strip.downcase

    return render_problem('Your account has no email', 'Ask an admin to add one to your Hub account.') if email.blank?

    unless TepLogin.hub_access?(token['access_token'].to_s)
      return render_problem("You don't have Typical Contracts yet",
                            'Ask an admin to give you the app in Permissions on the Hub, then try again.',
                            status: :forbidden, can_retry: false)
    end

    user = TypicalUsers.find_or_create(email, profile['name'].to_s)

    unless user.active_for_authentication?
      return render_problem('Your Typical Contracts user is switched off',
                            'Ask an admin to turn it back on.', status: :forbidden, can_retry: false)
    end

    stop_impersonating_user
    sign_in(user)
    redirect_to pending['redir'].presence || root_path
  rescue TepLogin::Error => e
    Rails.logger.error("[tep_auth] #{e.message}")
    render_problem('The Hub login did not answer', 'Try again in a minute.', status: :bad_gateway)
  end

  # GET /auth/signed_out: after signing out of Typical Contracts.
  def signed_out
    return redirect_to(root_path) if signed_in?

    render_problem("You're signed out of Typical Contracts",
                   'You are still signed in to the Hub, so signing in again takes one click.', status: :ok)
  end

  private

  def callback_url
    "#{ENV.fetch('APP_URL', request.base_url).chomp('/')}/auth/callback"
  end

  # Only same-site paths are kept as a place to return to.
  def safe_redir
    redir = params[:redir].to_s
    redir.start_with?('/') && !redir.start_with?('//') ? redir : nil
  end

  def exchange_code(code, verifier)
    body = {
      grant_type: 'authorization_code',
      code:,
      redirect_uri: callback_url,
      client_id: CLIENT_ID,
      code_verifier: verifier
    }

    data = TepLogin.request(Net::HTTP::Post, '/api/sso/token', body:)
    raise TepLogin::Error, 'token response had no access_token' if data['access_token'].blank?

    data
  end

  def render_problem(title, message, status: :unprocessable_content, can_retry: true)
    @title = title
    @message = message
    @retry = can_retry
    @hub_url = HUB_URL
    render 'tep_auth/problem', layout: 'plain', status:
  end
end
