# frozen_string_literal: true

# Tells the Glow API which signers changed (sent, signed, declined, archived),
# so their Slate signing tasks can be made or closed. Only slugs are sent; the
# Glow API reads the facts back from GET /s/:slug/status. See TypicalGlowSync.
class TypicalGlowNotifyJob
  include Sidekiq::Job

  sidekiq_options queue: :webhooks, retry: 8

  TIMEOUT_SECONDS = 15

  def perform(params = {})
    url = TypicalGlowSync.events_url
    slugs = Array(params['slugs']).compact_blank

    return if url.blank? || slugs.empty?

    resp = Faraday.post(url) do |req|
      req.headers['Content-Type'] = 'application/json'
      req.headers['User-Agent'] = 'Typical Contracts'
      req.options.timeout = TIMEOUT_SECONDS
      req.options.open_timeout = TIMEOUT_SECONDS
      req.body = { slugs: }.to_json
    end

    # Most 4xx answers will not get better by retrying. 404 (the Glow route not
    # deployed yet) and 429 do, and so does any 5xx.
    raise "Glow API answered #{resp.status}" if resp.status >= 500 || [404, 429].include?(resp.status)
  end
end
