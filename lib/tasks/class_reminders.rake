namespace :class_reminders do
  desc "Create local Web Push keys without printing secrets"
  task setup: :environment do
    abort "Configure VAPID_PUBLIC_KEY and VAPID_PRIVATE_KEY in production instead." if Rails.env.production?
    if PushSubscription.configured?
      puts "Web Push keys already configured."
    else
      key = WebPush.generate_key
      File.open(Rails.root.join(".env.local"), File::WRONLY | File::APPEND | File::CREAT, 0o600) do |file|
        file.write("\nVAPID_PUBLIC_KEY=#{key.public_key}\nVAPID_PRIVATE_KEY=#{key.private_key}\n")
      end
      puts "Local Web Push keys saved. Restart the app to load them."
    end
  end

  desc "Run class reminders locally (production uses Solid Queue recurring jobs)"
  task work: :environment do
    abort "Configure Web Push keys first." unless PushSubscription.configured?
    loop do
      ClassRemindersJob.perform_now
      sleep 60
    end
  end
end
