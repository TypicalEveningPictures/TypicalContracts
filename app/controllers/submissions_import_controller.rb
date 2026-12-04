# frozen_string_literal: true

# Typical Contracts: bulk send from a CSV of recipients (Submissions::ImportList).
class SubmissionsImportController < ApplicationController
  load_and_authorize_resource :template

  def create
    authorize!(:create, Submission)

    return redirect_to template_path(@template), alert: I18n.t('template_has_been_archived') if @template.archived_at?

    file = params[:file]

    return redirect_to template_path(@template), alert: 'Choose a CSV file first.' if file.blank?

    list = Submissions::ImportList.call(@template, file.read)

    submissions_attrs, _, new_fields =
      Submissions::NormalizeParamUtils.normalize_submissions_params!(list.submissions_attrs, @template,
                                                                     add_fields: true)

    submissions = Submissions.create_from_submitters(
      template: @template, user: current_user, source: :invite, submitters_order: 'random',
      submissions_attrs:, new_fields:,
      params: { 'send_email' => params[:send_email] == '1', 'send_completed_email' => true }
    )

    raise Submissions::CreateFromSubmitters::BaseError, 'No requests could be made from the list.' if submissions.blank?

    WebhookUrls.enqueue_events(submissions, 'submission.created')
    Submissions.send_signature_requests(submissions, delay: 1)
    SearchEntries.enqueue_reindex(submissions)

    redirect_to template_path(@template), notice: import_notice(submissions.size, list.skipped_rows)
  rescue Submissions::ImportList::InvalidList, Submissions::CreateFromSubmitters::BaseError => e
    redirect_to template_path(@template), alert: e.message
  end

  private

  def import_notice(created, skipped)
    notice = "#{created} #{'request'.pluralize(created)} created from the list."
    notice += " #{skipped} #{'row'.pluralize(skipped)} had no email and were skipped." if skipped.positive?

    notice
  end
end
