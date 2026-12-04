# frozen_string_literal: true

# The Glow MCP reaches Contracts' MCP endpoint with the person's own Hub
# token (TypicalHubTokens). The login server is stubbed.
RSpec.describe 'MCP with a Hub token' do
  let(:login) { TepLogin::URL }
  let(:token) { 'aaa.bbb.ccc' }
  let(:account) { create(:account) }
  let!(:user) { create(:user, account:, email: 'jane.roe@example.com') }

  def stub_verify(status: 200, email: 'jane.roe@example.com')
    stub_request(:get, "#{login}/api/sso/verify")
      .with(headers: { 'Authorization' => "Bearer #{token}" })
      .to_return(status:, headers: { 'Content-Type' => 'application/json' },
                 body: { valid: status == 200, user: { email:, name: 'Jane Roe' } }.to_json)
  end

  def stub_access(allowed)
    stub_request(:get, "#{login}/api/sso/permissions?app=contracts")
      .with(headers: { 'Authorization' => "Bearer #{token}" })
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { hasAccess: allowed }.to_json)
  end

  def call_tool(name, arguments = {})
    post '/mcp', params: { jsonrpc: '2.0', id: 1, method: 'tools/call',
                           params: { name:, arguments: } }.to_json,
                 headers: { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json' }
  end

  before { Rails.cache.clear }

  it 'answers as the person behind the token, without an MCP switch or MCP token' do
    stub_verify
    stub_access(true)
    create(:template, account:, author: user, name: 'Crew deal memo')

    call_tool('search_templates', q: 'deal memo')

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig('result', 'content', 0, 'text')).to include('Crew deal memo')
  end

  it 'creates the Contracts user on first use' do
    stub_verify(email: 'new.person@example.com')
    stub_access(true)

    expect { call_tool('search_documents', q: 'x') }.to change(User, :count).by(1)
    expect(User.find_by(email: 'new.person@example.com').account).to eq(account)
  end

  it 'refuses a person without the Contracts Hub app' do
    stub_verify
    stub_access(false)

    call_tool('search_templates', q: 'x')

    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses a token the login server refuses' do
    stub_verify(status: 401)

    call_tool('search_templates', q: 'x')

    expect(response).to have_http_status(:unauthorized)
  end
end
