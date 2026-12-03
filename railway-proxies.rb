# Railway's edge reaches the app from 100.64.0.0/10, which Rails doesn't count as a proxy,
# so request.remote_ip would be the edge's address for everyone. Campfire bans users by
# IP and limits sign-in attempts per IP: one ban would then lock out the whole team, and
# ten wrong passwords from anyone would block every sign-in for three minutes. Trusting
# that range makes remote_ip the visitor's address from X-Forwarded-For.
require "ipaddr"

Rails.application.config.action_dispatch.trusted_proxies =
  ActionDispatch::RemoteIp::TRUSTED_PROXIES + [ IPAddr.new("100.64.0.0/10") ]
