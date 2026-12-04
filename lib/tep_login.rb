# frozen_string_literal: true

require 'net/http'

# Typical Contracts: talking to the Typical Evening Pictures login server
# (login.typicaleveningpictures.com), the Hub login every Hub app uses.
module TepLogin
  URL = ENV.fetch('TEP_LOGIN_URL', 'https://login.typicaleveningpictures.com')
  CLIENT_ID = ENV.fetch('TEP_CLIENT_ID', 'tep-default')
  HUB_APP = ENV.fetch('TEP_HUB_APP', 'contracts')
  HUB_URL = 'https://hub.typicaleveningpictures.com'

  # The login server could not be reached or answered with an error.
  class Error < StandardError; end

  # The login server said the token is no good (401/403).
  class Refused < Error; end

  module_function

  # One JSON request to the login server; returns the parsed body.
  def request(klass, path, body: nil, bearer: nil)
    uri = URI.join(URL, path)
    req = klass.new(uri)
    req['Accept'] = 'application/json'
    req['Authorization'] = "Bearer #{bearer}" if bearer

    if body
      req['Content-Type'] = 'application/json'
      req.body = body.to_json
    end

    res = Net::HTTP.start(uri.host, uri.port,
                          use_ssl: uri.scheme == 'https', open_timeout: 5, read_timeout: 10) do |http|
      http.request(req)
    end

    raise Refused, "#{path.split('?').first} answered #{res.code}" if %w[401 403].include?(res.code)
    raise Error, "#{path.split('?').first} answered #{res.code}" unless res.is_a?(Net::HTTPSuccess)

    JSON.parse(res.body.presence || '{}')
  rescue JSON::ParserError, SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => e
    raise Error, "#{path.split('?').first}: #{e.class}"
  end

  # Whether the person behind this token has the Contracts Hub app (admins always do).
  def hub_access?(token)
    request(Net::HTTP::Get, "/api/sso/permissions?app=#{CGI.escape(HUB_APP)}", bearer: token)['hasAccess'] == true
  end
end
