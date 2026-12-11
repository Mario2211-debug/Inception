# Developer Documentation

## Repository layout

```
.
├── Makefile                     # entry point: build / up / down / clean / fclean / re
├── secrets/                     # passwords (git-ignored), mounted as Docker secrets
│   ├── db_root_password.txt
│   ├── db_password.txt
│   └── credentials.txt
└── srcs/
    ├── .env                     # non-secret settings (git-ignored)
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

Create `srcs/.env`:

```env
DOMAIN_NAME=mafonso.42.fr
MYSQL_DATABASE=wordpress_db
MYSQL_USER=wp_user
```

Create the secrets. Each file holds only the password:

```bash
mkdir -p secrets
printf '%s' 'change-me-root' > secrets/db_root_password.txt
printf '%s' 'change-me-user' > secrets/db_password.txt
touch secrets/credentials.txt
```

Then run `make`.

## Build and launch

| Command | What it runs |
|---------|--------------|
| `make build` | `docker compose -f srcs/docker-compose.yml build` |
| `make up` | creates `/home/$USER/data/{mariadb,wordpress}`, then `docker compose ... up -d` |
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
   interrupted, it is retried on the next start.
4. `exec mysqld` listening on `0.0.0.0:3306` (see `conf/50-server.cnf`).

### wordpress, `tools/setup_wordpress.sh`
1. Reads the DB password from `WORDPRESS_DB_PASSWORD_FILE`.
2. If `wp-config.php` is missing: downloads WordPress, writes
   `wp-config.php` with the DB settings and fresh salts, then sets the
   owner to `www-data`.
3. `exec php-fpm8.2 -F`, listening on port 9000 (see `conf/www.conf`).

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
