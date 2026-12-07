# frozen_string_literal: true

# create_template takes the file inline as base64, for files that have no
# public link (the Glow MCP passes a person's file straight through).
RSpec.describe 'MCP create_template with file_base64' do
  let(:login) { TepLogin::URL }
  let(:token) { 'aaa.bbb.ccc' }
  let(:account) { create(:account) }
  let!(:user) { create(:user, account:, email: 'jane.roe@example.com') }

  before do
    Rails.cache.clear
    stub_request(:get, "#{login}/api/sso/verify")
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { valid: true, user: { email: user.email, name: 'Jane Roe' } }.to_json)
    stub_request(:get, "#{login}/api/sso/permissions?app=contracts")
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { hasAccess: true }.to_json)
  end

  def call_tool(arguments)
    post '/mcp', params: { jsonrpc: '2.0', id: 1, method: 'tools/call',
                           params: { name: 'create_template', arguments: } }.to_json,
                 headers: { 'Authorization' => "Bearer #{token}", 'Content-Type' => 'application/json' }
  end

  it 'makes a template from a base64 PDF' do
    pdf = Rails.root.join('spec/fixtures/sample-document.pdf').binread

    expect do
      call_tool(name: 'Inline upload', file_base64: Base64.strict_encode64(pdf), filename: 'inline.pdf')
    end.to change(Template, :count).by(1)

    body = response.parsed_body['result']
    expect(body['isError']).to be_falsey
    data = JSON.parse(body.dig('content', 0, 'text'))
    template = Template.find(data['id'])
    expect(data['file']).to eq('bytes' => pdf.bytesize, 'sha256' => Digest::SHA256.hexdigest(pdf))
    expect(template.name).to eq('Inline upload')
    expect(template.documents.size).to eq(1)
    expect(template.schema.size).to eq(1)
  end

  it 'answers with a tool error for content that is not base64' do
    call_tool(name: 'Broken', file_base64: 'not base64 at all!!')

    body = response.parsed_body['result']
    expect(body['isError']).to be(true)
    expect(body.dig('content', 0, 'text')).to include('not valid base64')
  end
end
