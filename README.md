This repository contains the source code for our official DomainMOD Docker container on Docker Hub:

<https://hub.docker.com/r/domainmod/domainmod>

Each image is built from the DomainMOD release it's tagged with: the build clones DomainMOD from GitHub at that release tag, so the application code isn't kept in this repository.

## Upgrading

The image sets `DOMAINMOD_INSTALL_TYPE=docker`, so DomainMOD's Upgrade page (Administration > Upgrade, in 4.27.0 and later) knows it's running in this image and shows the Docker steps: pull the new image, then create the container again from it.

## Task Scheduler

The container runs DomainMOD's Task Scheduler for you: cron inside the container runs `cron.php` every 10 minutes, so there's no cron job to set up on the host. It runs from the command line, so it works whether or not you've given `cron.php` a key in `config.inc.php`.

## Optional encrypted database connections

DomainMOD 4.24.0 and later can encrypt the connection to the database and check the server's certificate. Set these environment variables to add the matching settings to `config.inc.php`:

- `DOMAINMOD_DB_SSL_MODE`: `auto` (the default when it's not set), `verify`, or `off`
- `DOMAINMOD_DB_SSL_CA`: for `verify`, the path inside the container to the CA certificate that signed the database server's certificate (mount it into the container); the system's trusted CAs are used when it's not set

See the User Guide for details: <https://domainmod.org/docs/userguide/database-encryption/>

## Optional MFA key

DomainMOD 4.27.0 and later can encrypt each user's MFA secret, so a copy of the database (such as a backup) doesn't give away the second step. Set `DOMAINMOD_SECRET_KEY` to a long random value to add the matching setting to `config.inc.php`. Secrets saved before the key was set are encrypted the next time each user signs in with a code from their authenticator app, so backups taken before then still include them.

Keep the key safe with your other container settings, such as your Compose file or a password manager: it isn't in DomainMOD's backups. Use the same value whenever you create the container again or restore a backup on a new server. If the key is lost or changed, users with MFA on need a recovery code or an administrator's reset to sign in.
