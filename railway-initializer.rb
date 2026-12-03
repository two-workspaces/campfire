# Loaded first among Campfire's initializers (config/initializers/00_railway.rb).

# Rake tasks boot Rails without eager loading, and Campfire's own initializers then load
# Active Record and friends early, which makes Rails log a 15-line warning with a full
# backtrace for each component on every `db:prepare` (about 650 lines per boot, enough to
# hit Railway's 500 lines/s log limit and drop real messages). The warning is advice for
# Campfire's developers, not for whoever runs it, so stay quiet.
Rails.application.config.action_on_early_load_hook = false

# Railway's edge reaches the app from 100.64.0.0/10, which Rails doesn't count as a proxy,
# so request.remote_ip would be the edge's address for everyone. Campfire bans users by
# IP and limits sign-in attempts per IP: one ban would then lock out the whole team, and
# ten wrong passwords from anyone would block every sign-in for three minutes. Trusting
# that range makes remote_ip the visitor's address from X-Forwarded-For.
require "ipaddr"

Rails.application.config.action_dispatch.trusted_proxies =
  ActionDispatch::RemoteIp::TRUSTED_PROXIES + [ IPAddr.new("100.64.0.0/10") ]
