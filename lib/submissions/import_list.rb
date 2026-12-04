# frozen_string_literal: true

require 'csv'

module Submissions
  # Typical Contracts: bulk send from a spreadsheet (DocuSeal sells this as Pro).
  #
  # Each CSV row becomes one submission. Columns are matched to the template's
  # recipients by name, ignoring case and spaces/underscores:
  #
  #   one recipient:        email, name, phone, <field name>...
  #   several recipients:   "<Role> Email", "<Role> Name", "<Role> Phone",
  #                         "<Role> <Field name>"...
  #
  # A column whose name is a field of that recipient pre-fills the field.
  # Rows with no email for any recipient are skipped and counted.
  module ImportList
    MAX_ROWS = 1000
    MAX_BYTES = 5.megabytes

    InvalidList = Class.new(StandardError)

    Result = Struct.new(:submissions_attrs, :skipped_rows, keyword_init: true)

    module_function

    def call(template, csv_text)
      raise InvalidList, 'The file is empty.' if csv_text.blank?
      raise InvalidList, 'The file is larger than 5 MB.' if csv_text.bytesize > MAX_BYTES

      rows = parse(csv_text)

      raise InvalidList, 'The file has no rows under its header.' if rows.empty?
      raise InvalidList, "The file has more than #{MAX_ROWS} rows." if rows.size > MAX_ROWS

      roles = recipients(template)
      submissions_attrs = []
      skipped = 0

      rows.each do |row|
        submitters = roles.filter_map { |role| build_submitter(template, role, row, single: roles.one?) }

        if submitters.any? { |s| s[:email].present? }
          # Indifferent keys: Submissions.create_from_submitters reads both 'email' and :submitters.
          submissions_attrs << { submitters: }.with_indifferent_access
        else
          skipped += 1
        end
      end

      raise InvalidList, 'No row has an email column that matches a recipient.' if submissions_attrs.empty?

      Result.new(submissions_attrs:, skipped_rows: skipped)
    end

    def parse(csv_text)
      text = csv_text.dup.force_encoding('UTF-8').delete_prefix("\uFEFF")
      separator = text.lines.first.to_s.count(';') > text.lines.first.to_s.count(',') ? ';' : ','

      CSV.parse(text, headers: true, col_sep: separator).map do |row|
        row.to_h.each_with_object({}) do |(key, value), acc|
          acc[normalize(key)] = value.to_s.strip if key.present?
        end
      end
    rescue CSV::MalformedCSVError => e
      raise InvalidList, "The file is not a readable CSV: #{e.message}"
    end

    def normalize(text)
      text.to_s.downcase.gsub(/[^[:alnum:]]+/, '')
    end

    # Recipients that are invited directly (not by another recipient).
    def recipients(template)
      template.submitters.reject do |s|
        s['invite_by_uuid'].present? || s['optional_invite_by_uuid'].present? || s['invite_via_field_uuid'].present?
      end
    end

    def build_submitter(template, role, row, single:)
      prefixes = [normalize(role['name'])]
      prefixes << '' if single

      lookup = ->(key) { prefixes.lazy.map { |p| row[p + key] }.find(&:present?) }

      values = {}

      template.fields.each do |field|
        next if field['submitter_uuid'] != role['uuid'] || field['name'].blank?

        value = lookup.call(normalize(field['name']))
        values[field['name']] = value if value.present?
      end

      attrs = { email: lookup.call('email'), name: lookup.call('name'),
                phone: lookup.call('phone'), values: }.compact_blank

      attrs.present? ? attrs.merge(uuid: role['uuid']).with_indifferent_access : nil
    end
  end
end
