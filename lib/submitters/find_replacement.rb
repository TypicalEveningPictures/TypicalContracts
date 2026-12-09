# frozen_string_literal: true

# Typical Contracts: when an agreement is archived and sent again, the signing
# link in the earlier email should still work. This finds the live signing
# link that replaced an archived one: the newest open submitter with the same
# email, in the same account, on an agreement with the same template name and
# the same set of recipient emails.
module Submitters
  module FindReplacement
    module_function

    # @param submitter [Submitter] the submitter whose link was opened
    # @return [Submitter, nil] the replacement submitter, or nil when none fits
    def call(submitter)
      submission = submitter.submission

      return if submission.nil? || submitter.email.blank?
      return unless submission.archived_at? || submission.template&.archived_at?

      template_name = submission.template&.name
      return if template_name.blank?

      emails = emails_of(submission)

      candidates(submitter).find do |candidate|
        candidate.submission.template&.name == template_name && emails_of(candidate.submission) == emails
      end
    end

    def candidates(submitter)
      Submitter.joins(submission: :template)
               .where(account_id: submitter.account_id)
               .where('LOWER(submitters.email) = ?', submitter.email.downcase)
               .where(completed_at: nil, declined_at: nil)
               .where(submissions: { archived_at: nil })
               .where(templates: { archived_at: nil })
               .where('submitters.created_at > ?', submitter.created_at)
               .where.not(id: submitter.id)
               .preload(submission: %i[template submitters])
               .order(created_at: :desc)
               .limit(20)
    end

    def emails_of(submission)
      submission.submitters.filter_map { |s| s.email&.downcase }.uniq.sort
    end
  end
end
