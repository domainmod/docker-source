#!/bin/bash
# Every variable is copied to /etc/environment for cron, apart from the MFA key and the previous one, which only
# config.inc.php needs. The image's own /etc/environment is saved the first time the container starts, and the file is
# rebuilt from that copy on every start, so restarts don't add the variables again.
# The copy is moved into place only once it's complete, and /etc/environment is left as it is if it couldn't be made.
if [ ! -e /etc/environment.image ]; then
    if [ -e /etc/environment ]; then
        cp -p /etc/environment /etc/environment.image.tmp && mv /etc/environment.image.tmp /etc/environment.image
    else
        : > /etc/environment.image
    fi
fi
if [ -e /etc/environment.image ]; then
    {
        cat /etc/environment.image
        # a copy whose last line has no line break gets one, so the first variable isn't joined to it
        [ -z "$(tail -c 1 /etc/environment.image)" ] || echo
        env -u DOMAINMOD_SECRET_KEY -u DOMAINMOD_PREVIOUS_SECRET_KEY printenv | grep -v "no_proxy"
    } > /etc/environment
fi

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

# Optional key that encrypts MFA secrets (DomainMOD 4.27.0+) and saved credentials (5.0.0+), and the previous key,
# kept only while changing it (5.0.0+). Written the same way, only when they're set.
if [ -n "${DOMAINMOD_SECRET_KEY:-}" ]; then
    { printf "\$secret_key = '"; php_quote "$DOMAINMOD_SECRET_KEY"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi
if [ -n "${DOMAINMOD_PREVIOUS_SECRET_KEY:-}" ]; then
    { printf "\$previous_secret_key = '"; php_quote "$DOMAINMOD_PREVIOUS_SECRET_KEY"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi
# The keys are in config.inc.php now, so neither is left in cron's or Apache's environment
unset DOMAINMOD_SECRET_KEY DOMAINMOD_PREVIOUS_SECRET_KEY

# Optional trusted reverse proxies (DomainMOD 5.01.0+, see README.md), whose X-Forwarded-For header the Sign-In Log and
# the wrong-password limits read. Written to config.inc.php as a PHP single-quoted string, only when it's set. DomainMOD
# splits the list itself, at commas and whitespace, and leaves out any entry that isn't an address or a CIDR range.
if [ -n "${DOMAINMOD_TRUSTED_PROXIES:-}" ]; then
    { printf "\$trusted_proxies = '"; php_quote "$DOMAINMOD_TRUSTED_PROXIES"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi

# Optional outbound request settings (DomainMOD 5.01.0+, see README.md). Each is written to config.inc.php only when
# it's set: DOMAINMOD_PRIVATE_HOSTS (allow or block), the host:port exceptions for SMTP, the Data Warehouse, single
# sign-on, and For Sale publishing, and the blocked ranges. The lists are comma-separated, and each item is trimmed
# and written as its own PHP single-quoted string.
php_list() {
    local items item first=1
    # a value set over several lines counts each line break as a comma, so no line is dropped
    IFS=',' read -r -a items <<< "${1//$'\n'/,}"
    printf 'array('
    for item in "${items[@]}"; do
        item="${item#"${item%%[![:space:]]*}"}"
        item="${item%"${item##*[![:space:]]}"}"
        [ -n "$item" ] || continue
        [ "$first" -eq 1 ] || printf ', '
        printf "'"; php_quote "$item"; printf "'"
        first=0
    done
    printf ')'
}
if [ -n "${DOMAINMOD_PRIVATE_HOSTS:-}" ]; then
    { printf "\$private_hosts = '"; php_quote "$DOMAINMOD_PRIVATE_HOSTS"; printf "';\n"; } >> $OUTPUT_CONFIG_FILE
fi
if [ -n "${DOMAINMOD_SMTP_HOST_EXCEPTIONS:-}${DOMAINMOD_DW_HOST_EXCEPTIONS:-}" ] \
    || [ -n "${DOMAINMOD_SSO_HOST_EXCEPTIONS:-}${DOMAINMOD_PUBLISH_HOST_EXCEPTIONS:-}" ]; then
    {
        printf "\$private_host_exceptions = array('smtp' => "; php_list "${DOMAINMOD_SMTP_HOST_EXCEPTIONS:-}"
        printf ", 'dw' => "; php_list "${DOMAINMOD_DW_HOST_EXCEPTIONS:-}"
        printf ", 'sso' => "; php_list "${DOMAINMOD_SSO_HOST_EXCEPTIONS:-}"
        printf ", 'publish' => "; php_list "${DOMAINMOD_PUBLISH_HOST_EXCEPTIONS:-}"
        printf ");\n"
    } >> $OUTPUT_CONFIG_FILE
fi
if [ -n "${DOMAINMOD_BLOCKED_RANGES:-}" ]; then
    { printf "\$blocked_ranges = "; php_list "$DOMAINMOD_BLOCKED_RANGES"; printf ";\n"; } >> $OUTPUT_CONFIG_FILE
fi

chown -R domainmod:domainmod /var/www/html
# DomainMOD 4.27.0 and later need Apache and cron.php to write to temp/, even on an older volume whose temp/ isn't
# writable by its owner.
chmod -R u+rwX /var/www/html/temp

service cron start

exec "$@"

