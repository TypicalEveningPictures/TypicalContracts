# frozen_string_literal: true

module Templates
  module ProcessDocument
    DPI = 200
    FORMAT = '.png'
    PREVIEW_FORMAT = '.jpg'
    ATTACHMENT_NAME = 'preview_images'

    PDF_CONTENT_TYPE = 'application/pdf'
    CONCURRENCY = 2
    Q = 95
    JPEG_Q = ENV.fetch('PAGE_QUALITY', '35').to_i
    MAX_WIDTH = 1400
    MAX_NUMBER_OF_PAGES_PROCESSED = 15
    MAX_FLATTEN_FILE_SIZE = 20.megabytes
    GENERATE_PREVIEW_SIZE_LIMIT = 50.megabytes
    US_LETTER_SIZE = { 'width' => MAX_WIDTH, 'height' => 1812 }.freeze

    module_function

    def call(attachment, data, extract_fields: false, max_pages: MAX_NUMBER_OF_PAGES_PROCESSED, doc: nil)
      if attachment.content_type == PDF_CONTENT_TYPE
        if extract_fields && data.size < MAX_FLATTEN_FILE_SIZE
          fields = Templates::FindPdfiumAcroFields.call(attachment, doc, data)
        end

        generate_pdf_preview_images(attachment, data, max_pages:, doc:)

        attachment.metadata['pdf']['fields'] = fields if fields
      elsif attachment.image?
        generate_preview_image(attachment, data)
      end

      attachment
    end

    def process(attachment, data, doc:, extract_fields: false)
      if attachment.content_type == PDF_CONTENT_TYPE && extract_fields && data.size < MAX_FLATTEN_FILE_SIZE
        fields = Templates::FindPdfiumAcroFields.call(attachment, doc, data)
      end

      attachment.metadata['pdf'] ||= {}
      attachment.metadata['pdf']['number_of_pages'] = doc.page_count
      attachment.metadata['pdf']['fields'] = fields if fields

      attachment
    end

    def generate_preview_image(attachment, data)
      ActiveStorage::Attachment.where(name: ATTACHMENT_NAME, record: attachment).destroy_all

      image = ImageUtils.load_vips(data, content_type: attachment.content_type, autorot: true)
      image = image.resize(MAX_WIDTH / image.width.to_f)

      bitdepth = 2**image.stats.to_a[1..3].pluck(2).uniq.size

      io = StringIO.new(image.write_to_buffer(FORMAT, compression: 6, filter: 0, bitdepth:,
                                                      palette: true, Q: Q, dither: 0, strip: true))

      ActiveStorage::Attachment.create!(
        blob: ActiveStorage::Blob.create_and_upload!(
          io:, filename: "0#{FORMAT}",
          metadata: { analyzed: true, identified: true, width: image.width, height: image.height }
        ),
        name: ATTACHMENT_NAME,
        record: attachment
      )
    end

    def generate_pdf_preview_images(attachment, data, doc:, max_pages: MAX_NUMBER_OF_PAGES_PROCESSED)
      ActiveStorage::Attachment.where(name: ATTACHMENT_NAME, record: attachment).destroy_all

      number_of_pages = doc.page_count

      attachment.metadata['pdf'] ||= {}
      attachment.metadata['pdf']['number_of_pages'] = number_of_pages

      ApplicationRecord.no_touching do
        attachment.save!
      end

      max_pages_to_process = data.size < GENERATE_PREVIEW_SIZE_LIMIT ? max_pages : 1

      generate_document_preview_images(attachment, 0..[number_of_pages - 1, max_pages_to_process].min, doc:)
    end

    def generate_document_preview_images(attachment, range, doc:, concurrency: CONCURRENCY)
      flatten_pages = doc.form?

      pool = Concurrent::FixedThreadPool.new(concurrency)

      blobs =
        range.each_slice(concurrency).flat_map do |page_numbers|
          promises =
            page_numbers.map do |page_number|
              doc_page = doc.get_page(page_number)

              hide_placeholder_widgets(doc_page, hide_empty: !flatten_pages)
              doc_page.flatten if flatten_pages

              bytes, width, height = doc_page.render_to_bitmap(width: MAX_WIDTH)

              image = Vips::Image.new_from_memory_copy(bytes, width, height, 4, :uchar)

              Concurrent::Promise.execute(executor: pool) { build_and_upload_blob(image, page_number) }
            ensure
              doc_page&.close
            end

          Concurrent::Promise.zip(*promises).value!
        end

      blobs.each do |blob|
        next unless blob

        ApplicationRecord.no_touching do
          ActiveStorage::Attachment.create!(
            blob:,
            name: ATTACHMENT_NAME,
            record: attachment
          )
        end
      end
    ensure
      pool&.kill
    end

    def hide_placeholder_widgets(page, hide_empty: true)
      page.annotations.each do |annotation|
        next unless annotation.widget?

        page.with_annotation(annotation.index) do |handle|
          next if handle.field_type != Pdfium::FPDF_FORMFIELD_COMBOBOX

          value = handle.field_value.to_s

          if value.blank?
            next unless hide_empty
          elsif handle.option_labels.blank? ||
                !value.match?(FindPdfiumAcroFields::SELECT_PLACEHOLDER_REGEXP)
            next
          end

          handle.hide!
        end
      end
    end

    def build_and_upload_blob(image, page_number, format = FORMAT)
      image = image.copy(interpretation: :srgb)

      data =
        if format == FORMAT
          bitdepth = 2**image.stats.to_a[1..3].pluck(2).uniq.size

          image.write_to_buffer(format, compression: 6, filter: 0, bitdepth:,
                                        palette: true, Q: Q, dither: 0)
        else
          image.write_to_buffer(format, interlace: true, Q: JPEG_Q)
        end

      blob = ActiveStorage::Blob.new(
        filename: "#{page_number}#{format}",
        metadata: { analyzed: true, identified: true, width: image.width, height: image.height }
      )

      blob.upload(StringIO.new(data))

      blob
    end

    def normalize_attachment_fields(template, attachments = template.documents)
      attachments.flat_map do |a|
        pdf_fields = a.metadata['pdf'].delete('fields').to_a if a.metadata['pdf'].present?

        next [] if pdf_fields.blank?

        assign_field_roles(template, pdf_fields)

        pdf_fields
      end
    end

    # Typical Contracts: a PDF form field named "[Role] Field name" goes to the
    # signing role "Role" (created when the template has no such role yet) and
    # is saved as "Field name". Untagged fields go to the first role, as before.
    # When every field is tagged and the template still has only its default
    # role, the roles become exactly the tagged ones, in the order they first
    # appear, so no unused default role is left behind.
    ROLE_TAG_REGEXP = /\A\[(?<role>[^\]]{1,60})\]\s*(?<name>.*)\z/m

    def assign_field_roles(template, pdf_fields)
      submitters = template.submitters.map { |s| s.to_h.stringify_keys }
      tagged = pdf_fields.map { |f| f['name'].to_s.match(ROLE_TAG_REGEXP) }

      only_default_role = submitters.size == 1 && submitters.first['name'].to_s == I18n.t(:first_party)

      submitters = [] if only_default_role && tagged.any? && tagged.all?

      pdf_fields.zip(tagged).each do |field, match|
        if match
          role = match[:role].strip
          submitter = submitters.find { |s| s['name'].to_s.casecmp?(role) }
          submitter ||= { 'name' => role, 'uuid' => SecureRandom.uuid }.tap { |s| submitters << s }

          field['name'] = match[:name].strip
          field['submitter_uuid'] = submitter['uuid']

          apply_tagged_field_type(field)
        else
          field['submitter_uuid'] = submitters.first['uuid']
        end
      end

      template.submitters = submitters
    end

    # A tagged text field named "Signature" becomes a signature field and one
    # named "Date signed" is stamped with the signing date: a read-only date
    # field whose value is "{{date}}", the same field the builder makes from
    # its "Date signed" button. Other tagged text fields hold multi-line
    # values, so they are top-aligned at 10 pt.
    def apply_tagged_field_type(field)
      return unless field['type'] == 'text'

      case field['name']
      when /\Asignature\z/i
        field['type'] = 'signature'
        field.delete('preferences')
      when /\Adate signed\z/i
        field['type'] = 'date'
        field['readonly'] = true
        field['default_value'] = '{{date}}'
        field.delete('preferences')
      else
        field['preferences'] = (field['preferences'] || {}).merge('valign' => 'top', 'font_size' => 10)
      end
    end

    def generate_pdf_preview_from_io(attachment, io, page_number)
      doc = Pdfium::Document.open_io(io)

      doc_page = doc.get_page(page_number)

      bytes, width, height = doc_page.render_to_bitmap(width: MAX_WIDTH)

      doc_page.close

      image = Vips::Image.new_from_memory_copy(bytes, width, height, 4, :uchar)

      blob = build_and_upload_blob(image, page_number, PREVIEW_FORMAT)

      ApplicationRecord.no_touching do
        ActiveStorage::Attachment.create!(
          blob: blob,
          name: ATTACHMENT_NAME,
          record: attachment
        )
      end
    ensure
      doc&.close
    end
  end
end
