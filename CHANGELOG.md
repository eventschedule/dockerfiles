# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project aims to adhere to [Semantic Versioning](https://semver.org/) for tagged releases.

## [Unreleased]
### Added
- A ready-made image (`image/`), built from a release for Intel/AMD and ARM: one container with nginx, PHP and the scheduler. It holds no `APP_KEY`; each install makes its own and keeps it in its volume.
- While the ready-made image prepares its database, its address says that the site is starting, in the visitor's language, and opens the site by itself. It answers 503, so a payment service or a search engine comes back.
- README: how to update, how to keep your own `.env` through a `git pull`, and how to keep the `APP_KEY` an install runs on.

### Changed
- The ready-made image's `docker-compose.yml` hands every line of `.env` to the app. Until now only the address, the database and the mail settings arrived, and Stripe keys or `ALLOW_REGISTRATION` did nothing. In a file you downloaded earlier, add `env_file: .env` under `app`.
- README: the ready-made image comes first.

### Fixed
- The ready-made image takes uploads over 16 KB, which nginx answered with a 500, and long downloads are no longer cut short: nginx could not write to its own temporary folder. Both setups accept files up to 500 MB, as intended, where the app's own 5 MB limit had won (a larger backup could not be restored).
- Dates are in the install's language: the image had ICU data for English alone, so a German page said "Tue, Dec 8" ([eventschedule#145](https://github.com/eventschedule/eventschedule/issues/145)).
- The image builds again: `check-app-key.sh`, which the Dockerfile copies, was missing from the repository. An `APP_KEY=` line left empty in `.env` falls back to the image's own key.
- `docker compose up -d` after a change to `.env` no longer leaves every page answering 502: the `web` container restarts with the `app` container, whose old address it had kept.
- Addresses the app answers itself that end like a static file (an event graphic's public link `/events/graphic/....png`, `/embed.js`) reach the app instead of a 404 from nginx. Files on disk are still served directly.
- The bundled nginx passes an outer proxy's `X-Forwarded-Proto` on to the app instead of replacing it with its own `http`, and `.env` and the README say what to set behind an HTTPS reverse proxy (`APP_URL`, `APP_ENV`, `SESSION_SECURE_COOKIE`, `TRUSTED_PROXIES`), without which every form answers 419 ([eventschedule#135](https://github.com/eventschedule/eventschedule/issues/135)).
- The app's data files in `storage/` (`gradients.json`, `currencies.json`, `fonts.json` and the rest) are copied into the storage volume on every start. A volume left from an earlier install never had them, so creating a schedule failed, and one that had them kept old copies after a rebuild ([eventschedule#135](https://github.com/eventschedule/eventschedule/issues/135)).
- An `APP_KEY` Laravel cannot use (most often one pasted without its `base64:` prefix) stops the `app` and `scheduler` containers at start-up with a message saying what is wrong, instead of every page answering with a blank 500 ([eventschedule#135](https://github.com/eventschedule/eventschedule/issues/135)).

## [0.1.0] - 2025-09-17
### Added
- Initial documentation including README and changelog scaffolding for the Docker environment.
