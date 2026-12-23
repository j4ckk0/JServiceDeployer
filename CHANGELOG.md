# Changelog

## 1.4.0 (2026-12-23)

- **New name:** the project, Windows Service Scripts until now, is JServiceDeployer, at
  https://github.com/j4ckk0/JServiceDeployer. The release zips are now `JServiceDeployer-<product>-<version>.zip`;
  those of the releases up to 1.3.0 keep their names. The scripts and the services they deploy keep theirs.
- **ActiveMQ Classic:** `scripts/windows/activemq/` deploys an Apache ActiveMQ Classic 6.4 broker from its zip as a
  Windows service run by procrun, with the same `bin\service.bat` commands as the others. The broker keeps the
  configuration the zip ships; the deployer reports what of it is not for production. Options: `/java-home`,
  `/heap-min`, `/heap-max` (default 1024 MB each, as ActiveMQ's launchers), `/startup`, `/recovery`, `/nostart`.
  Its release zip is `JServiceDeployer-activemq-<version>.zip`, and the Windows CI tests it.
- **Shared subroutines:** `deploy-common.bat` gains the install-folder check (no `;` or `#`, on which procrun splits
  its options), which the Keycloak deployer lacked; the `.sha512` check, which ApacheDS's deployer had alone; and an
  optional highest Java version, above which the deployer warns.

## 1.3.0 (2026-12-15)

- **Windows CI:** `.github/workflows/windows-deployers.yml` builds the release zips from each push, then deploys
  Keycloak and ApacheDS from them on a GitHub-hosted Windows Server 2025 runner. It checks each service, a stop and
  start, and its removal, with the trial setup, PostgreSQL and the first administrator for Keycloak, and the default
  instance, then ports, LDAPS, the new password and firewall rules for ApacheDS. The tests are in `tests/windows/`.
  Its first green run is the first time the `.bat` scripts ran on Windows; the README lists what it does not cover.
- **Shared subroutines:** the steps both deployers had their own copy of now live in one file,
  `scripts/windows/deploy-common.bat`: Java and procrun pin checks, checksums, unzip, port and size checks, firewall
  rules, recovery, and the error and rollback path. Each release zip gains this file, which must stay next to the
  deployer, as its `README.txt` says. The deployers are meant to behave as before, apart from ApacheDS's Java version error, which now names
  ApacheDS. The Windows CI runs them.

## 1.2.0 (2026-12-13)

- **Keycloak options:** `/db VENDOR` with `/db-url URL`, or `/db-host`, `/db-port` and `/db-name`, and
  `/db-username USER`, whose password comes from `KC_DB_PASSWORD` or a prompt; `/admin-user NAME`, which creates the
  temporary administrator before the first start; `/health-enabled`, `/metrics-enabled`, `/features "LIST"`,
  `/features-disabled "LIST"`, `/proxy-trusted-addresses "LIST"`, `/hostname-admin URL`, and `/provider FILE`,
  repeatable, for providers and JDBC drivers. With `/db`, the trial setup keeps that database.
- **ApacheDS options:** `/config FILE`, `/ldap-port`, `/ldaps-port`, `/bind-address`, `/no-anonymous`,
  `/keystore FILE` for LDAPS, `/admin-password`, which replaces the well-known administrator password once ApacheDS
  runs, and `/firewall` and `/firewall-ldaps`, which need it. New exit code 4: ApacheDS runs, or is not listening yet,
  but the password could not be changed. The deployer's final report now reads the ports, address and anonymous access from `config.ldif`.

## 1.1.0 (2026-12-13)

- **ApacheDS:** `scripts/windows/apacheds/` deploys Apache Directory Server from its zip and procrun's as a Windows
  service, with a Tomcat-style `bin\service.bat`: `deploy-apacheds-service.bat [/java-home DIR] [/heap-min MB]
  [/heap-max MB] [/startup MODE] [/recovery] [/nostart] APACHEDS_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]`.
  It runs the zip's default instance as shipped, and says to change its administrator password first. Tested on
  Linux with Java 11, 17, 21 and 25; not yet run on Windows. Its release is
  `windows-service-scripts-apacheds-<version>.zip`.
- The Keycloak scripts moved to `scripts/windows/keycloak/`, to make room for other products; the procrun pin,
  `procrun-release.properties`, stays in `scripts/windows/`, shared.
- Releases have one zip per product. Keycloak's is now `windows-service-scripts-keycloak-<version>.zip`.

## 1.0.0 (2026-12-13)

First release.

### What it does

Deploys Keycloak™ as a Windows service run by Apache Commons Daemon procrun, the way Apache Tomcat is:
- **`deploy-keycloak-service.bat`** takes the Keycloak zip and the procrun zip, downloaded beforehand, and needs
  nothing else, network included.
  - **Two zips only:** it installs a trial setup that runs at once: plain HTTP on port 8080, the embedded database,
    not for production.
  - **Production:** its options cover:
    - a `keycloak.conf` of your own;
    - HTTPS with PEM files or a keystore;
    - trusted CAs, and client certificates (mutual TLS);
    - ports, and Windows Firewall rules;
    - a reverse proxy;
    - Java heap, startup type and recovery.
- **`service.bat`**, which the deployer copies into Keycloak's `bin\`, then manages the service with the commands of
  Tomcat's `bin\service.bat`: `install|remove [service_name [--rename]] [--user username]`.

The release zip holds only what deploys Keycloak, in one folder:
- `deploy-keycloak-service.bat`;
- `service.bat`;
- `procrun-release.properties`, procrun's pinned checksum;
- a short `README.txt`;
- `LICENSE`.

The documentation is on GitHub:
- the README;
- `docs/HOWTO.md`, a step-by-step guide;
- their HTML versions.

### Tested

On Linux, with Keycloak 26.8.2 and procrun 1.6.1:
- the Java options and start command the service uses, and a clean stop;
- the trial setup;
- HTTPS with PEM files and with keystores, including passwords with special characters;
- trusted CAs, mutual TLS in both modes, and the management interface's own settings;
- the reverse proxy setup;
- the keystore password code, under PowerShell 7.

### Not tested yet

The `.bat` scripts themselves have not run on Windows yet. Before relying on them, run the checks listed in the
README, under "What was tested". Points to watch:
- whether `sc` prints `STOPPED` in English on a translated Windows;
- keytool's warnings under Windows PowerShell 5.1;
- the folder permissions the deployer sets;
- finding Java through `java` on PATH.

### Requirements

- 64-bit Windows 10 1803, Windows Server 2019 or later.
- A 64-bit Java 21 or later.
- Keycloak 26.8.2 (other versions: compare their `bin\kc.bat` Java options with those of `bin\service.bat`).
- Apache Commons Daemon procrun 1.6.1, as pinned in `procrun-release.properties`.
