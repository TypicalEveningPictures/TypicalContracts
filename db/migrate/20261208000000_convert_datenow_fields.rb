# frozen_string_literal: true

# PDF tag import stored "Date signed" fields with the raw builder type
# "datenow", which the signing form cannot show or fill. Convert them to what
# the builder makes from that button: a read-only date field with the value
# "{{date}}", stamped with the signing date on completion.
#
# Signers who already completed with such a field get their own completion
# date as its value, and their result PDF is dropped so it is regenerated
# (lazily, by Submissions::EnsureResultGenerated) with the date on it.
class ConvertDatenowFields < ActiveRecord::Migration[8.1]
  # Convert every "datenow" field in a field list. Returns the uuids changed.
  def self.convert!(fields)
    return [] unless fields.is_a?(Array)

    fields.filter_map do |field|
      next unless field.is_a?(Hash) && field['type'] == 'datenow'

      field['type'] = 'date'
      field['readonly'] = true
      field['default_value'] = '{{date}}'

      field['uuid']
    end
  end

  def up
    Template.where('fields LIKE ?', '%"datenow"%').find_each do |template|
      fields = template.fields
      next if self.class.convert!(fields).empty?

      template.update_columns(fields: fields)
    end

    Submission.where('template_fields LIKE ?', '%"datenow"%').find_each do |submission|
      fields = submission.template_fields
      next if self.class.convert!(fields).empty?

      submission.update_columns(template_fields: fields)
      backfill_completed_submitters(submission, fields)
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def backfill_completed_submitters(submission, fields)
    submission.submitters.where.not(completed_at: nil).find_each do |submitter|
      date_fields = fields.select do |f|
        f['submitter_uuid'] == submitter.uuid && f['type'] == 'date' && f['default_value'] == '{{date}}'
      end

      missing = date_fields.reject { |f| submitter.values[f['uuid']].present? }
      next if missing.empty?

      timezone = submitter.account&.timezone.presence || Time.zone.name
      signed_on = submitter.completed_at.in_time_zone(timezone).to_date.to_s

      values = submitter.values.merge(missing.to_h { |f| [f['uuid'], signed_on] })
      submitter.update_columns(values: values)

      # Regenerate this signer's result PDF with the date on it.
      LockEvent.where(key: ['result_attachments', submitter.id].join(':')).delete_all
      submitter.documents.each(&:purge)
    end
  end
end
