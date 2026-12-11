# User Documentation

## What this stack provides

A WordPress website served over HTTPS at **https://mafonso.42.fr**:

- **nginx**: the web server and the only public entry point (port 443, TLS 1.2/1.3).
- **WordPress**: the website and its admin panel, running on PHP-FPM.
- **MariaDB**: the database that stores posts, users and settings.

## Starting and stopping

Run every command from the repository root.

```bash
make        # first run: create the data folders, build the images, start everything
make up     # start (images already built)
make down   # stop; the website data is kept
```

Run `make fclean` only to delete **everything**, including all website content.

## Accessing the website

1. Make sure `/etc/hosts` contains `127.0.0.1 mafonso.42.fr`.
2. Open <https://mafonso.42.fr>. The certificate is self-signed, so the
   browser shows a warning. Choose "Advanced → Proceed".
3. Admin panel: <https://mafonso.42.fr/wp-admin>.

HTTP (port 80) is deliberately not served. Only `https://` works.

## Credentials

| What                     | Where                                     |
|--------------------------|-------------------------------------------|
| Database root password   | `secrets/db_root_password.txt`            |
| WordPress DB user password | `secrets/db_password.txt`               |
| Database name / user     | `srcs/.env` (`MYSQL_DATABASE`, `MYSQL_USER`) |
| Other credentials        | `secrets/credentials.txt`                 |

These files are listed in `.gitignore` and must never be committed. To change
a database password after the first start, change it in MariaDB too. The
simplest way is `make fclean && make`, which resets all data.

## Checking that everything works

```bash
docker ps                      # nginx, wordpress and mariadb should be "Up"
docker logs mariadb            # should end with "ready for connections"
docker logs wordpress          # should end with "Starting PHP-FPM..."
docker logs nginx              # should end with "Starting Nginx..."
curl -kI https://mafonso.42.fr # should answer HTTP 200 or 302
```

If a container keeps restarting, its `docker logs <name>` output shows why.
