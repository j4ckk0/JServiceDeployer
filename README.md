# Windows Service Scripts

Scripts that run Java servers as Windows services. Today they cover [Keycloak™](https://www.keycloak.org/);
Apache Directory Server (ApacheDS) is planned.

For Keycloak: scripts to run it from its official zip: on Linux in development mode, and on
Windows as a proper service, run by [Apache Commons Daemon procrun](https://commons.apache.org/proper/commons-daemon/procrun.html)
the way Tomcat is. Once deployed, the service is managed with a `bin\service.bat` that takes the
commands of Apache Tomcat's own `bin\service.bat`.

Two zips go in, downloaded beforehand from their publishers: Keycloak's, from https://www.keycloak.org/downloads,
and procrun's, from Apache Commons Daemon. Both are third-party components, which this project never stores or
ships: the Windows deployer takes them, with a Java 21+, to install the service. Its options cover the usual production needs: HTTPS certificates or keystores, trusted CAs, client certificates
(mutual TLS), ports, firewall rules, a reverse proxy, Java memory and Windows service settings.

**To deploy on Windows, follow [docs/HOWTO.md](docs/HOWTO.md)**: a step-by-step guide for one typical production
setup. This README is the reference: every script, option and limit.

## The scripts

| Script | Runs on | What it does |
|---|---|---|
| `scripts/download-keycloak.sh` | Linux | Downloads Keycloak's zip, and its `.sha1`, into `externals/keycloak/`, and unzips it |
| `scripts/download-procrun.sh` | Linux | Downloads procrun's zip into `externals/procrun/`, and unzips it |
| `scripts/download-keycloak.bat` | Windows | Downloads Keycloak's zip, and its `.sha1`, into `externals\keycloak\` |
| `scripts/download-procrun.bat` | Windows | Downloads procrun's zip into `externals\procrun\` |
| `scripts/start-keycloak-dev.sh` | Linux | Starts the downloaded Keycloak in development mode |
| `scripts/windows/keycloak/deploy-keycloak-service.bat` | Windows | Deploys Keycloak from the two zips as a Windows service |
| `scripts/windows/procrun-release.properties` | Windows | The procrun release to use: version, URL, pinned SHA-512; shared by every product |
| `scripts/windows/keycloak/service.bat` | Windows | Installs or removes the service, as Tomcat's `bin\service.bat`; the deployer copies it into Keycloak's `bin\` |
| `scripts/windows/keycloak/README.txt` | Windows | The Keycloak release's short instructions |
| `scripts/windows/keycloak/undeploy-keycloak-service.bat` | Windows | Removes a deployed service and its firewall rules; not in releases |
| `scripts/generate-help.py` | anywhere | Builds `docs/help.html` from this README, and `docs/howto.html` from `docs/HOWTO.md` |
| `scripts/make-release.sh` | Linux | Builds one release zip per product from a git tag |

Each product has its folder in `scripts/windows/`, and its own release: that folder's deployer, `service.bat` and
`README.txt`, with `procrun-release.properties` and `LICENSE` (see [Releases](#releases)). The scripts directly in
`scripts/` are maintainer tools: they stay in this repository.

## Getting the two zips

**Administrators** download them from their publishers, as [docs/HOWTO.md](docs/HOWTO.md) explains in its step 1:

| Zip | Where | Checked by the deployer against |
|---|---|---|
| `keycloak-26.8.2.zip`, with its `.sha1` | https://www.keycloak.org/downloads (https://github.com/keycloak/keycloak/releases/download/26.8.2/keycloak-26.8.2.zip) | the `.sha1` file next to it |
| `commons-daemon-1.6.1-bin-windows.zip` | https://archive.apache.org/dist/commons/daemon/binaries/windows/commons-daemon-1.6.1-bin-windows.zip | the SHA-512 pinned in `procrun-release.properties` |

**Maintainers** of this project get them with the download scripts, which put them in `externals/`, ignored by git:

```sh
scripts/download-keycloak.sh          # the latest version listed on https://www.keycloak.org/downloads
scripts/download-keycloak.sh 26.8.2   # a given version
scripts/download-procrun.sh           # the release in scripts/windows/procrun-release.properties
```

```bat
scripts\download-keycloak.bat
scripts\download-procrun.bat
```

The Linux scripts also unzip each zip next to it, for development. Run again, a script skips what is done.

## Developing on Linux

### Running Keycloak in development mode

Needs Java 21 or later.

```sh
scripts/start-keycloak-dev.sh                       # the newest version in externals/keycloak, on port 8080
scripts/start-keycloak-dev.sh --http-port=8180      # extra options go to 'kc.sh start-dev'
KEYCLOAK_VERSION=26.8.2 scripts/start-keycloak-dev.sh
```

The admin console is at http://localhost:8080/admin. On its first start Keycloak creates a temporary administrator,
`admin` / `admin`, unless `KC_BOOTSTRAP_ADMIN_USERNAME` and `KC_BOOTSTRAP_ADMIN_PASSWORD` say otherwise. Development
mode uses plain HTTP and an embedded H2 database, in the Keycloak folder's `data/`: never use it in production.

## Installing Keycloak as a Windows service

### Requirements

- 64-bit Windows 10 1803, Windows Server 2019 or later (for `tar.exe` and `curl.exe`; older versions fall back on
  PowerShell).
- A 64-bit Java 21 or later, JDK or JRE: the deployer takes `/java-home`, else `JAVA_HOME`, else the Java that `java`
  on PATH runs. Install it in a folder the
  service account can read, such as `C:\Program Files`, not under a user profile.
- A command prompt opened as Administrator, in 64-bit `cmd.exe`.
- `deploy-keycloak-service.bat`, `service.bat` and `procrun-release.properties` in the same folder, as in the release.
  In this repository, the deployer finds `procrun-release.properties` in the parent folder.
- The two zips, downloaded as [Getting the two zips](#getting-the-two-zips) explains: Keycloak's, and procrun 1.6.1's, which Keycloak's
  zip does not include. The deployer checks procrun's against the SHA-512 pinned in `procrun-release.properties`, and
  Keycloak's against the `.sha1` file next to it, if present.

### Quick start

From the folder of this project's release (`scripts\windows\keycloak\` in this repository), in an administrator prompt,
with the two zips in `C:\Deploy\`:

```bat
deploy-keycloak-service.bat C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

This installs Keycloak into `C:\Program Files\Keycloak\keycloak-26.8.2` as the service `Keycloak`, and starts it,
in a **trial setup**: with none of `/conf`, `/cert`, `/keystore` and `/hostname`, the deployer configures:
- plain HTTP on port 8080, without a fixed hostname;
- the embedded database, in `data\h2\`.

Windows Firewall keeps it local unless `/firewall-http` opens it. The admin console is at
http://localhost:8080/admin, on the server. The deployer marks the setup "not for production", and refuses
`/client-ca` and `/firewall` with it, as it has no HTTPS.

Any of those four options makes it a production setup instead: Keycloak then needs at least a hostname and HTTPS,
and stops at once without them. The deployer then shows the end of Keycloak's logs and the steps to follow, and exits
with code 3; the service stays installed. [docs/HOWTO.md](docs/HOWTO.md) goes from the trial to production.

### Common setups

**HTTPS with a PEM certificate**, and a `keycloak.conf` holding the hostname and the database:

```bat
deploy-keycloak-service.bat /conf C:\Config\keycloak.conf /cert C:\Config\server.crt.pem /key C:\Config\server.key.pem /https-port 443 /firewall C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**HTTPS with a keystore**. The deployer asks for its password, or takes it from `KC_HTTPS_KEY_STORE_PASSWORD`:

```bat
deploy-keycloak-service.bat /conf C:\Config\keycloak.conf /keystore C:\Config\server.p12 /firewall C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**Behind a reverse proxy** that handles HTTPS, with no `keycloak.conf` of your own:

```bat
deploy-keycloak-service.bat /hostname https://sso.example.com /http-enabled /proxy-headers xforwarded /firewall-http C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**Trusting a company CA** for LDAPS, identity providers or the database:

```bat
deploy-keycloak-service.bat /conf C:\Config\keycloak.conf /keystore C:\Config\server.p12 /truststore C:\Config\corp-root-ca.pem /truststore C:\Config\ldap-ca.pem C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**Client certificates (mutual TLS)** required on the main port, while health checks on the management port need
none:

```bat
deploy-keycloak-service.bat /conf C:\Config\keycloak.conf /keystore C:\Config\server.p12 /client-ca C:\Config\users-ca.pem /client-auth required /management-client-auth none C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**A production service**, with more memory, started after a database on the same machine, and restarted by Windows
if it fails:

```bat
deploy-keycloak-service.bat /conf C:\Config\keycloak.conf /keystore C:\Config\server.p12 /heap-max 2048 /startup delayed /recovery /firewall C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**A second instance** in another folder, under another service name, installed but not started:

```bat
deploy-keycloak-service.bat /nostart C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip D:\Apps\Keycloak KeycloakTest
```

### Options

```text
deploy-keycloak-service.bat [OPTIONS] KEYCLOAK_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]
```

Options may come in any order, before or between the arguments. `deploy-keycloak-service.bat /?` prints a summary.
Every option is checked before anything is installed: a wrong value, a missing file, or an option your `/conf` file
already sets stops the deployer with an error, and nothing changes.

#### Arguments

| Argument | Meaning | Default |
|---|---|---|
| `KEYCLOAK_ZIP` | The Keycloak server zip, `keycloak-<version>.zip` | required |
| `PROCRUN_ZIP` | The procrun zip, `commons-daemon-<version>-bin-windows.zip` | required |
| `INSTALL_ROOT` | Folder that receives `keycloak-<version>\` | `%ProgramFiles%\Keycloak` |
| `SERVICE_NAME` | Service name: letters, digits, `.`, `-` and `_`; not `kc`, `kcadm`, `kcreg` or `service`, whose `.exe` would shadow the `bin\` script of that name | `Keycloak` |

#### Configuration

| Option | Meaning |
|---|---|
| `/conf FILE` | Installs `FILE` as `conf\keycloak.conf`, before `kc.bat build`, so its build options apply. The zip's file is kept as `keycloak.conf.orig` |
| `/hostname NAME` | Sets `hostname`: the hostname, or full URL, at which Keycloak is reached |
| `/http-enabled` | Sets `http-enabled=true`: plain HTTP, for instance behind a reverse proxy |
| `/proxy-headers MODE` | Sets `proxy-headers`: `forwarded` or `xforwarded`, the headers the reverse proxy sends |

#### HTTPS certificate

Give either `/cert` and `/key`, or `/keystore`.

| Option | Meaning |
|---|---|
| `/cert FILE` | The certificate, or certificate chain, in PEM format. Installed as `conf\server.crt.pem` |
| `/key FILE` | Its private key, in PEM format. Installed as `conf\server.key.pem` |
| `/keystore FILE` | A `.p12`, `.pfx` or `.jks` keystore. Installed as `conf\server.p12` or `conf\server.jks`. Its password comes from `KC_HTTPS_KEY_STORE_PASSWORD` if set, otherwise from a hidden prompt, and is checked with `keytool` |

#### Trusted certificates

| Option | Meaning |
|---|---|
| `/truststore FILE` | Certificates, in PEM format, that Keycloak trusts when it connects to other servers: LDAPS, identity providers, the database. Copied into `conf\truststores\`, which Keycloak reads at startup. Repeatable |

#### Client certificates (mutual TLS)

| Option | Meaning |
|---|---|
| `/client-ca FILE` | Certificates, in PEM format, of the CAs whose client certificates Keycloak accepts. All go into `conf\client-ca.pem`, set as `https-trust-store-file`. Repeatable |
| `/client-auth MODE` | `request` (the default with `/client-ca`): clients may present a certificate. `required`: clients without one are refused |
| `/management-client-auth MODE` | `none`, `request` or `required`, on the management interface (health and metrics). Without it, the management interface takes the `/client-auth` mode. `request` and `required` need `/client-ca` |

#### Ports

| Option | Meaning | Keycloak's default |
|---|---|---|
| `/https-port PORT` | HTTPS port | 8443 |
| `/http-port PORT` | Plain HTTP port | 8080 |
| `/management-port PORT` | Management interface port (health, metrics) | 9000 |

When one of these options is given, the deployer refuses two ports that would be the same. It counts the `/conf`
file's ports, and Keycloak's defaults for the others. The HTTP port only counts when HTTP is enabled.

#### Firewall

| Option | Opens in Windows Firewall |
|---|---|
| `/firewall` | The HTTPS port |
| `/firewall-management` | The management port |
| `/firewall-http` | The plain HTTP port. Needs `/http-enabled`, or `http-enabled=true` in the `/conf` file |

Each rule is an inbound TCP rule, for all network profiles, limited to the service's own `bin\keycloak.exe`. They
are named `Keycloak <SERVICE_NAME> HTTPS`, `Keycloak <SERVICE_NAME> management` and `Keycloak <SERVICE_NAME> HTTP`.
The port is the one Keycloak will use: the port option if given, else the `/conf` file's value, else Keycloak's
default.

#### Java and the service

| Option | Meaning | Default |
|---|---|---|
| `/java-home DIR` | Java to use | `JAVA_HOME`, else the Java that `java` on PATH runs |
| `/heap-min MB` | Initial Java heap, in MB | 64 |
| `/heap-max MB` | Maximum Java heap, in MB | 512 |
| `/startup MODE` | `auto`; `delayed`: automatic, after the other automatic services; or `manual` | `auto` |
| `/recovery` | Windows restarts the service when it fails: 1 minute after each of the first two failures of a day, then every 5 minutes | off |
| `/nostart` | Installs the service without starting it | starts it |

The heap defaults are those of `kc.bat`, and small for production. Given alone, `/heap-max` below 64 lowers the
minimum with it, and `/heap-min` above 512 raises the maximum.

### What the deployer does

1. Checks every option and file, Java (21 or later, 64-bit), the administrator rights and the service name.
2. Checks the procrun zip against the SHA-512 pinned in `procrun-release.properties`, and the Keycloak zip against
   its `.sha1` file, if present. It downloads nothing.
3. Unzips Keycloak into `INSTALL_ROOT\keycloak-<version>`.
4. Replaces the inherited permissions, which under a drive root would let any user change the programs the service
   runs. Administrators and SYSTEM get full control; the service account, `NT AUTHORITY\LocalService`, and users may
   read. `data\`, which holds the database with its keys and secrets, and the logs, and `conf\`, which holds
   passwords and keys, are for Administrators, SYSTEM and the service only; the service may write in `data\`.
5. Installs the configuration: the `/conf` file, certificates, keystore, trusted certificates and client CAs, and
   the lines the options set, each under a comment in `conf\keycloak.conf`.
6. Copies procrun into `bin\` as `keycloak.exe`, its settings window as `keycloakw.exe`, with procrun's licence
   and notice next to them, and `service.bat`.
7. Runs `bin\service.bat install SERVICE_NAME`, which runs `kc.bat build`, so that the service can run
   `start --optimized`, and installs the service. With a service name other than `Keycloak`, it adds `--rename`,
   which names the executables after the service.
8. Creates the firewall rules and recovery settings asked for.
9. Starts the service, unless `/nostart` is given, and waits up to 3 minutes for Keycloak to log that it started.

If a step fails before the service exists, the deployer removes the Keycloak folder it created.

**How the service runs.** Java runs inside procrun's own process, with the options `kc.bat` passes to it. To stop
Keycloak, procrun calls `System.exit(0)`, which runs Keycloak's shutdown hooks: a clean shutdown, as with Ctrl+C.
Logs go to `data\log\`: `procrun.*.log` for procrun, `<service>-stdout.*.log` and `<service>-stderr.*.log` for
Keycloak.

### Exit codes

| Code | Meaning |
|---|---|
| 0 | Installed, and started unless `/nostart` was given. Also when Keycloak still had not logged that it started after 3 minutes: the deployer then prints a warning |
| 1 | Not installed: an option, a file or a prerequisite was wrong, or a step failed |
| 3 | Installed, but Keycloak stopped while starting. The deployer shows the end of its logs |

### After the installation

**The first administrator.** Stop the service, create the administrator, then start the service again. From an
administrator prompt, as `conf\` is readable by administrators only:

```bat
sc stop Keycloak
"C:\Program Files\Keycloak\keycloak-26.8.2\bin\kc.bat" bootstrap-admin user --optimized
sc start Keycloak
```

**Service settings.** `bin\keycloakw.exe` opens procrun's settings window: heap, Java options, account, startup type.

**Changing the configuration.** Edit `conf\keycloak.conf` from an administrator prompt or editor, then restart the
service. After changing a build option (`db`, `features`, `health-enabled`, `https-client-auth`,
`https-management-client-auth`...), run `bin\kc.bat build` first. Do it from a prompt without `KC_...` variables:
Keycloak reads them as options, and the service, which does not see them, would run otherwise.

**Changing a port.** Ports are runtime options: change them in `keycloak.conf` and restart. A firewall rule does not
follow: change it in `wf.msc`.

**A Java update.** The service keeps the Java path it was installed with. If an update removes that folder, set the
new one in `keycloakw.exe`, in the Java tab.

### The service script: bin\service.bat

Once deployed, the service is managed as Tomcat's is, with `bin\service.bat` in Keycloak's folder. It takes the
commands, arguments and environment variables of Tomcat's `bin\service.bat`, and does nothing else: no
configuration, permissions or firewall. From an administrator prompt:

```bat
cd "C:\Program Files\Keycloak\keycloak-26.8.2\bin"
service.bat remove
set SERVICE_STARTUP_MODE=auto
set JvmMx=2048
service.bat install
```

```text
service.bat install|remove [service_name [--rename]] [--user username]
```

| Argument | Meaning |
|---|---|
| `install` | Runs `kc.bat build`, then installs the service. Does not start it |
| `remove` | Stops and removes the service. `uninstall` is accepted too |
| `service_name` | The service name: letters, digits, `.`, `-` and `_`, not `kc`, `kcadm`, `kcreg` or `service`. Default: `Keycloak` |
| `--rename` | On install, renames `keycloak.exe` and `keycloakw.exe` after the service; on remove, back. The settings window opens the settings of the service it is named after |
| `--user username` | Runs the script as that Windows user, who is asked for the password: the user doing the install, not the account the service runs as. `runas` never elevates: with UAC on, only an account whose token is not filtered, such as the built-in Administrator, gets the rights needed. Otherwise, open an administrator prompt instead |

| Variable | Meaning | Default |
|---|---|---|
| `KEYCLOAK_HOME` | The Keycloak folder | the parent folder of `service.bat` |
| `JRE_HOME`, `JAVA_HOME` | The Java to run Keycloak with, `JRE_HOME` first: 64-bit, 21 or later | |
| `SERVICE_STARTUP_MODE` | `manual`, `auto` or `delayed` | `manual` |
| `JvmMs`, `JvmMx` | Initial and maximum Java heap, in MB | 64 and 512 |

As with Tomcat, `service.bat` installs the service as manual by default, and never starts it. The deployer gives it
its own choices through these variables: automatic unless `/startup` says otherwise, and started unless `/nostart`
is given.

It differs from Tomcat's on four points:
- **Build:** `install` runs `kc.bat build` first, with every `KC_...` variable cleared, as Keycloak needs it.
- **Stop:** `remove` stops the service before removing it.
- **Checks:** it checks Java's version and architecture.
- **`--user`:** it doesn't use `runas /savecred`, which would let later `runas` commands reuse the saved password.

### Uninstalling

```bat
"C:\Program Files\Keycloak\keycloak-26.8.2\bin\service.bat" remove [SERVICE_NAME]
```

`service.bat remove` stops and removes the service, and keeps Keycloak's folder, with its configuration, data and
logs: delete it yourself once you no longer need it. It leaves the deployer's firewall rules; a later deploy replaces
them. In this repository, `scripts/windows/keycloak/undeploy-keycloak-service.bat [SERVICE_NAME]` does both: it runs
`service.bat remove`, then deletes the rules. It is not in releases.

### Details and limits

- **Keystore passwords.** Keycloak 26.8.2 reads the password twice: from `keycloak.conf`, then again for its TLS
  settings. The deployer escapes `\` and `$` for that, as tested with Keycloak itself. Two kinds of password cannot
  be read back, and are refused: one with a `\` just before a `$`, and one starting or ending with a space. Change
  such a password with `keytool -storepasswd`.
- **Passwords in your own `/conf` file.** In `keycloak.conf`, `\` is an escape character and `$` starts an
  expression: write `\\` for `\` and `$$` for `$`, or `$$$$` in a keystore password, which Keycloak reads twice.
- **PEM only for trusted certificates.** `/truststore` and `/client-ca` take PEM files: one or more certificates
  each, with any extension such as `.pem`, `.crt` or `.cer`. Keycloak can read PKCS12 truststores too, but silently
  skips one that has a password, and `keytool` always sets one. A DER `.cer` converts with
  `certutil -encode CA.cer CA.pem`; a keystore's certificates export with `keytool -exportcert -rfc`.
- **Client certificates.** With `request` and `required` alike, a client presenting a certificate from another CA
  is refused when it connects. Logging users in with their certificates also needs the X.509 authenticator set up in
  the realm, in the admin console.
- **Other files.** Apart from those given with the options, files named in `keycloak.conf` are not copied. Name them
  by absolute path, in a folder LocalService can read. Or install with `/nostart`, copy them into `conf\`, then start
  the service.
- **Recovery.** A clean stop is no failure. If Keycloak cannot start, for instance on a configuration error, Windows
  keeps trying every 5 minutes until the service is fixed or stopped by hand.
- **Plain HTTP** sends logins and tokens unencrypted: use it only behind a reverse proxy that handles HTTPS, and
  limit its firewall rule to the proxy's address, in `wf.msc`.
- **Other Keycloak versions.** The Java options are those of Keycloak 26.8.2's `kc.bat`. Compare them with
  `bin\kc.bat` when installing another version.
- **Not covered.** Database settings and the service account: set the database in `/conf`; the service runs as
  `NT AUTHORITY\LocalService`, which `keycloakw.exe` can change, along with the folder permissions.

### What was tested

The Keycloak side was tested on Linux with Keycloak 26.8.2, with the exact Java options, configuration lines and
files the deployer produces:
- the service's start command, and a clean stop;
- HTTPS with PEM files, with keystores and awkward passwords;
- trusted certificates, and client certificates in both modes;
- the management interface's own client authentication, and its port;
- the reverse proxy setup;
- the PowerShell keystore password code, under PowerShell 7.

The `.bat` scripts themselves have not been run on Windows yet. On the first Windows run, check:
- **Stored settings:** `bin\keycloak.exe //PS//Keycloak` prints what procrun stored.
- **Logs:** `data\log\`.
- **Running:** `sc query Keycloak`.
- **Clean stop:** a stop and start, with "Keycloak stopped" in the stdout log.
- **Firewall:** `netsh advfirewall firewall show rule name="Keycloak Keycloak HTTPS"`.
- **Uninstall:** an uninstall.

## The HTML help

`docs/help.html` is this README as a single web page, with a table of contents, for reading on a server without a
Markdown viewer; `docs/howto.html` is the step-by-step guide, `docs/HOWTO.md`. Regenerate both after changing either
Markdown file:

```sh
python3 scripts/generate-help.py
```

The generator uses Python's standard library only, and the page needs no network: no external fonts or scripts.

## Third-party resources

| Resource | Source | Licence |
|---|---|---|
| Keycloak (server distribution) | https://www.keycloak.org/downloads | Apache License 2.0 |
| Apache Commons Daemon procrun 1.6.1 (`prunsrv.exe`, `prunmgr.exe`) | https://commons.apache.org/proper/commons-daemon/ | Apache License 2.0 |

Neither is stored in this repository: both are downloaded when needed. The Windows deployer copies procrun's
`LICENSE.txt` and `NOTICE.txt` next to its executables, as the Apache License asks. See `NOTICE`.

`scripts/windows/keycloak/service.bat` takes its commands, arguments and environment variables from Apache Tomcat's
`bin\service.bat` (Apache License 2.0), so that Keycloak is managed the same way. Its code is this project's own: no
Tomcat code is copied.

`scripts/windows/keycloak/service.bat` gives Keycloak the Java options of Keycloak's own `bin/kc.bat` (Apache License 2.0).

## Releases

Each release on GitHub has one zip per product. Keycloak's, `windows-service-scripts-keycloak-<version>.zip`
(`windows-service-scripts-for-keycloak-1.0.0.zip` for 1.0.0), holds only what deploys Keycloak, in one folder:
- `deploy-keycloak-service.bat`;
- `service.bat`, which the deployer installs into Keycloak's `bin\`;
- `procrun-release.properties`, procrun's pinned checksum;
- `README.txt`, the short instructions;
- `LICENSE`, which the Apache License asks to give to recipients.

It includes neither Keycloak nor procrun, which the administrator downloads, nor the documentation, which stays
here. To build them, tag the commit `v<version>` and run `scripts/make-release.sh <version>`, which builds every
product's zip, or `scripts/make-release.sh <version> keycloak` for one; `CHANGELOG.md` lists the
changes of each version.

## Licence

This project is licensed under the [Apache License 2.0](LICENSE). See `NOTICE` for its attributions.

## Trademarks

Keycloak™ is a trademark of its respective owner. Apache, Apache Commons, Commons Daemon, Apache Directory, ApacheDS and
Tomcat are trademarks of the Apache Software Foundation. Windows is a trademark of Microsoft Corporation. This project is an independent work,
not affiliated with, endorsed or sponsored by any of them; it names them only to say what it works with.
