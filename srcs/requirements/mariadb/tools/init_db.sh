#!/bin/bash

set -e

echo "Starting MariaDB initialization..."

# Read passwords from Docker secrets (VAR_FILE -> VAR)
file_env() {
    local var="$1"
    local file_var="${var}_FILE"
    if [ -n "${!file_var}" ] && [ -f "${!file_var}" ]; then
        export "$var"="$(cat "${!file_var}")"
    fi
}
file_env MYSQL_ROOT_PASSWORD
file_env MYSQL_PASSWORD

for v in MYSQL_ROOT_PASSWORD MYSQL_DATABASE MYSQL_USER MYSQL_PASSWORD; do
    if [ -z "${!v}" ]; then
        echo "Error: $v is not set" >&2
        exit 1
    fi
done

# The data dir is a bind mount owned by the host user: hand it to mysql
mkdir -p /run/mysqld
chown -R mysql:mysql /run/mysqld /var/lib/mysql

# First run only: create system tables, database and users.
# The marker is written only after the setup succeeds, so an interrupted
# first run is retried instead of leaving a half-configured database.
MARKER=/var/lib/mysql/.inception_initialized
if [ ! -f "$MARKER" ]; then
    if [ ! -d "/var/lib/mysql/mysql" ]; then
        echo "Initializing data directory..."
        mysql_install_db --user=mysql --datadir=/var/lib/mysql > /dev/null
    fi

    # Start the server (no networking for setup)
    echo "Starting temporary MariaDB server for setup..."
    mysqld --skip-networking --socket=/run/mysqld/mysqld.sock --user=mysql &
    pid="$!"

    # Wait for MariaDB to be ready
    echo "Waiting for MariaDB to be ready..."
    # Bounded wait (30s): never loop forever in the entrypoint
    for i in $(seq 1 30); do
        if mysqladmin --socket=/run/mysqld/mysqld.sock ping >/dev/null 2>&1; then
            break
        fi
        if [ "$i" -eq 30 ]; then
            echo "Error: temporary MariaDB did not start after 30s" >&2
            exit 1
        fi
        sleep 1
    done
    echo "MariaDB is ready!"

    # Run setup SQL: create database and users
    echo "Running setup SQL..."
    mysql --socket=/run/mysqld/mysqld.sock -u root << EOF
ALTER USER 'root'@'localhost' IDENTIFIED BY '${MYSQL_ROOT_PASSWORD}';
CREATE DATABASE IF NOT EXISTS \`${MYSQL_DATABASE}\`;
CREATE USER IF NOT EXISTS '${MYSQL_USER}'@'%' IDENTIFIED BY '${MYSQL_PASSWORD}';
GRANT ALL PRIVILEGES ON \`${MYSQL_DATABASE}\`.* TO '${MYSQL_USER}'@'%';
FLUSH PRIVILEGES;
EOF

    # Shut down temporary server
    echo "Shutting down temporary MariaDB..."
    mysqladmin --socket=/run/mysqld/mysqld.sock -u root -p"${MYSQL_ROOT_PASSWORD}" shutdown

    # Wait for shutdown
    wait "$pid" || true
    touch "$MARKER"
else
    echo "Data directory already initialized, skipping setup."
fi

# Start MariaDB normally (with networking) as PID 1
echo "Starting MariaDB..."
exec mysqld --user=mysql --datadir=/var/lib/mysql --socket=/run/mysqld/mysqld.sock
