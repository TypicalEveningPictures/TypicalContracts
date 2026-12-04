# frozen_string_literal: true

# Typical Contracts: the company logo shown on signing pages (DocuSeal sells
# this as Pro). The image is an ActiveStorage attachment named 'logo' on the
# account; an AccountConfig holds the uuid of the current one, the same way a
# user's saved signature is kept (UserConfigs.load_signature).
module AccountLogos
  CONTENT_TYPES = %w[image/png image/jpeg image/webp].freeze
  MAX_BYTES = 5.megabytes

  class InvalidLogo < StandardError; end

  module_function

  def load(account)
    return if account.blank?

    uuid = account.account_configs.find_by(key: AccountConfig::COMPANY_LOGO_KEY)&.value

    ActiveStorage::Attachment.find_by(uuid:, record: account, name: 'logo') if uuid.present?
  end

  # A long-lived signed path to the image, or nil when there is no logo.
  def path(account)
    attachment = load(account)

    ActiveStorage::Blob.proxy_path(attachment.blob) if attachment
  end

  def save!(account, file)
    raise InvalidLogo, 'Choose a PNG, JPEG or WebP image.' unless CONTENT_TYPES.include?(file.content_type)
    raise InvalidLogo, 'The logo must be 5 MB or smaller.' if file.size > MAX_BYTES

    blob = ActiveStorage::Blob.create_and_upload!(io: file.open, filename: file.original_filename,
                                                  content_type: file.content_type)
    attachment = ActiveStorage::Attachment.create!(blob:, name: 'logo', record: account)

    config = account.account_configs.find_or_initialize_by(key: AccountConfig::COMPANY_LOGO_KEY)
    config.update!(value: attachment.uuid)

    attachment
  end

  def remove!(account)
    account.account_configs.where(key: AccountConfig::COMPANY_LOGO_KEY).destroy_all
  end
end
