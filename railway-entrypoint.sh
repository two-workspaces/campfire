#!/bin/bash
# Railway entrypoint for Campfire. Starts as root only to hand the volume to Campfire's user
# (Railway mounts volumes owned by root), then runs everything as uid 1000. It checks the
# variables, keeps the Web Push keys on the volume, creates the administrator on the first
# boot before the public port opens (so no stranger can reach the first-run wizard), and
# shows a notice page instead of a crash loop when something is wrong.
set -u
cd /rails
export PORT="${PORT:-8080}" HOME=/home/rails
as_rails() { setpriv --reuid=1000 --regid=1000 --clear-groups "$@"; }
notice() { exec setpriv --reuid=1000 --regid=1000 --clear-groups ruby /railway/railway-notice.rb "$1"; }

# Everything Campfire keeps (the SQLite database, uploads, the Web Push keys) is in /rails/storage.
if [ -n "${RAILWAY_ENVIRONMENT:-}" ] && [ "${RAILWAY_VOLUME_MOUNT_PATH:-}" != /rails/storage ]; then
  notice "Campfire keeps its database and files in /rails/storage, and no volume is mounted there (mounted: \"${RAILWAY_VOLUME_MOUNT_PATH:-none}\"). Attach a volume at /rails/storage to the Campfire service; without one every redeploy would erase your chats."
fi
mkdir -p /rails/storage
[ "$(stat -c %u /rails/storage)" = 1000 ] || chown -R 1000:1000 /rails/storage
mkdir -p /rails/storage/railway && chown 1000:1000 /rails/storage/railway && chmod 700 /rails/storage/railway

[ "${#SECRET_KEY_BASE}" -ge 64 ] 2>/dev/null || notice "SECRET_KEY_BASE must be at least 64 characters; it signs sessions. Delete the variable and add it again as \${{secret(128, \"abcdef0123456789\")}}."
for v in WEB_CONCURRENCY JOB_CONCURRENCY; do
  val="${!v:-}"
  case "$val" in
    ''|*[!0-9]*) notice "$v must be a whole number (0–16). It is \"$val\"." ;;
  esac
  [ "$val" -le 16 ] || notice "$v is $val; keep it at 16 or below (each one is a process using memory)."
done
[ -z "${TLS_DOMAIN:-}" ] || notice "TLS_DOMAIN is set, which makes Campfire try to get its own certificate on port 443. Railway already serves your domain over HTTPS: delete TLS_DOMAIN."

# Web Push keys: the variables when both are set, otherwise a pair generated on the first boot
# and kept on the volume (changing them would drop every browser's notification subscription).
if [ -z "${VAPID_PRIVATE_KEY:-}" ] || [ -z "${VAPID_PUBLIC_KEY:-}" ]; then
  keys=/rails/storage/railway/vapid.env
  if [ ! -s "$keys" ]; then
    as_rails ruby script/admin/generate-secrets | grep '^VAPID_' > "$keys.tmp" && [ "$(wc -l < "$keys.tmp")" = 2 ] \
      || notice "Generating the Web Push keys failed; the deploy logs show why."
    chown 1000:1000 "$keys.tmp" && chmod 600 "$keys.tmp" && mv "$keys.tmp" "$keys"
    echo "railway: generated Web Push keys, kept in $keys"
  fi
  set -a; . "$keys"; set +a
fi

# Migrations, then the administrator on a fresh database. Redis runs for the setup only, since
# creating the first room broadcasts through it; bin/boot starts its own afterwards.
as_rails ./bin/rails db:prepare || notice "Preparing the database failed; the deploy logs show why."
setpriv --reuid=1000 --regid=1000 --clear-groups redis-server config/redis.conf --bind 127.0.0.1 >/dev/null &
redis_pid=$!
for _ in $(seq 50); do redis-cli -p 6379 ping >/dev/null 2>&1 && break; sleep 0.2; done
msg="$(as_rails ./bin/rails runner /railway/railway-setup.rb)"
rc=$?
redis-cli -p 6379 shutdown nosave >/dev/null 2>&1 || kill "$redis_pid" 2>/dev/null
wait "$redis_pid" 2>/dev/null
case $rc in
  0) echo "$msg" ;;
  2) notice "$msg" ;;
  *) echo "$msg"; notice "Campfire's first-boot setup failed; the deploy logs show why." ;;
esac

# With JOB_CONCURRENCY=0 the jobs run inside the web process (see 00_railway.rb), so bin/boot
# starts no Resque workers. Upstream's Procfile is kept as Procfile.upstream.
if [ "$JOB_CONCURRENCY" = 0 ]; then
  grep -v '^workers:' Procfile.upstream > Procfile
else
  cp Procfile.upstream Procfile
fi

# Thruster takes the public port and runs Rails on 3000 behind it. Railway terminates HTTPS,
# so Campfire's own certificate handling stays off (no TLS_DOMAIN) while it still treats
# requests as HTTPS (secure cookies, no redirect loop).
export HTTP_PORT="$PORT"
if [ "${RAILWAY_MEMLOG:-}" = 1 ]; then  # TEMP debug: real memory per process
  ( while sleep 3; do
      cg=/sys/fs/cgroup; a=$(awk '/^anon /{print int($2/1048576)}' $cg/memory.stat); f=$(awk '/^file /{print int($2/1048576)}' $cg/memory.stat)
      o=$(awk '/^oom_kill /{print $2}' $cg/memory.events 2>/dev/null)
      top=$(for s in /proc/[0-9]*/status; do awk '/^Name:/{n=$2} /^Pid:/{p=$2} /^VmRSS:/{printf "%s/%s=%dM ", n, p, $2/1024}' "$s" 2>/dev/null; done)
      echo "memlog anon=${a}M file=${f}M oom_kill=$o $top"
    done ) &
fi
echo "railway: starting Campfire on port $PORT (web processes: $WEB_CONCURRENCY, job workers: $([ "$JOB_CONCURRENCY" = 0 ] && echo "none, jobs run in the web process" || echo "$JOB_CONCURRENCY"))"
exec setpriv --reuid=1000 --regid=1000 --clear-groups "$@"
