# frozen_string_literal: true

# Typical Contracts: people come from the Hub (TEP) login. They are matched to
# users by email; anyone with the `contracts` Hub grant who has no user yet
# gets one, in the single account. The Hub owns the name, so it is copied on
# every sign-in. Used by the web sign-in (TepAuthController) and by MCP
# calls that arrive with a Hub token (Mcp::McpBaseController).
module TypicalUsers
  module_function

  def find_or_create(email, name)
    email = email.to_s.strip.downcase
    first_name, last_name = name.to_s.strip.split(/\s+/, 2)
    user = User.where('LOWER(email) = ?', email).first

    if user
      user.update!(first_name: first_name.to_s, last_name: last_name.to_s) if first_name.present?

      return user
    end

    Account.order(:id).first.users.create!(
      email:, first_name: first_name.to_s, last_name: last_name.to_s,
      role: User::ADMIN_ROLE,
      # Never used to sign in: there is no password form. Devise needs one.
      password: SecureRandom.base58(40)
    )
  end
end
