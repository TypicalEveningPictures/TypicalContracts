# frozen_string_literal: true

# Typical Contracts -> Glow (Slate) signing tasks.
#
# Each person asked to sign gets a "Sign" task in Slate, and the task closes
# when they sign. Contracts tells the Glow API that something changed by
# posting only the signers' link slugs (TypicalGlowNotifyJob). The Glow API
# never trusts that post: it reads each signer's state back from
# GET /s/:slug/status (SubmitFormStatusController), which is built here.
#
# The slug is the same secret as the signing link in the email, so the status
# shows no more than the signing page itself does: the signer, the other
# signers, the agreement's name and its filled-in text values.
module TypicalGlowSync
  DEFAULT_EVENTS_URL = 'https://api.typglow.com/v1/contracts/events'

  # Field types whose values are plain text worth reporting.
  VALUE_FIELD_TYPES = %w[text number date select radio cells].freeze

  module_function

  # Where change notices go. Production posts to the Glow API unless
  # TYPICAL_GLOW_EVENTS_URL says otherwise; elsewhere only when it is set.
  def events_url
    url = ENV.fetch('TYPICAL_GLOW_EVENTS_URL', nil)

    return url.presence if url

    Rails.env.production? ? DEFAULT_EVENTS_URL : nil
  end

  # Queues a notice for these signers. Safe to call from model callbacks.
  def notify(slugs)
    slugs = Array(slugs).compact_blank.uniq

    return if slugs.empty? || events_url.blank?

    TypicalGlowNotifyJob.perform_async('slugs' => slugs)
  rescue StandardError => e
    # A notice that cannot be queued must never stop a signature or a send.
    Rails.logger.warn("TypicalGlowSync.notify failed: #{e.class}: #{e.message}")
  end

  # One signer's state, as GET /s/:slug/status returns it.
  def status(submitter, url_options = Docuseal.default_url_options)
    submission = submitter.submission
    roles = (submission.template_submitters || []).to_h { |ts| [ts['uuid'], ts['name']] }

    {
      slug: submitter.slug,
      url: Rails.application.routes.url_helpers.submit_form_url(submitter.slug, **url_options),
      email: submitter.email,
      name: submitter.name,
      role: roles[submitter.uuid],
      viewer: submitter.viewer?,
      status: state(submitter),
      sent_at: submitter.sent_at&.iso8601,
      opened_at: submitter.opened_at&.iso8601,
      completed_at: submitter.completed_at&.iso8601,
      declined_at: submitter.declined_at&.iso8601,
      replaced_by: replaced_by(submitter),
      submission: {
        id: submission.id,
        name: submission.name.presence || submission.template&.name,
        template_id: submission.template_id,
        template_name: submission.template&.name,
        created_at: submission.created_at&.iso8601,
        completed_at: submission.completed_at&.iso8601,
        archived_at: submission.archived_at&.iso8601
      },
      signers: submission.submitters.sort_by(&:id).map do |s|
        { email: s.email, name: s.name, role: roles[s.uuid], status: state(s), completed_at: s.completed_at&.iso8601 }
      end,
      values: values_by_role(submission, roles)
    }
  end

  # open | completed | declined | archived | expired
  def state(submitter)
    submission = submitter.submission

    return 'completed' if submitter.completed_at?
    return 'declined' if submitter.declined_at?
    return 'archived' if submission.archived_at? || submission.template&.archived_at?
    return 'expired' if submission.expired?

    'open'
  end

  def replaced_by(submitter)
    return unless submitter.submission.archived_at? || submitter.submission.template&.archived_at?

    Submitters::FindReplacement.call(submitter)&.slug
  end

  # { "Company" => { "Ownership" => "..." }, "Partner" => { ... } }
  def values_by_role(submission, roles)
    fields = submission.template_fields || submission.template&.fields || []

    submission.submitters.each_with_object({}) do |s, acc|
      role = roles[s.uuid] || s.uuid

      fields.each do |field|
        next unless field['submitter_uuid'] == s.uuid && VALUE_FIELD_TYPES.include?(field['type'])

        # A value filled in at send time lives in the field's default_value
        # until the signer submits; after that it is in the signer's values.
        value = s.values[field['uuid']].presence || field['default_value']
        next if value.blank? || field['name'].blank?

        (acc[role] ||= {})[field['name']] = value
      end
    end
  end
end
