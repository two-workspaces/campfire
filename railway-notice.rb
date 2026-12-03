# Shows one message on every path with a 200, so a wrong variable gives a page saying what
# to fix (and a deploy that settles) instead of a crash loop. The same text goes to the logs.
require "socket"
require "cgi"

msg = ARGV[0].to_s.empty? ? "Campfire is not configured." : ARGV[0]
$stderr.puts "railway: #{msg}"
page = <<~HTML
  <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
  <title>Campfire needs a fix</title><body style="font:16px/1.5 system-ui,sans-serif;max-width:40em;margin:4em auto;padding:0 1em">
  <h1>Campfire needs a fix before it can start</h1><p>#{CGI.escapeHTML(msg)}</p>
  <p>Change the variable on the Campfire service in Railway; it redeploys by itself.</p>
HTML
response = "HTTP/1.1 200 OK\r\ncontent-type: text/html; charset=utf-8\r\ncache-control: no-store\r\n" \
           "content-length: #{page.bytesize}\r\nconnection: close\r\n\r\n#{page}"

server = TCPServer.new("::", Integer(ENV.fetch("PORT", "8080")))  # dual-stack: IPv4 and IPv6
Signal.trap("TERM") { exit }
loop do
  client = server.accept
  Thread.new(client) do |c|
    c.readpartial(16_384) rescue nil
    c.write(response) rescue nil
  ensure
    c.close rescue nil
  end
end
