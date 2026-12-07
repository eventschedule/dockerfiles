#!/bin/sh
# Stops the container at start-up when Laravel could not use APP_KEY, and says what is wrong
# with it. Without this the stack starts and every page is a blank 500. Never prints the key.
#
# The app itself is asked: its .env and its config are loaded as a request loads them (quotes,
# spaces and line endings included), with none of its providers, so no database is needed and
# any user who can read the code can run it.

# An APP_KEY= line left empty in .env arrives as an empty variable, which Laravel would take
# for the key instead of the one in the app's own .env.
[ -n "${APP_KEY:-}" ] || unset APP_KEY

# The answer is the exit code alone: an error message of PHP's could quote a line of .env.
cd /var/www/html && php -r '
    use Illuminate\Encryption\Encrypter;
    use Illuminate\Foundation\Bootstrap\LoadConfiguration;
    use Illuminate\Foundation\Bootstrap\LoadEnvironmentVariables;

    require "vendor/autoload.php";
    $app = require "bootstrap/app.php";
    $app->bootstrapWith([LoadEnvironmentVariables::class, LoadConfiguration::class]);

    $key = (string) $app["config"]["app.key"];
    $cipher = $app["config"]["app.cipher"];

    if ($key === "") {
        exit(10);
    }

    $prefixed = str_starts_with($key, "base64:");

    if (Encrypter::supported($prefixed ? base64_decode(substr($key, 7)) : $key, $cipher)) {
        exit(20);
    }

    exit(! $prefixed && Encrypter::supported((string) base64_decode($key, true), $cipher) ? 11 : 12);
' >/dev/null 2>&1

case $? in
  20) exit 0 ;;
  10) problem='APP_KEY is not set.' fix=make ;;
  11) problem='APP_KEY has lost its "base64:" prefix.' fix=prefix ;;
  12) problem='APP_KEY is not a key the app can use: it has the wrong length, so part of it may be missing.' fix=make ;;
  *)
    # Not the key's fault, so not a reason to stop here.
    echo 'check-app-key: the app could not be loaded, so APP_KEY was not checked.' >&2
    exit 0
    ;;
esac

{
  echo
  echo "Event Schedule cannot start: $problem"
  if [ "$fix" = prefix ]; then
    echo 'In the .env beside docker-compose.yml, put base64: in front of it (APP_KEY=base64:...),'
    echo 'then run: docker compose up -d'
  else
    echo 'If this install has run before, put the key it had back in the .env beside'
    echo 'docker-compose.yml: what it saved encrypted can be read with no other. For a new key, run'
    echo '    docker compose run --rm app php artisan key:generate --show'
    echo 'and paste the last line it prints, "base64:" included, after APP_KEY= in that .env.'
    echo 'Then run: docker compose up -d'
  fi
  echo
} >&2
exit 1
