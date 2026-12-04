# frozen_string_literal: true

RSpec.describe SendSubmitterRemindersJob do
  let(:account) { create(:account) }
  let(:user) { create(:user, account:) }
  let(:template) { create(:template, account:, author: user) }
  let(:submission) { create(:submission, :with_submitters, template:, created_by_user: user) }
  let(:submitter) { submission.submitters.first }

  before do
    allow(Accounts).to receive(:can_send_emails?).and_return(true)
    ActionMailer::Base.deliveries.clear

    create(:account_config, account:, key: AccountConfig::SUBMITTER_REMINDERS,
                            value: { 'first_duration' => 'twenty_four_hours', 'second_duration' => 'two_days' })
  end

  def reminders_sent
    SubmissionEvent.where(submitter:, event_type: 'send_reminder_email').count
  end

  it 'reads the delays from the settings form' do
    delays = described_class.reminder_delays('first_duration' => 'one_hour', 'third_duration' => 'three_days')

    expect(delays).to eq([1.hour, 3.days])
  end

  it 'sends nothing before the first delay has passed' do
    submitter.update!(sent_at: 2.hours.ago)

    expect(described_class.send_due_reminders).to eq(0)
    expect(ActionMailer::Base.deliveries).to be_empty
  end

  it 'sends the first reminder once its delay has passed, and only once' do
    submitter.update!(sent_at: 25.hours.ago)

    expect(described_class.send_due_reminders).to eq(1)
    expect(described_class.send_due_reminders).to eq(0)
    expect(reminders_sent).to eq(1)
    expect(ActionMailer::Base.deliveries.last.to).to eq([submitter.email])
  end

  it 'counts the second reminder from the first one and stops after the last' do
    submitter.update!(sent_at: 10.days.ago)
    create(:submission_event, submission:, submitter:, event_type: 'send_reminder_email',
                              event_timestamp: 3.days.ago)

    expect(described_class.send_due_reminders).to eq(1)
    expect(reminders_sent).to eq(2)
    expect(described_class.send_due_reminders(now: 10.days.from_now)).to eq(0)
  end

  it 'skips recipients who have finished or declined' do
    submitter.update!(sent_at: 3.days.ago, completed_at: Time.current)

    expect(described_class.send_due_reminders).to eq(0)
  end

  it 'skips requests that were archived' do
    submitter.update!(sent_at: 3.days.ago)
    submission.update!(archived_at: Time.current)

    expect(described_class.send_due_reminders).to eq(0)
  end
end
