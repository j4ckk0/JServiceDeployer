# Changelog

## 1.0.0 (2026-12-13)

- The release holds only what deploys Keycloak, in one folder: `deploy-keycloak-service.bat`, `service.bat`,
  `procrun-release.properties`, a short `README.txt`, and `LICENSE`. The documentation and the undeployer stay on
  GitHub; a deployed service is removed with its `bin\service.bat remove`.
- The deployer's messages point to `README.txt`, `/?` and the GitHub page instead of the documentation files.

## 0.1.1 (2026-12-13)

- The download scripts are maintainer tools, no longer part of releases: `download-keycloak.bat` and
  `download-procrun.bat` move from `scripts/windows/` to `scripts/`, next to their Linux versions.
- `docs/HOWTO.md`, step 1, now says where to download the two zips, and how the deployer checks them.
- The deployer's help no longer mentions the download scripts.
- Given only the two zips, the deployer installs a trial setup that runs at once: plain HTTP on port 8080, no fixed
  hostname, the embedded database, marked "not for production". `/conf`, `/cert`, `/keystore` or `/hostname` make it
  a production setup, as before.
- The deployer finds Java without `JAVA_HOME`: through `/java-home`, `JAVA_HOME`, or `java` on PATH.
- `docs/HOWTO.md` starts with the trial, from the two zips only, then goes to production.

## 0.1.0 (2026-12-13)

First release: a pre-release, as the Windows scripts have not run on Windows yet.

### What it does

Deploys Keycloak™ as a Windows service run by Apache Commons Daemon procrun, the way Apache Tomcat is:
- **`deploy-keycloak-service.bat`** takes the Keycloak zip and the procrun zip, downloaded beforehand, and needs
  nothing else, network included. It unzips Keycloak, secures its folders, configures it, and installs and starts
  the service. Its options cover:
  - a `keycloak.conf` of your own;
  - HTTPS with PEM files or a keystore;
  - trusted CAs, and client certificates (mutual TLS);
  - ports, and Windows Firewall rules;
  - a reverse proxy;
  - Java heap, startup type and recovery.
- **`bin\service.bat`**, which the deployer copies into Keycloak's folder, then manages the service with the commands
  of Tomcat's `bin\service.bat`: `install|remove [service_name [--rename]] [--user username]`.
- **`undeploy-keycloak-service.bat`** removes the service and its firewall rules.
- **`download-keycloak` and `download-procrun`**, in `.bat` and `.sh` versions, download and check the two zips.
- **`docs/HOWTO.md`** is a step-by-step deployment guide; `docs/howto.html` and `docs/help.html` are its and the
  README's HTML versions.

### Tested

On Linux, with Keycloak 26.8.2 and procrun 1.6.1:
- the Java options and start command the service uses, and a clean stop;
- HTTPS with PEM files and with keystores, including passwords with special characters;
- trusted CAs, mutual TLS in both modes, and the management interface's own settings;
- the reverse proxy setup;
- the keystore password code, under PowerShell 7.

### Not tested yet

The `.bat` scripts themselves have never run on Windows. Before relying on them, run the checks listed in the
README, under "What was tested". Points to watch:
- whether `sc` prints `STOPPED` in English on a translated Windows;
- keytool's warnings under Windows PowerShell 5.1;
- the folder permissions the deployer sets.

### Requirements

- 64-bit Windows 10 1803, Windows Server 2019 or later.
- A 64-bit Java 21 or later.
- Keycloak 26.8.2 (other versions: compare their `bin\kc.bat` Java options with those of `bin\service.bat`).
- Apache Commons Daemon procrun 1.6.1, as pinned in `scripts/windows/procrun-release.properties`.

The release zip holds this project's files only: download Keycloak and procrun with the download scripts.
