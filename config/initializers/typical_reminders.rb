# frozen_string_literal: true

# Typical Contracts: start the reminder emails' self-scheduling job whenever
# Sidekiq starts, embedded in Puma (lib/puma/plugin/sidekiq_embed.rb runs the
# :sidekiq_config hooks) or as its own process.
start_reminders = -> { SendSubmitterRemindersJob.perform_in(1.minute.to_i) }

ActiveSupport.on_load(:sidekiq_config) do |config|
  config.on(:startup) { start_reminders.call }
end

Sidekiq.configure_server do |config|
  config.on(:startup) { start_reminders.call }
end
