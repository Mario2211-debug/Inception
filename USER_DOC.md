# User Documentation

## What this stack provides

A WordPress website served over HTTPS at **https://mafonso.42.fr**:

- **nginx**: the web server and the only public entry point (port 443, TLS 1.2/1.3).
- **WordPress**: the website and its admin panel, running on PHP-FPM.
- **MariaDB**: the database that stores posts, users and settings.

## Starting and stopping

Run every command from the repository root.

```bash
make        # first run: create missing secrets and data folders, build the images, start everything
make up     # start (images already built)
make down   # stop; the website data is kept
```

Run `make fclean` only to delete **everything**, including all website content.

## Accessing the website

1. Make sure `/etc/hosts` contains `127.0.0.1 mafonso.42.fr`.
2. Open <https://mafonso.42.fr>. The certificate is self-signed, so the
   browser shows a warning. Choose "Advanced → Proceed".
3. Admin panel: <https://mafonso.42.fr/wp-admin>. Log in with the
   administrator account (see **Credentials** below).

WordPress is installed automatically on the first start. There is no
installation wizard to complete.

HTTP (port 80) is deliberately not served. Only `https://` works.

## Credentials

| What | Where |
|------|-------|
| WordPress administrator: username / email | `srcs/.env` (`WP_ADMIN_USER`, `WP_ADMIN_EMAIL`) |
| WordPress administrator: password | `secrets/credentials.txt` (`WP_ADMIN_PASSWORD=...`) |
| Second WordPress user (author): username / email | `srcs/.env` (`WP_USER`, `WP_USER_EMAIL`) |
| Second WordPress user: password | `secrets/credentials.txt` (`WP_USER_PASSWORD=...`) |
| Database root password | `secrets/db_root_password.txt` |
| WordPress DB user password | `secrets/db_password.txt` |
| Database name / user | `srcs/.env` (`MYSQL_DATABASE`, `MYSQL_USER`) |

To see the administrator password:

```bash
grep WP_ADMIN_PASSWORD secrets/credentials.txt
```

If a secret file is missing or empty, `make` creates it with a random
password. Existing files are never overwritten.

The `secrets/` folder and `srcs/.env` are listed in `.gitignore` and must
never be committed.

**Changing a password.** Passwords are applied only on the very first start,
when the database and the WordPress users are created. Editing a file later
has no effect on its own. Either:

- reset everything with `make fclean && make` (this **deletes all website
  content**), or
- change the password in the application as well: in the WordPress admin
  panel (*Users → Profile*) for WordPress users, or with `ALTER USER` in
  MariaDB for database users. For the WordPress DB user, also update
  `DB_PASSWORD` in `wp-config.php`.

## Checking that everything works

```bash
docker ps                      # nginx, wordpress and mariadb should be "Up"
docker logs mariadb            # should end with "ready for connections"
docker logs wordpress          # should end with "Starting PHP-FPM..."
docker logs nginx              # should end with "Starting Nginx..."
curl -kI https://mafonso.42.fr # should answer HTTP 200

# the two WordPress users (one administrator, one author)
docker exec wordpress wp user list --allow-root --fields=user_login,roles
```

If a container keeps restarting, its `docker logs <name>` output shows why.
