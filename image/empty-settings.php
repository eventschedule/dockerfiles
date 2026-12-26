<?php

// Read before every PHP process (php.ini). A form or a compose file passes a setting nobody filled in
// as an empty string, which Laravel takes for the answer: an empty APP_KEY hid the install's own from
// `docker exec ... php artisan`. The entrypoint reads it as "not set", and so does this.
foreach (['APP_KEY', 'APP_URL', 'APP_ENV', 'APP_NAME', 'APP_DEBUG', 'TRUSTED_PROXIES', 'SESSION_SECURE_COOKIE', 'DB_CONNECTION', 'DB_HOST', 'DB_PORT', 'DB_DATABASE', 'DB_USERNAME', 'LOG_CHANNEL', 'LOG_STACK', 'LOG_LEVEL', 'CACHE_STORE', 'SESSION_DRIVER', 'QUEUE_CONNECTION'] as $setting) {
    if (getenv($setting) === '') {
        putenv($setting);
        unset($_ENV[$setting], $_SERVER[$setting]);
    }
}
unset($setting);
