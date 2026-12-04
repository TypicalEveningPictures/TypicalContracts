# frozen_string_literal: true

# Typical Contracts signs in only through the Hub login (TepAuthController).
# The login server is stubbed: the token exchange and the Hub app check.
RSpec.describe 'Hub login' do
  let(:login) { TepAuthController::LOGIN_URL }
  let(:account) { create(:account) }
  let!(:user) { create(:user, account:, email: 'john.dou@example.com') }

  def start_sign_in(redir: nil)
    get tep_auth_start_path(redir:)
    URI.parse(response.location)
  end

  def callback_with(state:, code: 'code-1')
    get tep_auth_callback_path(code:, state:)
  end

  def stub_token(email:, name: 'John Dou')
    stub_request(:post, "#{login}/api/sso/token")
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { access_token: 'tok', user: { email:, name: } }.to_json)
  end

  def stub_access(allowed)
    stub_request(:get, "#{login}/api/sso/permissions?app=contracts")
      .with(headers: { 'Authorization' => 'Bearer tok' })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { hasAccess: allowed }.to_json)
  end

  it 'sends the sign-in page and the home page to the Hub login' do
    get new_user_session_path
    expect(response).to redirect_to(tep_auth_start_path)

    get root_path
    expect(response).to redirect_to(tep_auth_start_path)
  end

  it 'starts the code flow with PKCE on the login server' do
    uri = start_sign_in
    query = Rack::Utils.parse_query(uri.query)

    expect("#{uri.scheme}://#{uri.host}#{uri.path}").to eq("#{login}/sso/authorize")
    expect(query).to include('client_id' => 'tep-default', 'response_type' => 'code',
                             'code_challenge_method' => 'S256')
    expect(query['redirect_uri']).to end_with('/auth/callback')
    expect(query['state']).to be_present
    expect(query['code_challenge']).to be_present
  end

  it 'signs in an existing user with the Hub grant' do
    state = Rack::Utils.parse_query(start_sign_in(redir: '/settings/profile').query)['state']
    stub_token(email: 'John.Dou@example.com')
    stub_access(true)

    callback_with(state:)

    expect(response).to redirect_to('/settings/profile')
    verifier_sent = a_request(:post, "#{login}/api/sso/token").with do |req|
      JSON.parse(req.body)['code_verifier'].present?
    end
    expect(verifier_sent).to have_been_made
    get root_path
    expect(response).to have_http_status(:ok)
  end

  it 'creates a user on first sign-in' do
    state = Rack::Utils.parse_query(start_sign_in.query)['state']
    stub_token(email: 'new.person@example.com', name: 'New Person')
    stub_access(true)

    expect { callback_with(state:) }.to change(User, :count).by(1)
    expect(User.find_by(email: 'new.person@example.com')).to have_attributes(first_name: 'New', last_name: 'Person')
  end

  it 'refuses people without the Hub grant' do
    state = Rack::Utils.parse_query(start_sign_in.query)['state']
    stub_token(email: 'john.dou@example.com')
    stub_access(false)

    callback_with(state:)

    expect(response).to have_http_status(:forbidden)
    expect(response.body).to include(ERB::Util.html_escape("You don't have Typical Contracts yet"))
  end

  it 'refuses a callback whose state does not match' do
    start_sign_in
    callback_with(state: 'forged')

    expect(response).to have_http_status(:unprocessable_content)
    expect(WebMock).not_to have_requested(:post, "#{login}/api/sso/token")
  end

  it 'refuses a password sign-in' do
    post user_session_path, params: { user: { email: user.email, password: 'password' } }

    expect(response).to redirect_to(tep_auth_start_path)
    get root_path
    expect(response).to redirect_to(tep_auth_start_path)
  end
end
