# Run with `bin/rails runner` before the public port opens. On the first boot it creates the
# administrator from ADMIN_EMAIL / ADMIN_PASSWORD / ADMIN_NAME the same way Campfire's
# first-run wizard does, so the wizard is closed before anyone can reach it. Later boots
# leave the account alone. Exit 2 with a message on stdout means "show it on the notice page".

def refuse(message)
  puts message
  exit 2
end

if Account.any?
  puts "railway: account exists, administrator not touched"
  exit 0
end

email    = ENV["ADMIN_EMAIL"].to_s.strip
password = ENV["ADMIN_PASSWORD"].to_s
name     = ENV["ADMIN_NAME"].to_s.strip
name     = "Admin" if name.empty?

refuse "ADMIN_EMAIL must be an email address (you sign in with it). It is \"#{email}\"." unless email.match?(/\A[^@\s]+@[^@\s]+\.[^@\s]+\z/)
refuse "ADMIN_PASSWORD must be at least 12 characters. Set it on the Campfire service, or delete it and add it again as ${{secret(24)}}." if password.length < 12

FirstRun.create!(name: name, email_address: email, password: password)
puts "railway: created the administrator #{email} and the room \"#{FirstRun::FIRST_ROOM_NAME}\""
