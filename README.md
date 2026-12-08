This repository contains the source code for our official DomainMOD Docker container on Docker Hub:

<https://hub.docker.com/r/domainmod/domainmod>

Each image is built from the DomainMOD release it's tagged with: the build clones DomainMOD from GitHub, then copies in a `git archive` export of that release tag, so the image holds the same files as the release zip, and the application code isn't kept in this repository.

## Running with Docker Compose

[`docker-compose.yml`](docker-compose.yml) runs DomainMOD with a MariaDB database. Download it and [`.env.example`](.env.example) into a new folder, then:

1. Copy `.env.example` to `.env` and make it private (`chmod 600 .env`) before you add any passwords. The passwords live there, not in the Compose file.
2. Set `DOMAINMOD_PASSWORD` and `MARIADB_ROOT_PASSWORD` in `.env`. Use letters and numbers only, such as the output of `openssl rand -hex 24`.
3. Run `docker compose up --wait`, which returns once both containers pass their healthchecks, then open `http://your-server:8080` (or the port you set as `DOMAINMOD_PORT`). If it reports an error instead, `docker compose ps` and `docker compose logs` show what went wrong.

The first time you open it, the installer asks you to choose the administrator account's username and password. Run it before you do anything else, since until it's finished, anyone who can reach the port can set it up.

The MariaDB image has no 32-bit ARM (armv7) build, so on a 32-bit ARM system, use a MariaDB or MySQL image that has one, and change the `db` service's settings and healthcheck to match that image.

## Keeping your data

All of DomainMOD's data (your domains, settings, and users) is in the MariaDB database, so the database volume (`db` in the Compose file, mounted at `/var/lib/mysql`) is the one to keep and back up. The app volume (`app`, mounted at `/var/www/html`) holds DomainMOD's files, the config file the container writes on every start, and a few caches, so it can be recreated, though not while a restore is still finishing, since its progress is kept in the `temp` folder. Run `docker compose down` (without `-v`), remove only that volume (`docker volume ls` shows its full name), then run `docker compose up --wait`. Don't use `docker compose down -v` for this, since it also removes the database volume. DomainMOD's own backup (Administration -> Backup & Restore) also saves everything in the database.

Keep a copy of `.env` too: the database passwords and the MFA key aren't in the database or its backups. MariaDB only reads its passwords from `.env` the first time it starts, so to change one later, change it in MariaDB first, then in `.env`, then run `docker compose up --wait` to create the containers again with the new value.

## Healthcheck

The image's healthcheck asks the container's web server for `/manifest.php` every 30 seconds. It's a small page that runs PHP but needs no database and no sign-in, so the container shows as healthy once DomainMOD is being served, and a database outage doesn't mark it unhealthy. The page is in DomainMOD 4.26.0 and later. The Compose file has the same check, so it also covers the 4.26.0 image, which was built before the healthcheck was added. In the Compose file, the app waits for the database's own healthcheck before it starts.

## Upgrading

The image sets `DOMAINMOD_INSTALL_TYPE=docker`, so DomainMOD's Upgrade page (Administration -> Upgrade, in 4.27.0 and later) knows it's running in this image and shows the Docker steps: pull the new image, then create the container again from it. Each minor release has its own tag, so the `4` and `4.27` tags stay on 4.27.0, and the `5.0` tag stays on 5.0.0. If your Compose file or `docker run` command names one of them, or an exact version such as `5.0.0`, change it to `5.01.0` for this release, or to `5` or `latest`, which also pick up later releases. The `5.01` tag picks up 5.01.0's fixes while they're the newest release.

## Task Scheduler

The container runs DomainMOD's Task Scheduler for you: cron inside the container runs `cron.php` every 10 minutes, so there's no cron job to set up on the host. It runs from the command line, so it works whether or not you've given `cron.php` a key in `config.inc.php`.

## File ownership (PUID and PGID)

As of the 4.27.0 image, Apache runs as the image's `domainmod` user instead of `www-data`. That's the same user the Task Scheduler's cron job runs as, so both can write to DomainMOD's `temp` folder. If you mount a file for DomainMOD to read from outside `/var/www/html`, such as a CA certificate for an encrypted database connection, make sure the `domainmod` user can read it.

`PUID` and `PGID` set the user and group IDs of that `domainmod` user, and default to `1000` and `1000`. Each time the container starts, it gives `domainmod` these IDs and makes it the owner of everything in `/var/www/html`. With a named volume, such as the Compose file's `app` volume, the defaults are fine. If you mount a folder from the host at `/var/www/html` instead, start with an empty folder (a new container copies DomainMOD into it), and set them to the IDs of the host user who should own the files (`id your-username` shows them). Pick IDs that no other user or group inside the container already has, apart from group `100`. On Unraid, the template uses `99` and `100`, Unraid's usual `nobody` user and `users` group.

## Optional encrypted database connections

DomainMOD 4.24.0 and later can encrypt the connection to the database and check the server's certificate. Set these environment variables to add the matching settings to `config.inc.php` (with the Compose file, add them to the app's `environment` section):

- `DOMAINMOD_DB_SSL_MODE`: `auto` (the default when it's not set), `verify`, or `off`
- `DOMAINMOD_DB_SSL_CA`: for `verify`, the path inside the container to the CA certificate that signed the database server's certificate (mount it into the container); the system's trusted CAs are used when it's not set

See the User Guide for details: <https://domainmod.org/docs/userguide/database-encryption/>

## Recommended MFA key

DomainMOD 4.27.0 and later can encrypt each user's MFA secret, and 5.0.0 and later every saved credential too (registrar and SSL provider account passwords, API keys, API secrets, and Account IDs, the Data Warehouse servers' API tokens and remote access keys, and the SMTP password), so a copy of the database (such as a backup) doesn't give them away. We recommend setting `DOMAINMOD_SECRET_KEY` to a long random value when you first create the container, before anyone turns on MFA or saves a credential. To make one, run `openssl rand -hex 32` on the host. When the variable is set, the container adds the matching setting to `config.inc.php` and keeps the variable out of the web server's and the Task Scheduler's processes. Docker itself still keeps it in the container's settings, so `docker inspect` and commands run with `docker exec` can see it. Values saved before the key was set are encrypted by DomainMOD's daily System Cleanup task, or right away with Administration -> Cleanup -> Encrypt Saved Credentials, so backups taken before then still include them unencrypted.

Keep the key safe with your other container settings, such as your Compose `.env` file or a password manager: it isn't in DomainMOD's backups. Use the same value whenever you create the container again or restore a backup on a new server. If the key is lost, the saved credentials have to be entered again, and users with MFA on need a recovery code or an administrator's reset to sign in.

To change the key, set `DOMAINMOD_PREVIOUS_SECRET_KEY` to the old one and `DOMAINMOD_SECRET_KEY` to the new one, then create the container again. If `DOMAINMOD_PREVIOUS_SECRET_KEY` is still set from an earlier change, wait until Administration -> MFA Key says it can come out before you replace it. If your `docker-compose.yml` is from before 5.0.0, add `DOMAINMOD_PREVIOUS_SECRET_KEY: ${DOMAINMOD_PREVIOUS_SECRET_KEY:-}` under its `environment:` first, or the container won't get the old key. DomainMOD reads values with either key while they're encrypted again with the new one. Remove `DOMAINMOD_PREVIOUS_SECRET_KEY` once Administration -> MFA Key says it can come out, create the container again, and keep a copy of the old key for as long as you keep backups that need it. See the User Guide for the steps: <https://domainmod.org/docs/userguide/security/#changing-the-key>

## Single sign-on

DomainMOD 5.0.0 and later can sign people in through your identity provider with single sign-on (OpenID Connect). It's set up on Administration -> Single Sign-On, with no environment variables of its own (apart from `DOMAINMOD_SSO_HOST_EXCEPTIONS` when outbound requests are limited, see Outbound requests, below), but it needs HTTPS. The Full DomainMOD URL in Administration -> System Settings has to be the installation's `https://` address (with its subfolder, if it has one, which `DOMAINMOD_WEB_ROOT` has to match), and HTTPS has to be forced in `helpers/top.php` on the app volume, a PHP file that starts with `<?php` and sets `$force_https = 1;`. That file isn't in the image, so create it if it isn't there, and again if you create the app volume again. Behind a reverse proxy, the proxy has to pass on the public `Host` header (with its port when it isn't 443) and set `X-Forwarded-Proto` to `https` itself, replacing any value it's sent. Only the proxy should be able to reach the container's own port, so keep the published port (`DOMAINMOD_PORT`) off any network other people can reach. See the User Guide for details: <https://domainmod.org/docs/userguide/single-sign-on/>

## Behind a reverse proxy

Behind a reverse proxy, every visitor seems to come from the proxy's own address, so DomainMOD's Sign-In Log (Administration -> Sign-In Log, in 5.01.0 and later) shows that address, and its wrong-password limits can't tell visitors apart. Set `DOMAINMOD_TRUSTED_PROXIES` to the proxy's address as the container sees it, and the container writes it into `config.inc.php` as `$trusted_proxies`, so DomainMOD reads each visitor's address from the `X-Forwarded-For` header the proxy adds. The address the Sign-In Log shows for your own sign-ins before you set it is the one to use, such as `172.18.0.2` for a proxy container on the same Docker network, or the network's gateway address for a proxy on the host. CIDR ranges such as `172.18.0.0/24` are allowed, and more than one entry is separated by commas. A container's address can change when it's created again, so give the proxy container a fixed address on its network (`ipv4_address` in Compose, which needs a `subnet` set for that network), or update the variable and create the DomainMOD container again whenever the address changes. An entry that isn't an address or a range is left out.

List only the proxies that forward requests to DomainMOD, never a whole private range that your visitors also use, since a visitor at a listed address could then write any address they like. Each listed proxy must add the address it received the request from to the end of `X-Forwarded-For` (as nginx's `$proxy_add_x_forwarded_for`, Caddy, and Traefik do), never pass on the header it was sent unchanged. Only the proxy should be able to reach the container's own port, since Docker can relay a request that reaches the published port directly (over IPv6, for example) from the same gateway address, with any `X-Forwarded-For` it likes. For a proxy on the host, publish the port on the loopback address only, such as `DOMAINMOD_PORT=127.0.0.1:8080`, and for a proxy container on the same Docker network, which reaches the container's port 80 directly, remove the `ports:` lines from the Compose file. If your `docker-compose.yml` is from before 5.01.0, add `DOMAINMOD_TRUSTED_PROXIES: ${DOMAINMOD_TRUSTED_PROXIES:-}` under its `environment:` first. See the User Guide for details: <https://domainmod.org/docs/userguide/security/#for-administrators>

## Outbound requests

In DomainMOD 5.01.0 and later, lookups and the hosts an administrator enters never connect to cloud metadata (such as `169.254.169.254`) or the other link-local and special-use addresses. By default, the hosts an administrator enters (Data Warehouse servers, the SMTP server, the single sign-on provider, the For Sale publishing server, and system notification channels with This server is on a private network ticked) may be on a private address, such as a server on your LAN. These optional variables change that, and the container writes each one into `config.inc.php` when it's set:

- `DOMAINMOD_PRIVATE_HOSTS`: `allow` (the default when it's not set) or `block`. With `block`, apart from the exceptions below, every outbound request goes only to public addresses, and the Data Warehouse, SMTP, single sign-on, and For Sale publishing use only their usual ports (2087, 2086, or 443, then 25, 465, 587, or 2525, then 443, then 22, 21, or 990).
- `DOMAINMOD_SMTP_HOST_EXCEPTIONS`, `DOMAINMOD_DW_HOST_EXCEPTIONS`, `DOMAINMOD_SSO_HOST_EXCEPTIONS`, and `DOMAINMOD_PUBLISH_HOST_EXCEPTIONS`: with `block`, the exact `host:port` pairs each feature may still reach, separated by commas (such as `relay.internal:587` or `[fd00::25]:587` for an IPv6 address). An exception applies only to the feature it's listed for, but if any pair can't be read, none of them applies, and Administration -> System Information says so. Use only an IP address, or a name whose DNS (or `/etc/hosts` entry) only you control.
- `DOMAINMOD_BLOCKED_RANGES`: more address ranges, separated by commas (such as `203.0.113.0/24`), that no request DomainMOD makes itself may reach, in either mode. If one can't be read, every request DomainMOD makes itself fails until it's fixed, and Administration -> System Information says why.

If your `docker-compose.yml` is from before 5.01.0, add the variables you use under its `environment:` first, in the same form as the others, such as `DOMAINMOD_PRIVATE_HOSTS: ${DOMAINMOD_PRIVATE_HOSTS:-}`. See the User Guide for details: <https://domainmod.org/docs/userguide/security/#outbound-requests>

## App stores

This repository also holds the templates that self-hosting app stores use to list DomainMOD, in the [`templates`](templates) folder:

- **Unraid Community Applications:** [`templates/unraid/domainmod.xml`](templates/unraid/domainmod.xml), with the repository's profile in [`ca_profile.xml`](ca_profile.xml). It runs the `latest` image on its own, so install a MariaDB container from Community Apps first and enter its database details in the template.

## License

Copyright (c) 2021-2026 Greg Chetcuti <greg@chetcuti.com>

Released under the GNU General Public License v3.0. See [LICENSE](LICENSE).
