# frozen_string_literal: true

RSpec.describe 'Profile Settings' do
  let(:user) { create(:user, account: create(:account)) }

  before do
    sign_in(user)

    allow(Accounts).to receive(:can_send_emails?).and_return(true)

    visit settings_profile_index_path
  end

  it 'shows the name and email from the Hub, read only' do
    expect(page).to have_content('Profile')
    expect(page).to have_content(user.email)
    expect(page).to have_content(user.full_name)
    expect(page).to have_content('Your name and email come from your Hub account')

    expect(page).not_to have_field('user[email]')
    expect(page).not_to have_field('user[password]')
    expect(page).not_to have_content('Two-Factor Authentication')
  end

  it 'shows no DocuSeal plans, console, test mode or support links' do
    expect(page).not_to have_content('Plans')
    expect(page).not_to have_content('Console')
    expect(page).not_to have_content('Test mode')
    expect(page).not_to have_content('Upgrade')
    expect(page).not_to have_link(href: %r{discord|chatgpt|docuseal\.com/(sign_up|pricing)})
  end
end
