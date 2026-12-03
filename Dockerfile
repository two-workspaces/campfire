# Campfire's own image (basecamp/once-campfire), pinned to a release. The wrapper adds the
# Railway entrypoint: the administrator created from variables on the first boot (before the
# public port opens, so no stranger can take the first-run wizard), Web Push keys generated
# once and kept on the volume, worker counts sized for small plans, the client's real address
# behind Railway's proxy, and a notice page instead of a crash loop when a variable is wrong.
FROM ghcr.io/basecamp/once-campfire:1.6.0

USER root
WORKDIR /rails

# Upstream sizes the job pool from the CPU count alone (half the CPUs), and Railway shows
# a container many CPUs, so a 0.5 GB service would start several Resque workers and run out
# of memory. Read JOB_CONCURRENCY instead. The build fails if upstream changes the file, so
# the override is never applied to something it wasn't written for.
RUN grep -qx 'default: <%= (Concurrent.available_processor_count \* 0.5).ceil %>' config/resque-pool.yml \
 && printf '%s\n' 'default: <%= Integer(ENV.fetch("JOB_CONCURRENCY", "1")) %>' > config/resque-pool.yml

COPY railway-proxies.rb config/initializers/railway_proxies.rb
COPY --chmod=0755 railway-entrypoint.sh /railway/railway-entrypoint.sh
COPY railway-setup.rb railway-notice.rb /railway/

ENTRYPOINT ["/railway/railway-entrypoint.sh"]
CMD ["bin/boot"]
