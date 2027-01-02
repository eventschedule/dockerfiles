#!/bin/sh
# Settings, key, database, then the app. The only setting an install must give is DB_PASSWORD, and
# APP_URL once it is reached at anything but http://localhost:8080.
set -eu
cd /var/www/html
say() { echo "eventschedule: $*"; }

# A setting left empty by a form or a compose file means "not set", not "the empty string".
for name in APP_KEY APP_URL APP_ENV APP_NAME APP_DEBUG TRUSTED_PROXIES SESSION_SECURE_COOKIE \
            DB_CONNECTION DB_HOST DB_PORT DB_DATABASE DB_USERNAME LOG_CHANNEL LOG_STACK LOG_LEVEL \
            CACHE_STORE SESSION_DRIVER QUEUE_CONNECTION; do
  eval "value=\${$name-}"
  [ -n "$value" ] || unset "$name"
done

: "${APP_URL:=http://localhost:8080}"
APP_URL="${APP_URL%/}"
: "${APP_NAME:=Event Schedule}"
: "${APP_DEBUG:=false}"
: "${DB_CONNECTION:=mysql}" "${DB_HOST:=db}" "${DB_PORT:=3306}"
: "${DB_DATABASE:=eventschedule}" "${DB_USERNAME:=eventschedule}"
: "${LOG_CHANNEL:=stack}" "${LOG_STACK:=single,stderr}" "${LOG_LEVEL:=warning}"
: "${CACHE_STORE:=file}" "${SESSION_DRIVER:=file}" "${QUEUE_CONNECTION:=sync}"

# The address says which of the two setups this is. https: a proxy in front ends the encryption, so
# its word for the scheme is taken and the cookie is an https one. http: neither, or every form
# would answer 419.
case "$APP_URL" in
  https://*) : "${APP_ENV:=production}" "${SESSION_SECURE_COOKIE:=true}" "${TRUSTED_PROXIES:=*}" ;;
  *)         : "${APP_ENV:=local}" "${SESSION_SECURE_COOKIE:=false}" ;;
esac

mkdir -p storage/app/public storage/framework/cache/data storage/framework/sessions storage/framework/views storage/logs bootstrap/cache
tar -xf /usr/local/share/eventschedule/storage-files.tar -C /var/www/html

# The key encrypts what the app saves (mail passwords, calendar tokens). The image holds none, or
# every install would share it: each makes its own on its first start and keeps it in its volume.
KEY_FILE=storage/app_key
if [ -z "${APP_KEY:-}" ]; then
  if [ ! -s "$KEY_FILE" ]; then
    (umask 077; php -r 'echo "base64:".base64_encode(random_bytes(32)), "\n";' > "$KEY_FILE.new")
    mv "$KEY_FILE.new" "$KEY_FILE"
    say 'made this install its own APP_KEY, kept in the storage volume. Back that volume up with the database.'
  fi
  APP_KEY="$(cat "$KEY_FILE")"
elif [ -s "$KEY_FILE" ] && [ "$APP_KEY" != "$(cat "$KEY_FILE")" ]; then
  say 'WARNING: APP_KEY is not the key this install was started with (storage/app_key). What was saved under that one cannot be read.' >&2
fi
if ! APP_KEY="$APP_KEY" php -r '$k = getenv("APP_KEY"); exit(str_starts_with($k, "base64:") && strlen((string) base64_decode(substr($k, 7), true)) === 32 ? 0 : 1);'; then
  say 'cannot start: APP_KEY is not a key the app can use. It looks like base64: and 44 characters. Leave it empty and one is made.' >&2
  exit 1
fi

export APP_KEY APP_URL APP_NAME APP_ENV APP_DEBUG SESSION_SECURE_COOKIE DB_CONNECTION DB_HOST DB_PORT DB_DATABASE DB_USERNAME LOG_CHANNEL LOG_STACK LOG_LEVEL CACHE_STORE SESSION_DRIVER QUEUE_CONNECTION
[ -z "${TRUSTED_PROXIES:-}" ] || export TRUSTED_PROXIES

# The same for `docker exec ... php artisan`, which does not pass through here. Written anew on each
# start, so the container's environment is always the one place to change a setting.
umask 077
{
  echo '# Written by the container on every start. Change its environment, not this file.'
  for name in APP_KEY APP_URL APP_NAME APP_ENV APP_DEBUG SESSION_SECURE_COOKIE TRUSTED_PROXIES DB_CONNECTION \
              DB_HOST DB_PORT DB_DATABASE DB_USERNAME LOG_CHANNEL LOG_STACK LOG_LEVEL CACHE_STORE SESSION_DRIVER QUEUE_CONNECTION; do
    eval "value=\${$name-}"
    [ -z "$value" ] || printf '%s="%s"\n' "$name" "$(printf '%s' "$value" | sed 's/[\\"$]/\\&/g')"
  done
} > .env
umask 022
chown www-data:www-data .env

# Anything but the app itself (`docker run ... php artisan about`) needs no database wait.
if [ "${1:-}" != supervisord ]; then
  exec "$@"
fi

# From here on a visitor is told that the site is starting; web.sh takes the page down. Without the
# page the site starts all the same.
nginx -c /etc/nginx/starting.conf || true

say "waiting for the database at $DB_HOST:$DB_PORT"
tries=0
until error=$(php -r '
  try { new PDO("mysql:host=".getenv("DB_HOST").";port=".getenv("DB_PORT").";dbname=".getenv("DB_DATABASE"), getenv("DB_USERNAME"), (string) getenv("DB_PASSWORD"), [PDO::ATTR_TIMEOUT => 3]); }
  catch (Throwable $e) { echo $e->getMessage(); exit(1); }' 2>&1); do
  tries=$((tries + 1))
  if [ "$tries" -ge 60 ]; then
    say "cannot start: no database after two minutes. It says: $error" >&2
    exit 1
  fi
  sleep 2
done

say 'bringing the database up to date (a first start makes its tables, usually in under a minute)'
php artisan migrate --force --no-interaction

# What ran above ran as root; the pages and the scheduler do not.
find storage bootstrap/cache ! -user www-data -exec chown www-data:www-data {} +
say "ready at $APP_URL"
exec "$@"
