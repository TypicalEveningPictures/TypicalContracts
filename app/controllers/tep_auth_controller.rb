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

  LOGIN_URL = ENV.fetch('TEP_LOGIN_URL', 'https://login.typicaleveningpictures.com')
  CLIENT_ID = ENV.fetch('TEP_CLIENT_ID', 'tep-default')
  HUB_APP = ENV.fetch('TEP_HUB_APP', 'contracts')
  HUB_URL = 'https://hub.typicaleveningpictures.com'

  # Raised for any failure talking to the login server.
  class LoginError < StandardError; end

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

    unless hub_access?(token['access_token'].to_s)
      return render_problem("You don't have Typical Contracts yet",
                            'Ask an admin to give you the app in Permissions on the Hub, then try again.',
                            status: :forbidden, can_retry: false)
    end

    user = find_or_create_user(email, profile['name'].to_s)

    unless user.active_for_authentication?
      return render_problem('Your Typical Contracts user is switched off',
                            'Ask an admin to turn it back on.', status: :forbidden, can_retry: false)
    end

    stop_impersonating_user
    sign_in(user)
    redirect_to pending['redir'].presence || root_path
  rescue LoginError => e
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

    data = login_request(Net::HTTP::Post, '/api/sso/token', body:)
    raise LoginError, 'token response had no access_token' if data['access_token'].blank?

    data
  end

  def hub_access?(access_token)
    data = login_request(Net::HTTP::Get, "/api/sso/permissions?app=#{CGI.escape(HUB_APP)}", bearer: access_token)
    data['hasAccess'] == true
  end

  # One JSON request to the login server. Raises LoginError on anything but 2xx.
  def login_request(klass, path, body: nil, bearer: nil)
    uri = URI.join(LOGIN_URL, path)
    req = klass.new(uri)
    req['Accept'] = 'application/json'
    req['Authorization'] = "Bearer #{bearer}" if bearer

    if body
      req['Content-Type'] = 'application/json'
      req.body = body.to_json
    end

    res = Net::HTTP.start(uri.host, uri.port,
                          use_ssl: uri.scheme == 'https', open_timeout: 5, read_timeout: 10) do |http|
      http.request(req)
    end

    raise LoginError, "#{path.split('?').first} answered #{res.code}" unless res.is_a?(Net::HTTPSuccess)

    JSON.parse(res.body.presence || '{}')
  rescue JSON::ParserError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise LoginError, "#{path.split('?').first}: #{e.class}"
  end

  def find_or_create_user(email, name)
    first_name, last_name = name.strip.split(/\s+/, 2)
    user = User.where('LOWER(email) = ?', email).first

    if user
      # The Hub owns the name: keep it in step on every sign-in.
      user.update!(first_name: first_name.to_s, last_name: last_name.to_s) if first_name.present?

      return user
    end

    account = Account.order(:id).first

    account.users.create!(email:, first_name: first_name.to_s, last_name: last_name.to_s,
                          role: User::ADMIN_ROLE,
                          # Never used to sign in: there is no password form. Devise needs one.
                          password: SecureRandom.base58(40))
  end

  def render_problem(title, message, status: :unprocessable_content, can_retry: true)
    @title = title
    @message = message
    @retry = can_retry
    @hub_url = HUB_URL
    render 'tep_auth/problem', layout: 'plain', status:
  end
end
