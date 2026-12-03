# Loaded first among Campfire's initializers (config/initializers/00_railway.rb).

# Rake tasks boot Rails without eager loading, and Campfire's own initializers then load
# Active Record and friends early, which makes Rails log a 15-line warning with a full
# backtrace for each component on every `db:prepare` (about 650 lines per boot, enough to
# hit Railway's 500 lines/s log limit and drop real messages). The warning is advice for
# Campfire's developers, not for whoever runs it, so stay quiet.
Rails.application.config.action_on_early_load_hook = false

# Rails turns YJIT on in production. Its compiled code takes tens of MB in each Ruby process
# (web, job manager, job worker), and with it on, the web process was OOM-killed under a
# 0.5 GB limit while it resized an image and served pages at the same time. Off unless
# YJIT=true, for plans with memory to spare.
Rails.application.config.yjit = ENV["YJIT"].to_s.strip.downcase == "true"

# JOB_CONCURRENCY=0 runs Campfire's background jobs (push notifications, bot webhooks,
# unread badges, room deletion) on two threads inside the web process instead of in Resque
# workers. The Resque pool manager and its worker each load the whole app (about 170 MB
# together at idle), which is a third of a 0.5 GB plan. Trade-off: jobs still queued when
# the service restarts are dropped, which for these jobs means a missed notification.
if ENV["JOB_CONCURRENCY"].to_s.strip == "0"
  ActiveSupport.on_load(:active_job) do
    self.queue_adapter = ActiveJob::QueueAdapters::AsyncAdapter.new(min_threads: 1, max_threads: 2)
  end
end

# Behind Railway, X-Forwarded-For reads "visitor, edge node", so Rails took the edge node
# (152.233.43.x) as everyone's address. Campfire bans users by IP and limits sign-in attempts
# per IP: one ban would lock out the whole team, and ten wrong passwords from anyone would
# block every sign-in for three minutes. Railway's edge also sets X-Real-IP to the visitor's
# address and overwrites any value a client sends, so use that as the forwarded address.
# Thruster, the only direct peer, is on 127.0.0.1, which Rails already trusts.
class RailwayRealIp
  def initialize(app)
    @app = app
  end

  def call(env)
    real_ip = env["HTTP_X_REAL_IP"].to_s.strip
    env["HTTP_X_FORWARDED_FOR"] = real_ip unless real_ip.empty?
    @app.call(env)
  end
end

Rails.application.config.middleware.insert_before ActionDispatch::RemoteIp, RailwayRealIp
