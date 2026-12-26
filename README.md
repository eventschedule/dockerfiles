# EventSchedule Docker Environment

This repository provides a Docker-based runtime for the [EventSchedule](https://github.com/eventschedule/eventschedule) Laravel application. It packages PHP-FPM, Nginx, MariaDB, and a scheduler worker so that the app can be bootstrapped quickly for local development, testing, or small-scale deployments.

## Features

- **Multi-service stack**: PHP-FPM application container, Nginx web server, MariaDB database, and a dedicated scheduler runner.
- **Automated bootstrap**: Composer dependencies, frontend assets, and the application key are baked into the image at build time; database migrations run automatically when the containers start.
- **Persistent volumes**: Shared Docker volumes retain database data and uploaded files between restarts.
- **Configurable upstream branch**: Build arguments allow pinning to a specific EventSchedule git reference.

## The published image

`image/` is the quicker way in: one ready-made image with nginx, PHP and the scheduler in it, built from a tested release, for Intel/AMD and ARM. Nothing is compiled on your machine.

```bash
mkdir eventschedule && cd eventschedule
curl -fsSLO https://raw.githubusercontent.com/eventschedule/dockerfiles/main/image/docker-compose.yml
echo "DB_PASSWORD=$(openssl rand -hex 24)" > .env
docker compose up -d
```

Open `http://localhost:8080/sign_up`; the first account is the admin. The first start builds the database, which can take a few minutes.

- **Your address**: put `APP_URL=https://events.example.com` in `.env` and point your reverse proxy at port 8080. The https settings (`APP_ENV`, `SESSION_SECURE_COOKIE`, `TRUSTED_PROXIES`) follow from it.
- **Updating**: `docker compose pull && docker compose up -d`. To stay on one release, add `VERSION=1.0.158` to `.env`.
- **The key**: each install makes its own `APP_KEY` on its first start and keeps it in the `storage` volume, as `app_key`. Back that volume up together with the database: what the app saved encrypted cannot be read without it. An `APP_KEY` you set yourself is used instead.
- **Another database**: set `DB_HOST`, `DB_PORT`, `DB_DATABASE`, `DB_USERNAME` and `DB_PASSWORD`. MySQL and MariaDB are supported.

**Coming from the setup below?** Keep your key first (see "Keep your APP_KEY"), and set it as `APP_KEY`.

The rest of this page is the setup that builds from the source instead.

## Prerequisites

- Docker Engine 24.0 or newer
- Docker Compose v2 plugin
- Internet access on the build machine to fetch Composer, npm, and git dependencies

## Getting Started

1. Review `.env` and adjust credentials before first start (the repo ships a working
   `.env` for local use):
   ```bash
   # In .env set DB_PASSWORD, APP_URL, and (for production) a fixed APP_KEY.
   # See "Environment Configuration" below.
   ```
2. Start the stack:
   ```bash
   docker compose up --build -d
   ```
3. Visit [http://localhost:8080](http://localhost:8080) to access the application.

The first startup can take several minutes while dependencies are installed and assets are compiled.

## Service Overview

| Service    | Description                                                                 |
|------------|-----------------------------------------------------------------------------|
| `app`      | PHP-FPM container running the Laravel application code.                     |
| `web`      | Nginx container serving HTTP traffic and proxying PHP requests to `app`.    |
| `db`       | MariaDB 11 database with credentials controlled by `.env`.                  |
| `scheduler`| Long-running worker that executes `php artisan schedule:run` every minute.  |

## Environment Configuration

Key settings are defined in `.env` and forwarded into the containers. At a minimum you should set `DB_PASSWORD`. Additional variables supported by Laravel (e.g., `MAIL_` settings) can be added to tailor the runtime.

- **`APP_URL`** defaults to `http://localhost:8080`. Set it to the address users actually reach, otherwise generated links and emails point to localhost.
- **`APP_KEY`** is generated into the image when it is built, so it stays stable across container restarts but changes whenever you rebuild the image (logging users out and breaking previously encrypted data). For a key that survives rebuilds, generate one and keep it in `.env`:
  ```bash
  docker compose run --rm app php artisan key:generate --show
  ```
  Uncomment the `APP_KEY=` line in `.env` and paste the printed value, `base64:` prefix included; it then overrides the built-in key for both the `app` and `scheduler` services via `env_file`. Run `docker compose up -d` afterwards (a `restart` does not re-read `.env`). If the key is one Laravel cannot use (most often, the `base64:` prefix was left off), the `app` and `scheduler` containers stop at start-up and `docker compose logs app` says what is wrong with it.

### Behind an HTTPS reverse proxy

For a real deployment the stack usually sits behind a proxy that terminates TLS (nginx, Traefik, Caddy, Cloudflare ...) and forwards to the `web` service. Set these four in `.env`, then run `docker compose up -d`:

```bash
APP_URL=https://events.example.com
APP_ENV=production
SESSION_SECURE_COOKIE=true
TRUSTED_PROXIES=*
```

`TRUSTED_PROXIES` can be the proxy's IP or range instead of `*`. The proxy must pass `X-Forwarded-Proto` (and `Host` or `X-Forwarded-Host`); the bundled nginx passes the proxy's `X-Forwarded-Proto` on to the app. Without these settings the pages load but every form answers **419 Page Expired**, because the session cookie does not come back with the form; Laravel does not log a 419. After changing them, clear the site's cookies in the browser once.

The Dockerfile clones the upstream EventSchedule repository. You can change the source branch or tag by setting `APP_REF` in `.env` (for example `APP_REF=v1.0.154`) or in your shell before `docker compose build`. The app, the web server and the scheduler all build from that one value.

## Updating

The app's code is copied into the image when it is built, so updating means building it again, without Docker's cache. Back up first ([how](https://eventschedule.com/docs/selfhost/docker#backups)), then, in this folder:

```bash
git pull
docker compose build --no-cache
docker compose up -d
```

The database and uploaded files stay in their volumes, and the migrations run when the `app` container starts.

### Keep your APP_KEY

If your `.env` has no `APP_KEY`, the install runs on the key built into its image, and a rebuild replaces it: everyone is signed out, saved passwords can no longer be read, and links that carry an id stop working. Before you build, print the key it runs on now and paste the whole line into `.env`; it then survives every update:

```bash
docker compose exec app grep '^APP_KEY=' .env
```

### When `git pull` refuses

`.env` is part of this repository, so once you have edited it, `git pull` can stop with "Your local changes to the following files would be overwritten by merge". Set your copy aside, pull, and put it back:

```bash
cp .env my.env && git checkout .env
git pull
cp my.env .env
```

Run all three before you start anything: between the first and the last, `.env` holds the defaults and not your passwords. If git names `docker-compose.yml` as well, save what `git diff docker-compose.yml` shows, run `git checkout docker-compose.yml`, and make your change again after the pull.

## Operational Tips

- **Logs**: View service logs with `docker compose logs -f <service>`.
- **Migrations**: The entrypoint runs `php artisan migrate --force` on startup. Run additional artisan commands via `docker compose exec app php artisan ...`.
- **Database access**: Connect to MariaDB on `localhost:3306` (when exposed) using credentials defined in `.env`.
- **Updating dependencies**: Rebuild the `app` image (`docker compose build app`) after modifying Composer or npm dependencies.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for a history of notable updates.

## License

This repository packages the upstream EventSchedule application, which is subject to its own license. Review the upstream project for licensing details and ensure compliance when deploying.
