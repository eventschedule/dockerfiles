# The published image: Event Schedule from a release zip, with nginx, PHP and the scheduler in one
# container on port 80. It needs a MySQL or MariaDB beside it and one volume (see docker-compose.yml
# here). The Dockerfile one folder up builds from git instead, for people who change the code.
#
#   docker build --build-arg VERSION=v1.0.158 -t eventschedule image

# ---- the release, as it was tested and published ----
FROM --platform=$BUILDPLATFORM alpine:3.22 AS release
ARG VERSION
# The zip's SHA-256 as GitHub states it; the build stops when the download is anything else.
ARG SHA256=
RUN apk add --no-cache curl unzip
RUN test -n "$VERSION" || { echo 'Name a release: --build-arg VERSION=v1.0.158' >&2; exit 1; }; \
    curl -fsSL --retry 3 -o /tmp/release.zip "https://github.com/eventschedule/eventschedule/releases/download/${VERSION}/eventschedule.zip" \
 && { [ -z "$SHA256" ] || echo "${SHA256}  /tmp/release.zip" | sha256sum -c -; } \
 && mkdir /app && unzip -q /tmp/release.zip -d /app && rm /tmp/release.zip \
 # No settings file goes into an image: a key in here would be every install's key.
 && find /app -maxdepth 1 -name '.env*' ! -name .env.example -delete \
 && rm -rf /app/.claude /app/.htaccess \
 && test -f /app/public/build/manifest.json && test -f /app/vendor/autoload.php

# ---- what runs ----
FROM php:8.3-fpm-alpine

# How many files are compiled at once; more is faster and takes the whole machine.
ARG JOBS=3
# icu-data-full: Alpine's ICU speaks only English without it, dates included.
RUN apk add --no-cache nginx supervisor icu-data-full icu-libs libpng libjpeg-turbo freetype libwebp libzip \
 && apk add --no-cache --virtual .build libpng-dev libjpeg-turbo-dev freetype-dev libwebp-dev icu-dev libzip-dev $PHPIZE_DEPS \
 && docker-php-ext-configure gd --with-jpeg --with-freetype --with-webp \
 && docker-php-ext-install -j"$JOBS" pdo_mysql exif pcntl bcmath intl opcache zip gd \
 && apk del .build

COPY php.ini /usr/local/etc/php/conf.d/eventschedule.ini
COPY empty-settings.php /usr/local/share/eventschedule/empty-settings.php
COPY php-fpm.conf /usr/local/etc/php-fpm.d/zz-eventschedule.conf
COPY nginx.conf /etc/nginx/nginx.conf
COPY starting.conf /etc/nginx/starting.conf
COPY starting.html /usr/local/share/eventschedule/starting.html
COPY supervisord.conf /etc/supervisord.conf
COPY entrypoint.sh /usr/local/bin/eventschedule-entrypoint
COPY web.sh /usr/local/bin/eventschedule-web

WORKDIR /var/www/html
COPY --from=release /app /var/www/html

# storage/ is a volume when this runs, and Docker fills a volume from the image only while it is
# new. The app's own files in there are kept aside for the entrypoint to put back on each start,
# or an update would go on reading the first version's.
RUN mkdir -p /usr/local/share/eventschedule \
 && tar -cf /usr/local/share/eventschedule/storage-files.tar storage/*.json \
 && tar -tf /usr/local/share/eventschedule/storage-files.tar | grep -q storage/gradients.json \
 && ln -sfn /var/www/html/storage/app/public public/storage \
 && chown -R www-data:www-data storage bootstrap/cache \
 # nginx runs as www-data here and keeps an upload over 16 KB in this folder, which Alpine gives to
 # its own nginx user: every photo was a 500.
 && chown -R www-data:www-data /var/lib/nginx \
 && chmod +x /usr/local/bin/eventschedule-entrypoint /usr/local/bin/eventschedule-web \
 && ! ls .env 2>/dev/null

ARG VERSION
LABEL org.opencontainers.image.title="Event Schedule" \
      org.opencontainers.image.description="Share events, sell tickets and bring people together" \
      org.opencontainers.image.url="https://eventschedule.com" \
      org.opencontainers.image.documentation="https://eventschedule.com/docs/selfhost/docker" \
      org.opencontainers.image.source="https://github.com/eventschedule/eventschedule" \
      org.opencontainers.image.version="${VERSION}"

# The App Update page then says to pull the newer image, not to build one.
ENV SELF_UPDATER_PUBLISHED_IMAGE=true
VOLUME /var/www/html/storage
EXPOSE 80
# The first start makes the database's tables: seconds on most disks, a minute on a slow one. An
# update's migrations can take longer.
HEALTHCHECK --interval=30s --timeout=10s --start-period=300s --start-interval=5s --retries=3 \
  CMD curl -fsS -o /dev/null http://127.0.0.1/up || exit 1
ENTRYPOINT ["eventschedule-entrypoint"]
CMD ["supervisord", "-c", "/etc/supervisord.conf"]
