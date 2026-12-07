# frozen_string_literal: true

module Mcp
  class CreateTemplateController < McpBaseController
    SCHEMA = {
      name: 'create_template',
      title: 'Create Template',
      description: 'Create a document template. Provide a URL to upload a PDF/DOCX file, or provide only a name ' \
                   'to create an empty template and receive an edit URL where the file can be uploaded via the UI.',
      inputSchema: {
        type: 'object',
        properties: {
          name: {
            type: 'string',
            description: 'Template name (used as the template name and required when url is not provided)'
          },
          url: {
            type: 'string',
            description: 'Optional URL of a PDF or DOCX file to upload. If omitted, an empty template is ' \
                         'created and the returned edit_url can be used to upload a file via the UI.'
          },
          file_base64: {
            type: 'string',
            description: 'Optional PDF or DOCX file content, base64-encoded. Use instead of url when the file ' \
                         'is not reachable by a public link.'
          },
          filename: {
            type: 'string',
            description: 'File name for file_base64, e.g. agreement.pdf (default: the template name + .pdf)'
          }
        },
        required: %w[name]
      },
      annotations: {
        readOnlyHint: false,
        destructiveHint: false,
        idempotentHint: false,
        openWorldHint: true
      }
    }.freeze

    MAX_FILE_BYTES = 20.megabytes

    class FileError < StandardError; end

    rescue_from FileError do |e|
      render_tool_error(e.message)
    end

    # rubocop:disable-next Metrics/MethodLength
    def call
      account = current_user.account

      @template = Template.new(
        account:,
        author: current_user,
        folder: account.default_template_folder,
        source: :mcp,
        name: mcp_params['name'].to_s.presence || 'New Template',
        fields: [],
        schema: []
      )

      authorize!(:create, @template)

      Templates.maybe_assign_access(@template)

      upload = nil

      if mcp_params['url'].present? || mcp_params['file_base64'].present?
        content = source_file_content
        # Returned so the caller can check the file arrived intact.
        upload = { bytes: content.bytesize, sha256: Digest::SHA256.hexdigest(content) }

        tempfile = Tempfile.new
        tempfile.binmode
        tempfile.write(content)
        tempfile.rewind

        filename = source_filename

        file = ActionDispatch::Http::UploadedFile.new(
          tempfile:,
          filename:,
          type: Marcel::MimeType.for(tempfile)
        )

        @template.name = mcp_params['name'].presence || File.basename(filename, '.*')
        @template.save!

        documents, = Templates::CreateAttachments.call(@template, { files: [file] }, extract_fields: true)
        schema = documents.map do |doc|
          { attachment_uuid: doc.uuid, name: FilenameUtils.basename(doc.blob[:filename]) }
        end

        if @template.fields.blank?
          @template.fields = Templates::ProcessDocument.normalize_attachment_fields(@template, documents)
        end

        @template.update!(schema:)
      else
        @template.save!
      end

      WebhookUrls.enqueue_events(@template, 'template.created')

      SearchEntries.enqueue_reindex(@template)

      render_tool_result(
        {
          id: @template.id,
          name: @template.name,
          edit_url: edit_template_url(@template)
        }.merge(upload ? { file: upload } : {})
      )
    end

    private

    # The file comes either from a URL or inline as base64 (for files that have no public link).
    def source_file_content
      return DownloadUtils.call(mcp_params['url'], validate: true).body if mcp_params['file_base64'].blank?

      encoded = mcp_params['file_base64'].to_s.sub(/\Adata:[^,]*,/, '').gsub(/\s+/, '')
      raise FileError, 'file_base64 is too large (20 MB at most)' if encoded.bytesize > (MAX_FILE_BYTES * 4 / 3) + 4

      Base64.strict_decode64(encoded)
    rescue ArgumentError => e
      raise FileError, "file_base64 is not valid base64: #{e.message}"
    end

    def source_filename
      if mcp_params['file_base64'].present?
        name = File.basename(mcp_params['filename'].to_s)
        name.presence || "#{mcp_params['name'].presence || 'document'}.pdf"
      else
        File.basename(URI.decode_www_form_component(mcp_params['url']))
      end
    end
  end
end
