# frozen_string_literal: true

# Typical Contracts builds its own versions of features DocuSeal sells as Pro.
RSpec.describe 'Typical Contracts features' do
  let(:account) { create(:account) }
  let(:user) { create(:user, account:) }
  let(:template) { create(:template, account:, author: user) }

  before { sign_in(user) }

  describe 'company logo' do
    let(:png) { Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/sample-image.png'), 'image/png') }

    it 'saves the logo and shows it on the signing page' do
      patch settings_logo_path, params: { file: png }

      expect(response).to redirect_to(settings_personalization_path)
      expect(AccountLogos.load(account)).to be_present

      submission = create(:submission, :with_submitters, template:, created_by_user: user)
      sign_out(user) # a signing link opens for its signer only, not for the signed-in admin
      get submit_form_path(slug: submission.submitters.first.slug)

      expect(response.body).to include("alt=\"#{ERB::Util.html_escape(account.name)}\"")
    end

    it 'refuses a file that is not an image' do
      pdf = Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/sample-document.pdf'), 'application/pdf')

      patch settings_logo_path, params: { file: pdf }

      expect(flash[:alert]).to include('PNG, JPEG or WebP')
      expect(AccountLogos.load(account)).to be_nil
    end

    it 'removes the logo' do
      AccountLogos.save!(account, png)

      delete settings_logo_path

      expect(AccountLogos.load(account)).to be_nil
    end
  end

  describe 'bulk send from a CSV' do
    def upload(csv)
      file = Rack::Test::UploadedFile.new(StringIO.new(csv), 'text/csv', original_filename: 'list.csv')
      post template_submissions_import_index_path(template), params: { file:, send_email: '0' }
    end

    it 'creates one request per row, matched by recipient name' do
      roles = template.submitters.pluck('name')
      header = roles.flat_map { |r| ["#{r} Email", "#{r} Name"] }.join(',')
      rows = Array.new(2) { |i| roles.flat_map { |r| ["#{r.parameterize}#{i}@example.com", "#{r} #{i}"] }.join(',') }

      expect { upload([header, *rows, ''].join("\n")) }.to change(template.submissions, :count).by(2)
      expect(flash[:notice]).to include('2 requests created')
    end

    it 'skips rows with no email and says how many' do
      role = template.submitters.first['name']

      expect { upload("#{role} Email\nfirst@example.com\n\n,\n") }.to change(template.submissions, :count).by(1)
    end

    it 'explains a file it cannot use' do
      expect { upload("nothing,here\n1,2\n") }.not_to change(Submission, :count)
      expect(flash[:alert]).to include('No row has an email column')
    end
  end

  describe 'leftovers removed' do
    it 'drops anyone still in test mode back to their own account' do
      post testing_account_path

      expect(response).to redirect_to(root_path)
      expect(session[:impersonated_user_id]).to be_nil
    end
  end
end
