# frozen_string_literal: true

# GET /s/:slug/status -- one signer's state as JSON, for the Glow API's
# signing tasks (TypicalGlowSync). The slug is the signing link's own secret.
class SubmitFormStatusController < ActionController::API
  def index
    submitter = Submitter.find_by(slug: params[:submit_form_slug].to_s)

    return render json: { error: 'not_found' }, status: :not_found if submitter.nil? || submitter.account.archived_at?

    response.headers['Cache-Control'] = 'no-store'

    render json: TypicalGlowSync.status(submitter)
  end
end
