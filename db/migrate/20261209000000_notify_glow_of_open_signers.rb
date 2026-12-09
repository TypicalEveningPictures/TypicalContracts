# frozen_string_literal: true

# Typical Contracts: Slate signing tasks start with this release. Tell the
# Glow API about every agreement already out for signing (and every signed
# one, so its numbers are known), so those people get their tasks too.
# Nothing in this database changes; it only queues notices (TypicalGlowSync).
class NotifyGlowOfOpenSigners < ActiveRecord::Migration[8.1]
  def up
    return if TypicalGlowSync.events_url.blank?

    Submitter.joins(:submission)
             .where(submissions: { archived_at: nil })
             .pluck(:slug)
             .each_slice(50) { |slugs| TypicalGlowSync.notify(slugs) }
  end

  def down; end
end
