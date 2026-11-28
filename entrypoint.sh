#!/bin/bash
# Every variable is copied to /etc/environment for cron, apart from the MFA key and the previous one, which only
# config.inc.php needs.
env -u DOMAINMOD_SECRET_KEY -u DOMAINMOD_PREVIOUS_SECRET_KEY printenv | grep -v "no_proxy" >> /etc/environment

usermod -u "${PUID}" domainmod
# Unraid's usual PGID of 100 is the image's "users" group, so -o lets domainmod share that one group ID. Any other ID
# that's already taken, such as a system group's, is refused as before.
if [ "$(getent group "${PGID}" | cut -d: -f1)" = "users" ]; then
    groupmod -o -g "${PGID}" domainmod
else
    groupmod -g "${PGID}" domainmod
fi
su -s /bin/bash -c 'id' domainmod

if [ -n "$(ls -A /var/www/new_version)" ]; then

    cp -R /var/www/new_version/. /var/www/html \
    && rm -Rf /var/www/new_version

fi

SAMPLE_CONFIG_FILE="/var/www/html/_includes/config.SAMPLE.inc.php"
OUTPUT_CONFIG_FILE="/var/www/html/_includes/config.inc.php"

# Read the sample config file and replace the placeholders with environment variables
sed -e "s|/dm|${DOMAINMOD_WEB_ROOT}|g" \
    -e "s|localhost|${DOMAINMOD_DATABASE_HOST}|g" \
    -e "s|db_name|${DOMAINMOD_DATABASE}|g" \
    -e "s|db_username|${DOMAINMOD_USER}|g" \
    -e "s|dbPassword123|${DOMAINMOD_PASSWORD}|g" \
    $SAMPLE_CONFIG_FILE > $OUTPUT_CONFIG_FILE
# It holds the database password and the MFA keys, so only its owner (Apache's and cron's user) can read it
chmod 0600 "$OUTPUT_CONFIG_FILE"

# Optional encrypted database connection settings (DomainMOD 4.24.0+; see the User Guide's Encrypted Database
# Connections page). Each is written to config.inc.php only when it's set, as a PHP single-quoted string (streamed, so nothing in the value is lost)
php_quote() { printf '%s' "$1" | sed -e "s/\\\\/\\\\\\\\/g" -e "s/'/\\\\'/g"; }
if [ -n "${DOMAINMOD_DB_SSL_MODE:-}" ]; then
    { printf "\$dbsslmode = '"; php_quote "$DOMAINMOD_DB_SSL_MODE"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi
if [ -n "${DOMAINMOD_DB_SSL_CA:-}" ]; then
    { printf "\$dbsslca = '"; php_quote "$DOMAINMOD_DB_SSL_CA"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi

# Optional key that encrypts MFA secrets (DomainMOD 4.27.0+) and saved credentials (4.28.0+), and the previous key,
# kept only while changing it (4.28.0+). Written the same way, only when they're set.
if [ -n "${DOMAINMOD_SECRET_KEY:-}" ]; then
    { printf "\$secret_key = '"; php_quote "$DOMAINMOD_SECRET_KEY"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi
if [ -n "${DOMAINMOD_PREVIOUS_SECRET_KEY:-}" ]; then
    { printf "\$previous_secret_key = '"; php_quote "$DOMAINMOD_PREVIOUS_SECRET_KEY"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi
# The keys are in config.inc.php now, so neither is left in cron's or Apache's environment
unset DOMAINMOD_SECRET_KEY DOMAINMOD_PREVIOUS_SECRET_KEY

chown -R domainmod:domainmod /var/www/html
# DomainMOD 4.27.0 and later need Apache and cron.php to write to temp/, even on an older volume whose temp/ isn't
# writable by its owner.
chmod -R u+rwX /var/www/html/temp

service cron start

exec "$@"

