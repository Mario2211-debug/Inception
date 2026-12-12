# Developer Documentation

## Repository layout

```
.
├── Makefile                     # entry point: secrets / build / up / down / clean / fclean / re
├── secrets/                     # passwords (git-ignored), mounted as Docker secrets
│   ├── db_root_password.txt     # MariaDB root password
│   ├── db_password.txt          # MariaDB user password (used by WordPress)
│   └── credentials.txt          # WordPress users' passwords (KEY=VALUE)
└── srcs/
    ├── .env                     # non-secret settings (git-ignored)
    ├── env.example              # template for .env (committed, no passwords)
    ├── docker-compose.yml
    └── requirements/
        ├── mariadb/   Dockerfile, conf/50-server.cnf, tools/init_db.sh
        ├── wordpress/ Dockerfile, conf/www.conf,      tools/setup_wordpress.sh
        └── nginx/     Dockerfile, conf/nginx.conf,     tools/generate_ssl.sh
```

## Setting up from scratch

Prerequisites: a Linux VM with Docker Engine, the Compose plugin and `make`.

```bash
sudo usermod -aG docker $USER      # then log out and back in
echo "127.0.0.1 mafonso.42.fr" | sudo tee -a /etc/hosts
```

Create `srcs/.env` from the template and adjust it:

```bash
cp srcs/env.example srcs/.env
```

```env
DOMAIN_NAME=mafonso.42.fr
MYSQL_DATABASE=wordpress_db
MYSQL_USER=wp_user
# ...
WP_TITLE=Inception
WP_ADMIN_USER=mafonso          # must not contain "admin" / "administrator"
WP_ADMIN_EMAIL=mafonso@student.42.fr
WP_USER=writer
WP_USER_EMAIL=writer@student.42.fr
```

`.env` holds **no passwords**. They live only in `secrets/`.

Then run `make`. The `secrets` target runs first and creates any secret file
that is missing or empty, with a random password:

| File | Content |
|------|---------|
| `secrets/db_root_password.txt` | the password only |
| `secrets/db_password.txt` | the password only |
| `secrets/credentials.txt` | `WP_ADMIN_PASSWORD=...` and `WP_USER_PASSWORD=...`, one per line |

Existing files are never overwritten. To choose your own passwords, write
these files before the first `make`:

```bash
mkdir -p secrets
printf '%s' 'my-root-password' > secrets/db_root_password.txt
printf '%s' 'my-db-password'   > secrets/db_password.txt
printf 'WP_ADMIN_PASSWORD=%s\nWP_USER_PASSWORD=%s\n' 'admin-pass' 'user-pass' > secrets/credentials.txt
chmod 600 secrets/*.txt
```

## Build and launch

| Command | What it runs |
|---------|--------------|
| `make secrets` | creates any missing or empty file in `secrets/` with random passwords |
| `make build` | `make secrets`, then `docker compose -f srcs/docker-compose.yml build` |
| `make up` | `make secrets`, creates `/home/$USER/data/{mariadb,wordpress}`, then `docker compose ... up -d` |
| `make down` | `docker compose ... down` |
| `make re` | full reset and rebuild (**deletes the data**) |

Do **not** run `make` with `sudo`. `$USER` would become `root` and the
volumes would point to `/home/root/data`.

## How each container starts

Each image's `ENTRYPOINT` is a script that prepares the service and then
`exec`s the daemon in the foreground, so the daemon becomes PID 1. There
are no `tail -f` or `sleep infinity` hacks.

### mariadb, `tools/init_db.sh`
1. Reads `MYSQL_ROOT_PASSWORD` and `MYSQL_PASSWORD` from the files named in
   `*_FILE` (the Docker secrets).
2. `chown`s `/var/lib/mysql` to `mysql`, because the bind-mounted
   directory starts out owned by the host user.
3. **On the first run only** (no `/var/lib/mysql/.inception_initialized`
   yet): runs `mysql_install_db`, starts a temporary server with
   `--skip-networking`, sets the root password, creates the database and
   `MYSQL_USER@'%'`, shuts down, then writes the marker. If the setup is
   interrupted, it is retried on the next start. The wait for the temporary
   server is bounded (30 s), so the entrypoint never loops forever.
4. `exec mysqld` listening on `0.0.0.0:3306` (see `conf/50-server.cnf`).

### wordpress, `tools/setup_wordpress.sh`
WP-CLI (`wp`) is installed in the image by the Dockerfile.

1. Reads the DB password from `WORDPRESS_DB_PASSWORD_FILE`, and the
   WordPress users' passwords from `WP_CREDENTIALS_FILE`
   (`/run/secrets/credentials`). The file is parsed with `grep`, never
   `source`d, so its content is never executed.
2. Stops with an error if a required variable is missing, or if
   `WP_ADMIN_USER` contains "admin".
3. If `wp-config.php` is missing: downloads WordPress, writes
   `wp-config.php` with the DB settings and fresh salts.
4. Waits for MariaDB with a PHP `mysqli` connection, at most 30 tries of
   2 s each. No `mariadb-client` is needed.
5. `wp core install` (site URL, title, administrator) if WordPress is not
   installed yet, then `wp user create` for the second user (role
   `author`) if it does not exist yet. Steps 3 to 5 are skipped when they
   are already done, so a restart changes nothing.
6. `chown -R www-data:www-data` on the site files, then `exec php-fpm8.2 -F`,
   listening on port 9000 (see `conf/www.conf`).

### nginx, `tools/generate_ssl.sh`
1. Generates a self-signed certificate for `$DOMAIN_NAME` if none exists.
2. Replaces `${DOMAIN_NAME}` in `nginx.conf` with the real value, since
   nginx does not expand environment variables.
3. `nginx -t`, then `exec nginx -g "daemon off;"`.
4. Listens only on 443, accepts TLS 1.2/1.3 only, and sends `*.php` to
   `wordpress:9000`.

## Managing containers and volumes

```bash
docker compose -f srcs/docker-compose.yml ps
docker compose -f srcs/docker-compose.yml logs -f <service>
docker exec -it mariadb mysql -u root -p          # root password from secrets
docker exec -it wordpress bash
docker compose -f srcs/docker-compose.yml up -d --build <service>   # rebuild one service
docker volume ls
docker volume inspect srcs_mariadb_data           # check .Options.device
```

## Where the data lives

| Volume | Container path | Host path |
|--------|----------------|-----------|
| `srcs_mariadb_data`   | `/var/lib/mysql` | `/home/mafonso/data/mariadb`   |
| `srcs_wordpress_data` | `/var/www/html`  | `/home/mafonso/data/wordpress` |

The data survives `make down` and rebuilds. Only `make fclean` deletes it.
On the host, the files show odd owners such as `syslog` or `www-data`: the
host is showing the container users' UIDs.

## Troubleshooting

- **`Volume ... exists but doesn't match configuration`**: an old volume
  points to a different path. Run `make down && docker volume rm srcs_mariadb_data srcs_wordpress_data && make up`.
  This does not delete the host files.
- **WordPress shows "Error establishing a database connection"**: the
  MariaDB user was created with another password. Reset it with
  `make fclean && make`, or change the user's password in MariaDB.
- **`io_uring_queue_init() failed with EPERM`** in the MariaDB logs is a
  harmless warning. MariaDB falls back to libaio.
