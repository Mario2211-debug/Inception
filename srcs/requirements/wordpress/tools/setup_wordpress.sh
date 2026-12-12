#!/bin/bash
set -e

WP_PATH="/var/www/html"

# Read DB password from secret file
if [ -n "$WORDPRESS_DB_PASSWORD_FILE" ] && [ -f "$WORDPRESS_DB_PASSWORD_FILE" ]; then
    WORDPRESS_DB_PASSWORD=$(cat "$WORDPRESS_DB_PASSWORD_FILE")
    export WORDPRESS_DB_PASSWORD
fi

# Read WordPress user passwords from the credentials secret (KEY=VALUE lines).
# The file is parsed, never sourced, so its content is not executed.
get_credential() {
    grep -m1 "^$1=" "$WP_CREDENTIALS_FILE" 2>/dev/null | cut -d= -f2-
}
WP_ADMIN_PASSWORD=$(get_credential WP_ADMIN_PASSWORD)
WP_USER_PASSWORD=$(get_credential WP_USER_PASSWORD)

# Fail early if any required setting is missing
for v in DOMAIN_NAME WP_TITLE WP_ADMIN_USER WP_ADMIN_EMAIL WP_ADMIN_PASSWORD \
         WP_USER WP_USER_EMAIL WP_USER_PASSWORD; do
    if [ -z "${!v}" ]; then
        echo "Error: $v is not set" >&2
        exit 1
    fi
done

# The subject forbids "admin"/"administrator" in the admin username
if echo "$WP_ADMIN_USER" | grep -qi "admin"; then
    echo "Error: WP_ADMIN_USER must not contain 'admin'" >&2
    exit 1
fi

echo "Setting up WordPress..."

# Download and configure WordPress if not present
if [ ! -f "$WP_PATH/wp-config.php" ]; then
    echo "Downloading WordPress..."
    wget -q https://wordpress.org/latest.tar.gz -O /tmp/wordpress.tar.gz
    tar -xzf /tmp/wordpress.tar.gz -C /tmp
    rm /tmp/wordpress.tar.gz

    # Copy only missing files (avoid overwriting existing content)
    cp -rn /tmp/wordpress/* "$WP_PATH" || true
    rm -rf /tmp/wordpress

    # Fetch security salts from WordPress API
    WP_SALTS=$(wget -qO- https://api.wordpress.org/secret-key/1.1/salt/)

    # Create wp-config.php
    cat > "$WP_PATH/wp-config.php" << EOF
<?php
define('DB_NAME', '${WORDPRESS_DB_NAME}');
define('DB_USER', '${WORDPRESS_DB_USER}');
define('DB_PASSWORD', '${WORDPRESS_DB_PASSWORD}');
define('DB_HOST', '${WORDPRESS_DB_HOST}');
define('DB_CHARSET', 'utf8');
define('DB_COLLATE', '');

\$table_prefix = '${WORDPRESS_TABLE_PREFIX:-wp_}';

${WP_SALTS}

define('WP_DEBUG', false);

if ( !defined('ABSPATH') )
    define('ABSPATH', __DIR__ . '/');

require_once ABSPATH . 'wp-settings.php';
EOF

    # Set secure permissions
    find "$WP_PATH" -type d -exec chmod 750 {} \;
    find "$WP_PATH" -type f -exec chmod 640 {} \;
    chown -R www-data:www-data "$WP_PATH"

    echo "WordPress setup complete."
else
    echo "WordPress already initialized, skipping setup."
fi

# Esperar pela BD (com PHP/mysqli, sem precisar do mariadb-client)
echo "Waiting for database..."
for i in $(seq 1 30); do
    if php -r '
        try {
            new mysqli(getenv("WORDPRESS_DB_HOST"), getenv("WORDPRESS_DB_USER"),
                       getenv("WORDPRESS_DB_PASSWORD"), getenv("WORDPRESS_DB_NAME"));
        } catch (Throwable $e) { exit(1); }
    ' 2>/dev/null; then
        echo "Database is ready."
        break
    fi
    if [ "$i" -eq 30 ]; then
        echo "Error: database not reachable after 60s" >&2
        exit 1
    fi
    sleep 2
done

# Install WordPress in the database (site title, URL, administrator)
if ! wp core is-installed --path="$WP_PATH" --allow-root 2>/dev/null; then
    echo "Installing WordPress..."
    wp core install \
        --path="$WP_PATH" \
        --url="https://${DOMAIN_NAME}" \
        --title="${WP_TITLE}" \
        --admin_user="${WP_ADMIN_USER}" \
        --admin_password="${WP_ADMIN_PASSWORD}" \
        --admin_email="${WP_ADMIN_EMAIL}" \
        --skip-email \
        --allow-root
else
    echo "WordPress already installed, skipping core install."
fi

# Create the second (non-admin) user
if ! wp user get "$WP_USER" --path="$WP_PATH" --allow-root >/dev/null 2>&1; then
    echo "Creating user $WP_USER..."
    wp user create "$WP_USER" "$WP_USER_EMAIL" \
        --role=author \
        --user_pass="${WP_USER_PASSWORD}" \
        --path="$WP_PATH" \
        --allow-root
else
    echo "User $WP_USER already exists, skipping."
fi

# WP-CLI ran as root: give the files back to the PHP-FPM user
chown -R www-data:www-data "$WP_PATH"

echo "Starting PHP-FPM..."
exec php-fpm8.2 -F