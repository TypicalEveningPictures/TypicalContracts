# frozen_string_literal: true

# Typical Contracts: automatic reminder emails (DocuSeal sells these as Pro).
#
# Settings > Notifications holds up to three reminder delays. Every
# TICK_INTERVAL this job looks at recipients who were emailed a request and
# have not finished, and sends the next reminder once its delay has passed
# since the last email that recipient got (the invitation or the previous
# reminder). Each reminder is recorded as a 'send_reminder_email' event, which
# is both the history shown on the submission and the count of reminders
# already sent, so a restart never sends one twice.
#
# The job schedules its own next run. It is started when Sidekiq starts
# (config/initializers/typical_reminders.rb); a Redis lock makes any second
# chain (for example after a restart with a persisted queue) stop at once.
class SendSubmitterRemindersJob
  include Sidekiq::Job

  sidekiq_options queue: :recurrent, retry: false

  TICK_INTERVAL = 10.minutes
  LOCK_KEY = 'typical_contracts:reminders_tick'
  # Shorter than TICK_INTERVAL so the next run of the same chain always gets it.
  LOCK_TTL = (TICK_INTERVAL - 1.minute).to_i
  MAX_REMINDERS = 3

  def perform
    return unless acquire_tick_lock

    begin
      self.class.send_due_reminders
    ensure
      self.class.perform_in(TICK_INTERVAL.to_i)
    end
  end

  # Sends every reminder that is due now. Returns how many were sent.
  def self.send_due_reminders(now: Time.current)
    sent = 0

    AccountConfig.where(key: AccountConfig::SUBMITTER_REMINDERS).find_each do |config|
      delays = reminder_delays(config.value)

      next if delays.empty?

      pending_submitters(config.account, now - delays.min).find_each do |submitter|
        sent += 1 if maybe_send_reminder(submitter, delays, now)
      rescue StandardError => e
        # One bad recipient (bounced address, deleted template) must not stop the rest.
        Rails.logger.error("[reminders] submitter #{submitter.id}: #{e.class}: #{e.message}")
      end
    end

    sent
  end

  # ['first_duration', ...] values from the settings form, as durations in order.
  def self.reminder_delays(value)
    return [] unless value.is_a?(Hash)

    value.values_at('first_duration', 'second_duration', 'third_duration').filter_map do |key|
      text = AccountConfigs::REMINDER_DURATIONS[key.to_s]

      next if text.blank?

      amount, unit = text.split(' ', 2)
      amount.to_i.public_send(unit)
    end
  end

  # Recipients of this account who were emailed a request at least `sent_before`
  # and are still expected to act.
  def self.pending_submitters(account, sent_before)
    Submitter.joins(:submission)
             .where(account_id: account.id, completed_at: nil, declined_at: nil)
             .where.not(email: [nil, ''])
             .where.not(sent_at: nil)
             .where(sent_at: ..sent_before)
             .where(submissions: { archived_at: nil })
             .where('submissions.expire_at IS NULL OR submissions.expire_at > ?', Time.current)
  end

  def self.maybe_send_reminder(submitter, delays, now)
    return false if submitter.template&.archived_at?
    return false if submitter.viewer?
    return false unless Accounts.can_send_emails?(submitter.account)

    events = SubmissionEvent.where(submitter_id: submitter.id)
    reminders_sent = events.where(event_type: 'send_reminder_email').count

    return false if reminders_sent >= [delays.size, MAX_REMINDERS].min

    last_email_at = events.where(event_type: %w[send_email send_reminder_email]).maximum(:event_timestamp) ||
                    submitter.sent_at

    return false if last_email_at + delays[reminders_sent] > now

    mail = SubmitterMailer.invitation_reminder_email(submitter)
    Submitters::ValidateSending.call(submitter, mail)
    mail.deliver_now!

    SubmissionEvent.create!(submitter:, event_type: 'send_reminder_email')

    true
  end

  private

  def acquire_tick_lock
    Sidekiq.redis { |r| r.call('SET', LOCK_KEY, jid.to_s, 'NX', 'EX', LOCK_TTL) } == 'OK'
  end
end
