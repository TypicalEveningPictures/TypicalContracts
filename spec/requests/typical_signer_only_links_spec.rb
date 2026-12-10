# frozen_string_literal: true

# Typical Contracts: a signing link (/s/:slug) is for its signer only. Even an admin signed in to
# Typical Contracts can't open, fill or sign someone else's form, and no admin screen or API answer
# hands out another person's signing link (Sir, 2026-12-09).
describe 'Signer-only signing links' do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account:) }
  let(:template) { create(:template, account:, author: admin, only_field_types: %w[text]) }
  let(:submission) { create(:submission, :with_submitters, template:, created_by_user: admin) }
  let(:signer) { submission.submitters.first }

  describe 'GET /s/:slug' do
    it 'opens for the signer, who is not signed in' do
      get submit_form_path(slug: signer.slug)

      expect(response).to have_http_status(:ok)
    end

    it 'refuses an admin signed in to Typical Contracts' do
      sign_in(admin)

      get submit_form_path(slug: signer.slug)

      expect(response).to have_http_status(:forbidden)
      expect(response.body).to include('This signing link is for its signer only')
      expect(response.body).to include(submission_path(submission))
    end

    it 'opens for a signed-in user who is the signer' do
      signer.update!(email: admin.email.upcase)
      sign_in(admin)

      get submit_form_path(slug: signer.slug)

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'PUT /s/:slug' do
    it 'refuses a signed-in admin' do
      sign_in(admin)

      put submit_form_path(slug: signer.slug), params: { completed: 'true' }

      expect(response).to have_http_status(:forbidden)
      expect(signer.reload.completed_at).to be_nil
    end
  end

  describe 'POST /s/:slug/decline' do
    it 'refuses a signed-in admin' do
      sign_in(admin)

      post "/s/#{signer.slug}/decline", params: { reason: 'no' }

      expect(response).to have_http_status(:forbidden)
      expect(signer.reload.declined_at).to be_nil
    end
  end

  describe 'admin screens' do
    it 'shows no signing link on the agreement page' do
      sign_in(admin)

      get submission_path(submission)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("/s/#{signer.slug}")
    end

    it 'shows no signing link on the template page' do
      sign_in(admin)
      submission

      get template_path(template)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("/s/#{signer.slug}")
    end
  end

  describe 'API' do
    it 'returns no slug and no embed_src for a signer' do
      get "/api/submitters/#{signer.id}", headers: { 'x-auth-token': admin.access_token.token }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).not_to have_key('slug')
      expect(response.parsed_body).not_to have_key('embed_src')
      expect(response.body).not_to include(signer.slug)
    end
  end
end
