#!/bin/sh
# The site's web server (supervisord.conf). The page of starting.conf stays up until PHP answers, and
# only then makes room for the site: a tenth of a second with nobody at the door, and never a 502.
set -eu
until php -r 'exit(@fsockopen("127.0.0.1", 9000) ? 0 : 1);'; do sleep 0.2; done
nginx -c /etc/nginx/starting.conf -s stop 2>/dev/null || true
i=0
while [ -f /run/nginx-starting.pid ] && [ "$i" -lt 50 ]; do i=$((i + 1)); sleep 0.1; done
exec nginx -g 'daemon off;'
