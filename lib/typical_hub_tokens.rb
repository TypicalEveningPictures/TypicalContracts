# frozen_string_literal: true

# Typical Contracts: MCP calls signed with a Hub (TEP) token instead of an
# MCP token of Contracts' own. This is how the Glow MCP reaches Contracts: it
# forwards the person's own Hub token, so their Hub login is their access and
# there is no second MCP to connect or token to make.
#
# The login server checks the token and the `contracts` Hub grant; the answer
# is remembered for a minute so a burst of tool calls costs one round trip.
module TypicalHubTokens
  CACHE_TTL = 1.minute

  module_function

  # The user for a Hub token, or nil when the token is refused or the person
  # does not have Contracts. Raises TepLogin::Error when the login server
  # cannot answer.
  def user_for(token)
    return if token.blank? || token.count('.') != 2

    key = "typical_hub_token:#{Digest::SHA256.hexdigest(token)}"
    user_id = Rails.cache.read(key)

    return User.active.find_by(id: user_id) if user_id

    user = lookup(token)
    Rails.cache.write(key, user.id, expires_in: CACHE_TTL) if user

    user
  end

  def lookup(token)
    identity = TepLogin.request(Net::HTTP::Get, '/api/sso/verify', bearer: token)
    profile = identity['user'] || {}

    return if identity['valid'] == false || profile['email'].blank?
    return unless TepLogin.hub_access?(token)

    user = TypicalUsers.find_or_create(profile['email'], profile['name'])

    user if user.active_for_authentication?
  rescue TepLogin::Refused
    nil
  end
end
