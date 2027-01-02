#!/bin/sh
# Starts the image beside a fresh database and checks what a new install needs, then takes both away.
#   image/smoke-test.sh eventschedule:local
set -eu
IMAGE="${1:?name the image}"
RUN="es-smoke-$$"
PORT="${PORT:-8097}"
fail() { echo "FAIL: $*" >&2; docker logs "$RUN-app" 2>&1 | grep -v '^#[0-9]' | cut -c1-400 | tail -40 >&2 || true; exit 1; }
ok() { echo "ok: $*"; }
clean() {
  docker rm -f "$RUN-app" "$RUN-two" "$RUN-db" >/dev/null 2>&1 || true
  docker volume rm "$RUN-storage" "$RUN-storage2" >/dev/null 2>&1 || true
  docker network rm "$RUN" >/dev/null 2>&1 || true
}
trap clean EXIT
start() { # name, volume, extra arguments
  name="$1"; volume="$2"; shift 2
  docker run -d --name "$name" --network "$RUN" -v "$volume:/var/www/html/storage" -e DB_HOST=db -e DB_PASSWORD='pa$s "w0rd' "$@" "$IMAGE" >/dev/null
}
wait_up() {
  i=0
  until curl -fsS -o /dev/null "http://127.0.0.1:$PORT/sign_up" 2>/dev/null; do
    i=$((i + 1)); [ "$i" -lt 150 ] || fail 'no answer after five minutes'
    [ "$(docker inspect -f '{{.State.Running}}' "$1")" = true ] || fail 'the container stopped'
    sleep 2
  done
}
key() { docker exec "$1" cat storage/app_key; }

docker run --rm --entrypoint sh "$IMAGE" -c '! ls .env .env.dusk.local 2>/dev/null && ! grep -rqs "^APP_KEY=base64" .env.example' || fail 'the image carries a settings file or a key'
ok 'no key in the image'

docker network create "$RUN" >/dev/null
docker run -d --name "$RUN-db" --network "$RUN" --network-alias db -e MARIADB_DATABASE=eventschedule -e MARIADB_USER=eventschedule \
  -e MARIADB_PASSWORD='pa$s "w0rd' -e MARIADB_RANDOM_ROOT_PASSWORD=1 mariadb:11.4 >/dev/null
start "$RUN-app" "$RUN-storage" -e APP_KEY= -e APP_URL="http://localhost:$PORT" -p "127.0.0.1:$PORT:80"
i=0
until curl -s -D "/tmp/$RUN-h" -o "/tmp/$RUN-b" "http://127.0.0.1:$PORT/sign_up"; do i=$((i + 1)); [ "$i" -lt 100 ] || fail 'nothing answers while it starts'; sleep 0.2; done
grep -q '^HTTP/1.1 503' "/tmp/$RUN-h" && grep -qi '^cache-control: no-store' "/tmp/$RUN-h" && grep -q 'This site is starting' "/tmp/$RUN-b" || fail 'the first visitor is not told that the site is starting'
[ "$(curl -s -o /dev/null -w '%{http_code}' -d a=1 "http://127.0.0.1:$PORT/webhook")" = 503 ] || fail 'a notice sent while it starts is not asked to come again'
rm -f "/tmp/$RUN-h" "/tmp/$RUN-b"; ok 'a visitor is told that the site is starting'
wait_up "$RUN-app"; ok 'first start, with an empty APP_KEY'
if docker logs "$RUN-app" 2>&1 | grep -E '\.ERROR:|" 500 ' | cut -c1-500 >&2; [ "$(docker logs "$RUN-app" 2>&1 | grep -cE '\.ERROR:|" 500 ')" -gt 0 ]; then fail 'the first visits met an error'; fi
ok 'no errors in the log'

page=$(curl -fsSL "http://localhost:$PORT/sign_up")
case "$page" in *'name="password"'*) ok 'the sign-up page is drawn' ;; *) fail 'no sign-up form' ;; esac
css=$(printf %s "$page" | grep -o "http://localhost:$PORT/build/assets/[^\"']*\.css" | head -1)
[ -n "$css" ] && curl -fsS -o /dev/null "$css" || fail 'the stylesheet does not load'
ok 'styles load'
code() { curl -s -o /dev/null -w '%{http_code}' "http://localhost:$PORT$1"; }
[ "$(code /.env)" != 200 ] && [ "$(code /storage/app_key)" != 200 ] && [ "$(code /storage/x.php)" = 404 ] || fail 'a private file is served'
ok 'private files are not served'

# A 25 MB upload without the form's token. 419 is the app refusing the token, so all of it arrived:
# 500 is nginx with nowhere to keep it, 413 is PHP with a smaller limit.
head -c 25000000 /dev/zero > "/tmp/$RUN-upload"
upload=$(curl -s -o /dev/null -w '%{http_code}' -F "file=@/tmp/$RUN-upload" "http://localhost:$PORT/sign_up") || true
rm -f "/tmp/$RUN-upload"
[ "$upload" = 419 ] || fail "an upload was answered with $upload"
docker exec -u www-data "$RUN-app" sh -c 'test -w /var/lib/nginx/tmp/client_body && test -w /var/lib/nginx/tmp/fastcgi' || fail 'nginx cannot keep a large upload or page'
ok 'a large upload arrives'

first=$(key "$RUN-app")
[ "$(docker exec "$RUN-app" php artisan tinker --execute='echo config("app.key");' | tail -1)" = "$first" ] || fail 'docker exec sees another key'
ok 'docker exec uses the same key'
docker exec "$RUN-app" php artisan migrate:status --pending | grep -q 'No pending' || fail 'migrations are pending'
ok 'the database is complete'
docker logs "$RUN-app" 2>&1 | grep -q 'The tables of a new install are in place' || fail 'the first start ran every migration one by one'
ok 'its tables were made in one go'
i=0; until docker exec "$RUN-app" php artisan tinker --execute='echo cache("scheduler.last_run_at") ? "ticked" : "no";' | grep -q ticked; do
  i=$((i + 1)); [ "$i" -lt 45 ] || fail 'the scheduler has not run'; sleep 2; done
ok 'the scheduler runs'
[ -z "$(docker exec "$RUN-app" find storage bootstrap/cache ! -user www-data)" ] || fail 'root owns files in storage'
ok 'the app owns its files'

# An update: another container on the same volume.
docker rm -f "$RUN-app" >/dev/null
start "$RUN-app" "$RUN-storage" -e APP_URL=https://events.example.com -p "127.0.0.1:$PORT:80"
wait_up "$RUN-app"
[ "$(key "$RUN-app")" = "$first" ] || fail 'the key changed with the container'
ok 'the key outlives the container'
curl -sD - -o /dev/null -H 'Host: events.example.com' -H 'X-Forwarded-Proto: https' "http://127.0.0.1:$PORT/sign_up" | tr -d '\r' > "/tmp/$RUN"
grep -qi '^HTTP/1.1 200' "/tmp/$RUN" && grep -i '^set-cookie:.*session' "/tmp/$RUN" | grep -qi secure || { cat "/tmp/$RUN"; rm -f "/tmp/$RUN"; fail 'behind an https proxy'; }
rm -f "/tmp/$RUN"; ok 'works behind an https proxy'

docker run --rm -v "$RUN-storage2:/var/www/html/storage" "$IMAGE" php artisan --version >/dev/null
[ "$(docker run --rm -v "$RUN-storage2:/s" --entrypoint cat "$IMAGE" /s/app_key)" != "$first" ] || fail 'two installs share a key'
ok 'another install has another key'
if docker run --rm -e APP_KEY=short "$IMAGE" php artisan --version >/dev/null 2>&1; then fail 'a broken key was accepted'; fi
ok 'a broken key stops the start'
echo PASSED
