*This project has been created as part of the 42 curriculum by mafonso.*

# Inception

## Description

Inception sets up a small web infrastructure with Docker Compose. Each service
runs in its own container, built from its own Dockerfile on `debian:bookworm`.
No ready-made images are pulled from Docker Hub.

| Service     | Role                                     | Port (internal) |
|-------------|------------------------------------------|-----------------|
| `nginx`     | Only entry point. Serves HTTPS (TLS 1.2/1.3) | 443 (published) |
| `wordpress` | WordPress running on PHP-FPM 8.2          | 9000            |
| `mariadb`   | Database for WordPress                     | 3306            |

```
            HTTPS :443
 browser ───────────────► nginx ──fastcgi:9000──► wordpress ──3306──► mariadb
                            │                         │                  │
                            └──── wordpress_data ─────┘            mariadb_data
                              (/home/mafonso/data/wordpress)  (/home/mafonso/data/mariadb)
```

All three containers share the `inception-network` bridge network. Only
nginx publishes a port to the host, so MariaDB and PHP-FPM can only be
reached from inside the network.

### Design choices

**Virtual Machines vs Docker.** A VM emulates hardware and boots a full
guest kernel. A container is an isolated process that shares the host
kernel. Containers start in seconds and use far less memory and disk, so
running one per service is cheap. The cost is weaker isolation than a VM
gives.

**Secrets vs Environment Variables.** Non-sensitive settings (domain,
database name, user name) live in `srcs/.env` and reach the containers as
environment variables. Passwords live in `secrets/*.txt` and are mounted
read-only at `/run/secrets/<name>` as Docker secrets. The entrypoint scripts
read them through the `*_FILE` variables. This keeps passwords out of the
images, out of `docker inspect` output and out of the process environment.

**Docker Network vs Host Network.** With `network_mode: host`, every
container would share the host's network stack and expose all its ports.
A user-defined bridge network gives the containers DNS resolution by
service name (`mariadb`, `wordpress`) and keeps everything private except
the port that is explicitly published (443).

**Docker Volumes vs Bind Mounts.** A bind mount maps any host path directly
into a container. A named volume is managed by Docker. This project uses
named volumes (`mariadb_data`, `wordpress_data`) whose local driver stores
the data under `/home/mafonso/data/`, as the subject requires. The data
survives `docker compose down` and container rebuilds.

## Instructions

Prerequisites: Docker Engine with the Compose plugin, `make`, and your user
in the `docker` group.

1. Add the domain to `/etc/hosts`:
   ```bash
   echo "127.0.0.1 mafonso.42.fr" | sudo tee -a /etc/hosts
   ```
2. Create `srcs/.env` and the files in `secrets/` (see [DEV_DOC.md](DEV_DOC.md)).
3. Build and start the stack:
   ```bash
   make
   ```
4. Open <https://mafonso.42.fr>. The certificate is self-signed, so accept
   the browser warning.

| Command      | Effect                                                         |
|--------------|----------------------------------------------------------------|
| `make`       | Create the data directories, build the images and start the stack |
| `make build` | Build the images only                                          |
| `make up`    | Start the containers                                           |
| `make down`  | Stop and remove the containers (the data is kept)              |
| `make clean` | `down` plus `docker system prune -af`                          |
| `make fclean`| `clean` plus delete the volumes and `/home/mafonso/data`       |
| `make re`    | `fclean` then `all`                                            |

For end users, see [USER_DOC.md](USER_DOC.md). For developers, see
[DEV_DOC.md](DEV_DOC.md).

## Resources

- Docker docs: <https://docs.docker.com/> (Dockerfile reference, Compose
  file reference, secrets, networking, volumes)
- MariaDB: <https://mariadb.com/kb/en/>
- NGINX: <https://nginx.org/en/docs/> (`ngx_http_ssl_module`,
  `ngx_http_fastcgi_module`)
- PHP-FPM configuration: <https://www.php.net/manual/en/install.fpm.configuration.php>
- WordPress `wp-config.php`: <https://developer.wordpress.org/advanced-administration/wordpress/wp-config/>

### AI usage

Claude (Anthropic) was used to:
- review the containers and find startup bugs: a missing WordPress
  entrypoint, a misplaced shebang in the nginx script, MariaDB ignoring the
  Docker secrets, no published port 443;
- make the MariaDB first-run initialization idempotent;
- draft this documentation.

All changes were reviewed, tested and understood before being kept.
