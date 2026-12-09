# frozen_string_literal: true

describe 'Submit Form' do
  let(:account) { create(:account) }
  let(:author) { create(:user, account:) }
  let(:template) { create(:template, account:, author:, submitter_count: 2, only_field_types: %w[text]) }
  let(:viewer_uuid) { template.submitters.second['uuid'] }
  let(:submission) do
    create(:submission, :with_submitters, template:).tap do |s|
      s.update!(template_submitters: s.template_submitters.map do |ts|
        ts['uuid'] == viewer_uuid ? ts.merge('is_viewer' => true) : ts
      end)
    end
  end
  let(:viewer) { submission.submitters.find { |e| e.uuid == viewer_uuid } }

  describe 'PUT /s/:slug' do
    it 'blocks form submission for a view-only party' do
      put submit_form_path(slug: viewer.slug), params: { completed: 'true' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq(I18n.t('form_is_view_only'))
    end
  end

  describe 'GET /s/:slug for an archived agreement that was sent again' do
    let(:old_submission) { create(:submission, :with_submitters, template:, created_at: 2.days.ago) }
    let(:old_signer) { old_submission.submitters.first }

    def resend(emails)
      create(:submission, :with_submitters, template:).tap do |s|
        s.submitters.each_with_index { |sub, i| sub.update!(email: emails[i]) }
      end
    end

    before { old_submission.update!(archived_at: Time.current) }

    it 'redirects to the live agreement for the same recipients' do
      new_submission = resend(old_submission.submitters.map(&:email))
      new_signer = new_submission.submitters.find { |s| s.email == old_signer.email }

      get submit_form_path(slug: old_signer.slug)

      expect(response).to redirect_to(submit_form_path(new_signer.slug))
    end

    it 'shows the archived page when the agreement went to other recipients' do
      resend([old_signer.email, 'someone-else@example.com'])

      get submit_form_path(slug: old_signer.slug)

      expect(response).to have_http_status(:ok)
    end
  end
end
