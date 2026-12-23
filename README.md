# JServiceDeployer

Scripts that run Java servers as Windows services. Today they cover [Keycloak™](https://www.keycloak.org/),
[Apache Directory Server (ApacheDS)](https://directory.apache.org/apacheds/) and
[Apache ActiveMQ™ Classic](https://activemq.apache.org/components/classic/).

For Keycloak: scripts to run it from its official zip: on Linux in development mode, and on
Windows as a proper service, run by [Apache Commons Daemon procrun](https://commons.apache.org/proper/commons-daemon/procrun.html)
the way Tomcat is. Once deployed, the service is managed with a `bin\service.bat` that takes the
commands of Apache Tomcat's own `bin\service.bat`.

Two zips go in, downloaded beforehand from their publishers: Keycloak's, from https://www.keycloak.org/downloads,
and procrun's, from Apache Commons Daemon. Both are third-party components, which this project never stores or
ships: the Windows deployer takes them, with a Java 21+, to install the service. Its options cover the usual production needs: HTTPS certificates or keystores, trusted CAs, client certificates
(mutual TLS), ports, firewall rules, a reverse proxy, Java memory and Windows service settings.

For ApacheDS: a Windows deployer that runs the default instance of ApacheDS's zip as a service, run by procrun
too, with the same `bin\service.bat` commands. See [Installing ApacheDS as a Windows service](#installing-apacheds-as-a-windows-service).

For ActiveMQ Classic: a Windows deployer that runs the broker of ActiveMQ's zip as a service, run by procrun, with
the same commands. See [Installing ActiveMQ Classic as a Windows service](#installing-activemq-classic-as-a-windows-service).

**To deploy Keycloak on Windows, follow [docs/HOWTO.md](docs/HOWTO.md)**: a step-by-step guide for one typical production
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
| `scripts/windows/deploy-common.bat` | Windows | The subroutines every deployer shares: Java, procrun pin, checksums, unzip, ports, firewall, recovery, errors |
| `scripts/windows/keycloak/service.bat` | Windows | Installs or removes the service, as Tomcat's `bin\service.bat`; the deployer copies it into Keycloak's `bin\` |
| `scripts/windows/keycloak/README.txt` | Windows | The Keycloak release's short instructions |
| `scripts/windows/keycloak/undeploy-keycloak-service.bat` | Windows | Removes a deployed service and its firewall rules; not in releases |
| `scripts/windows/apacheds/deploy-apacheds-service.bat` | Windows | Deploys ApacheDS from the two zips as a Windows service |
| `scripts/windows/apacheds/service.bat` | Windows | Installs or removes the ApacheDS service, as Tomcat's `bin\service.bat`; the deployer copies it into ApacheDS's `bin\` |
| `scripts/windows/apacheds/README.txt` | Windows | The ApacheDS release's short instructions |
| `scripts/windows/activemq/deploy-activemq-service.bat` | Windows | Deploys an ActiveMQ Classic broker from the two zips as a Windows service |
| `scripts/windows/activemq/service.bat` | Windows | Installs or removes the ActiveMQ service, as Tomcat's `bin\service.bat`; the deployer copies it into ActiveMQ's `bin\` |
| `scripts/windows/activemq/README.txt` | Windows | The ActiveMQ release's short instructions |
| `scripts/generate-help.py` | anywhere | Builds `docs/help.html` from this README, and `docs/howto.html` from `docs/HOWTO.md` |
| `scripts/make-release.sh` | Linux | Builds one release zip per product from a git tag |
| `.github/workflows/windows-deployers.yml` | GitHub | Builds the release zips from each push, then deploys every product from them on a Windows runner |
| `tests/windows/test-keycloak.ps1`, `test-apacheds.ps1`, `test-activemq.ps1`, `ci-helpers.ps1`, `get-downloads.ps1` | Windows | The CI's tests: deploy, check, restart and remove each product; not in releases |

Each product has its folder in `scripts/windows/`, and its own release: that folder's deployer, `service.bat` and
`README.txt`, with `deploy-common.bat`, `procrun-release.properties` and `LICENSE` (see [Releases](#releases)). The scripts directly in
`scripts/` are maintainer tools: they stay in this repository.

## Getting the two zips

**Administrators** download them from their publishers, as [docs/HOWTO.md](docs/HOWTO.md) explains in its step 1:

| Zip | Where | Checked by the deployer against |
|---|---|---|
| `keycloak-26.8.2.zip`, with its `.sha1` | https://www.keycloak.org/downloads (https://github.com/keycloak/keycloak/releases/download/26.8.2/keycloak-26.8.2.zip) | the `.sha1` file next to it |
| `commons-daemon-1.6.1-bin-windows.zip` | https://archive.apache.org/dist/commons/daemon/binaries/windows/commons-daemon-1.6.1-bin-windows.zip | the SHA-512 pinned in `procrun-release.properties` |
| `apacheds-2.0.0.AM27.zip`, with its `.sha512`, for ApacheDS | https://directory.apache.org/apacheds/downloads.html (https://archive.apache.org/dist/directory/apacheds/dist/2.0.0.AM27/apacheds-2.0.0.AM27.zip) | the `.sha512` file next to it |
| `apache-activemq-6.4.0-bin.zip`, with its `.sha512`, for ActiveMQ | https://activemq.apache.org/components/classic/download/ (https://archive.apache.org/dist/activemq/6.4.0/apache-activemq-6.4.0-bin.zip) | the `.sha512` file next to it |

The ApacheDS and ActiveMQ zips have no download script: get them from the addresses above.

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
- `deploy-keycloak-service.bat`, `service.bat`, `deploy-common.bat` and `procrun-release.properties` in the same
  folder, as in the release. In this repository, the deployer finds the last two in the parent folder.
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
- the embedded database, in `data\h2\`, unless `/db` is given.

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

**With a PostgreSQL database and a first administrator**, health checks and metrics on the management port. The
deployer asks for the database password and for the administrator's, or takes them from `KC_DB_PASSWORD` and
`KC_BOOTSTRAP_ADMIN_PASSWORD`:

```bat
deploy-keycloak-service.bat /hostname https://sso.example.com /keystore C:\Config\server.p12 /db postgres /db-host db.example.com /db-name keycloak /db-username keycloak /admin-user admin /health-enabled /metrics-enabled /firewall C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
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
| `/proxy-trusted-addresses "LIST"` | Sets `proxy-trusted-addresses`: the addresses or CIDR ranges, separated by commas, of the reverse proxies whose headers Keycloak trusts. Needs `/proxy-headers`, or `proxy-headers` in the `/conf` file |
| `/hostname-admin URL` | Sets `hostname-admin`: a separate URL for the admin console. Needs the hostname as a URL, such as `https://sso.example.com`, from `/hostname` or the `/conf` file: Keycloak refuses to start otherwise |
| `/health-enabled` | Sets `health-enabled=true`: `/health`, `/health/live` and `/health/ready` on the management port |
| `/metrics-enabled` | Sets `metrics-enabled=true`: `/metrics` on the management port |
| `/features "LIST"` | Sets `features`: Keycloak features to enable, separated by commas, such as `"token-exchange,admin-fine-grained-authz"` |
| `/features-disabled "LIST"` | Sets `features-disabled`: features to disable |
| `/provider FILE` | Copies a provider or JDBC driver `.jar` into `providers\`, before the build. Repeatable |

Quote values that hold commas: cmd splits arguments at unquoted commas.

#### Database

Without `/db`, Keycloak uses its embedded H2 database, in `data\h2`, which is not for production.

| Option | Meaning |
|---|---|
| `/db VENDOR` | Sets `db`: `postgres`, `mariadb`, `mysql`, `mssql` or `oracle`. Keycloak's zip has the JDBC drivers of all but Oracle: give Oracle's with `/provider` |
| `/db-url URL` | Sets `db-url`, the full JDBC URL. Quote it |
| `/db-host HOST`, `/db-port PORT`, `/db-name NAME` | Set `db-url-host`, `db-url-port` and `db-url-database` instead, each optional: Keycloak builds the URL, with its defaults for what is not given |
| `/db-username USER` | Sets `db-username`, and `db-password`, which comes from `KC_DB_PASSWORD` if set, otherwise from a hidden prompt |

The options need `/db`, and the `/conf` file must not set any `db` option. The URL, user name and password are
written as given: the deployer doubles each `\` and `$` in `conf\keycloak.conf`, so that Keycloak reads them back
unchanged. It refuses a `\` just before a `$`, and a leading or trailing space, which `keycloak.conf` cannot hold.
`conf\` is readable by Administrators, SYSTEM and the service only.

#### First administrator

| Option | Meaning |
|---|---|
| `/admin-user NAME` | Runs `kc.bat bootstrap-admin user --username NAME` after the build and before the first start, so that Keycloak creates the master realm with this temporary administrator. Its password comes from `KC_BOOTSTRAP_ADMIN_PASSWORD` if set, otherwise from Keycloak's own prompt |

The administrator is temporary: log in with it, then create a permanent one, as the admin console asks. If
`bootstrap-admin` fails, the deployer warns and goes on: create the administrator by hand, as
[After the installation](#after-the-installation) explains.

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
5. Installs the configuration: the `/conf` file, certificates, keystore, trusted certificates, client CAs and
   providers, and the lines the options set, each under a comment in `conf\keycloak.conf`.
6. Copies procrun into `bin\` as `keycloak.exe`, its settings window as `keycloakw.exe`, with procrun's licence
   and notice next to them, and `service.bat`.
7. Runs `bin\service.bat install SERVICE_NAME`, which runs `kc.bat build`, so that the service can run
   `start --optimized`, and installs the service. With a service name other than `Keycloak`, it adds `--rename`,
   which names the executables after the service.
8. With `/admin-user`, creates the temporary administrator, before Keycloak's first start.
9. Creates the firewall rules and recovery settings asked for.
10. Starts the service, unless `/nostart` is given, and waits up to 3 minutes for Keycloak to log that it started.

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

**The first administrator**, unless `/admin-user` created it. Stop the service, create the administrator, then start
the service again. From an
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
- **Not covered.** The service account: the service runs as `NT AUTHORITY\LocalService`, which `keycloakw.exe` can
  change, along with the folder permissions. Database settings beyond the vendor, URL and user, such as the pool
  size or the schema: set them in `/conf`, without the `/db` options.

### What was tested

The Keycloak side was tested on Linux with Keycloak 26.8.2, with the exact Java options, configuration lines and
files the deployer produces:
- the service's start command, and a clean stop;
- HTTPS with PEM files, with keystores and awkward passwords;
- trusted certificates, and client certificates in both modes;
- the management interface's own client authentication, and its port;
- the reverse proxy setup;
- the PowerShell keystore password code, under PowerShell 7;
- the database lines: an awkward password read back by H2, and a URL and user name read back by
  `kc.sh show-config`, as given;
- `bootstrap-admin` with the password passed as the deployer passes it, then a token for that administrator;
- health checks, metrics, features, `proxy-trusted-addresses` and `hostname-admin`: Keycloak starts with them, and
  `/metrics` answers. A real external database was not tested.

On Windows, the CI (`.github/workflows/windows-deployers.yml`) runs the `.bat` scripts on each push, on GitHub's
Windows Server 2025 runner, in English, with Windows PowerShell 5.1 and Java 21, from the release zip as built from
that commit:
- **Before installing:** the usage text; a wrong `/heap-max` stops at once, from the release layout and from the
  repository's, in `deploy-common.bat`; a release without `deploy-common.bat` says so.
- **Trial setup**, as `README.txt` shows it: both zips' checksums are verified, the service runs and the master
  realm answers; a stop is clean, as the stdout log shows, the service starts again, and `service.bat remove`
  removes it.
- **A setup with options**, in a folder with a space and under another service name: PostgreSQL 17 through `/db`,
  `/db-host`, `/db-name` and `/db-username`, with an awkward password from `KC_DB_PASSWORD`; `/admin-user`, with
  its password from `KC_BOOTSTRAP_ADMIN_PASSWORD`, then a token for it; `/health-enabled` and `/metrics-enabled` on
  port 9000; Keycloak's tables in PostgreSQL; `/recovery` and `/startup delayed`, as `sc` shows them; a stop and
  start, then readiness and a token again; removal.

Not run on Windows yet: HTTPS (`/cert` and `/key`, `/keystore`, trusted and client certificates), `/conf`, the
reverse proxy options, the firewall rules, `/features`, `/hostname-admin`, `/provider`, other databases, the
password prompts, and a translated Windows. To check one by hand: `bin\keycloak.exe //PS//Keycloak` prints what
procrun stored, `data\log\` holds the logs, and `netsh advfirewall firewall show rule name="Keycloak Keycloak
HTTPS"` shows the firewall rule.

## Installing ApacheDS as a Windows service

ApacheDS's own Windows installer runs it with the Tanuki Java Service Wrapper; its zip has no service support at all.
`deploy-apacheds-service.bat` runs the zip's default instance with procrun instead, as for Keycloak and Tomcat.

### Requirements

- 64-bit Windows 10 1803, Windows Server 2019 or later, and a command prompt opened as Administrator, in 64-bit
  `cmd.exe`.
- A 64-bit Java 11 or later, JDK or JRE: `JAVA_HOME`, `/java-home`, or the one `java` on PATH runs, in a folder the
  service account can read.
- `deploy-apacheds-service.bat`, `service.bat`, `deploy-common.bat` and `procrun-release.properties` in the same
  folder, as in the release. In this repository, the deployer finds the last two in the parent folder.
- The two zips: ApacheDS's, with its `.sha512` if you can, and procrun 1.6.1's (see [Getting the two zips](#getting-the-two-zips)).

### Quick start

From the folder of this project's ApacheDS release (`scripts\windows\apacheds\` in this repository), in an
administrator prompt, with the two zips in `C:\Deploy\`:

```bat
deploy-apacheds-service.bat C:\Deploy\apacheds-2.0.0.AM27.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

ApacheDS then runs as the service `apacheds-default`, the official installer's name, on `ldap://localhost:10389`.
The instance is the one the zip ships, which is not for production:
- the administrator, `uid=admin,ou=system`, has the well-known password `secret`;
- anonymous access is allowed;
- LDAP listens on port 10389 and LDAPS on 10636, on every network interface. While Windows Firewall is on, it blocks
  other computers until a rule lets them in, and the deployer makes none.

Change the administrator password first, with an LDAP client such as Apache Directory Studio: bind to
`localhost:10389` as `uid=admin,ou=system` with `secret`, and change the `userPassword` of `uid=admin,ou=system`.
Then configure the instance, in the `ou=config` partition, before letting other computers in. Or let the deployer
do it, with the options below.

**A setup for other computers**: anonymous access off, LDAPS with your certificate, a new administrator password,
asked for twice or taken from `APACHEDS_ADMIN_PASSWORD`, and both ports open in Windows Firewall:

```bat
deploy-apacheds-service.bat /no-anonymous /keystore C:\Config\ldap.p12 /admin-password /firewall /firewall-ldaps /startup auto /recovery C:\Deploy\apacheds-2.0.0.AM27.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

**For local applications only**, on the standard LDAP port:

```bat
deploy-apacheds-service.bat /bind-address 127.0.0.1 /ldap-port 389 /no-anonymous /admin-password C:\Deploy\apacheds-2.0.0.AM27.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

### Options

```
deploy-apacheds-service.bat [/config FILE] [/ldap-port PORT] [/ldaps-port PORT]
    [/bind-address ADDRESS] [/no-anonymous] [/keystore FILE] [/admin-password]
    [/firewall] [/firewall-ldaps] [/java-home DIR] [/heap-min MB] [/heap-max MB]
    [/startup MODE] [/recovery] [/nostart]
    APACHEDS_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]
```

The configuration options edit the instance's `conf\config.ldif` before ApacheDS's first start, which moves it into
the `ou=config` partition: later changes go through an LDAP client. The zip's file is kept as `config.ldif.orig`.

| Option | Effect |
|---|---|
| `/config FILE` | Installs `FILE`, a complete ApacheDS `config.ldif`, in place of the zip's. The other options then edit it |
| `/ldap-port PORT`, `/ldaps-port PORT` | Sets `ads-systemport` of the LDAP and LDAPS transports (defaults: 10389 and 10636) |
| `/bind-address ADDRESS` | Sets `ads-transportaddress` of both transports: the one address they listen on, such as `127.0.0.1` (default: `0.0.0.0`, every interface) |
| `/no-anonymous` | Sets `ads-dsallowanonymousaccess: FALSE`: anonymous binds and searches are refused |
| `/keystore FILE` | LDAPS certificate and key: a `.p12`, `.pfx` or `.jks` keystore, with one key entry whose password is the keystore's. Copied as `conf\ldaps.p12` or `conf\ldaps.jks`, and set as `ads-keystoreFile`. Its password comes from `APACHEDS_KEYSTORE_PASSWORD` if set, otherwise from a hidden prompt; it is checked with `keytool`, and written in base64 as `ads-certificatePassword` |
| `/admin-password` | Once ApacheDS listens, binds as `uid=admin,ou=system` with `secret`, replaces its `userPassword`, and checks that the new password binds and `secret` no longer does. The password comes from `APACHEDS_ADMIN_PASSWORD` if set, otherwise from two hidden prompts, asked at the start of the deployment; it may not be `secret`. Needs the service started |
| `/firewall` | Opens the LDAP port in Windows Firewall, for the service's program only, once the password is changed. Needs `/admin-password` and an address other than the loopback |
| `/firewall-ldaps` | Opens the LDAPS port the same way |
| `/java-home DIR` | The Java to use, instead of `JAVA_HOME` or the one on PATH |
| `/heap-min MB`, `/heap-max MB` | Java heap sizes; by default the JVM's, as with ApacheDS's own launchers |
| `/startup MODE` | `auto` (default), `delayed` or `manual` |
| `/recovery` | Windows restarts the service when it fails, as for Keycloak |
| `/nostart` | Installs the service without starting it |
| `INSTALL_ROOT` | The folder that receives `apacheds-<version>\` (default: `%ProgramFiles%\ApacheDS`); it may not hold `;` or `#`, on which procrun splits its parameters |
| `SERVICE_NAME` | Default `apacheds-default`; letters, digits, dots, dashes and underscores; not `apacheds`, `cpappend` or `service`, whose `bin\` scripts the executable would shadow |

### What the deployer does

1. Checks the options, the administrator rights, the service name and Java (11 or later, 64-bit).
2. Checks the procrun zip against the SHA-512 pinned in `procrun-release.properties`, and the ApacheDS zip against
   the `.sha512` file next to it, if present, in Apache's format (uppercase groups over several lines) or
   `sha512sum`'s.
3. Unzips ApacheDS into `INSTALL_ROOT\apacheds-<version>\`, named after the zip: the 2.0.0.AM27 zip holds a folder
   named `apacheds-2.0.0.AM28-SNAPSHOT`.
4. Sets the permissions, by SID: nothing inherited; administrators and SYSTEM have full control; LocalService and
   users may read the program; only administrators, SYSTEM and LocalService, which may modify it, reach `instances\`.
   It holds the data, the configuration, which ApacheDS rewrites at its first start, and `run\.shutdown.pwd`, which
   lets whoever reads it stop the server.
5. Copies procrun into `bin\` as `apacheds-default.exe` and `apacheds-defaultw.exe`, with its licence and notice,
   and `service.bat`, then runs `bin\service.bat install`, which renames the executables after another service name.
6. Installs the `/config` file and keystore, and edits `config.ldif` as the options ask.
7. Sets the recovery actions if asked, starts the service, and waits until ApacheDS listens: until
   `run\.shutdown.port` appears in the instance.
8. With `/admin-password`, changes the administrator password over LDAP, then creates the firewall rules asked for.
   They are named `ApacheDS <SERVICE_NAME> LDAP` and `ApacheDS <SERVICE_NAME> LDAPS`; `service.bat remove` keeps
   them. Remove them with `netsh advfirewall firewall delete rule name="ApacheDS apacheds-default LDAP"`, and the
   same for `LDAPS`.

Exit codes: `0` done; `1` not installed; `3` installed, but ApacheDS stopped while starting; `4` running, or not
listening yet after 2 minutes, but `/admin-password` could not change the administrator password, which is still
`secret`; no firewall rule was made.

### The service script: bin\service.bat

`service.bat install|remove [service_name [--rename]] [--user username]`, as Keycloak's and Tomcat's. Its
environment variables: `APACHEDS_HOME` (default: the folder above `bin\`), `APACHEDS_INSTANCE` (a folder of
`instances\`; default `default`), `JRE_HOME` or `JAVA_HOME`, `SERVICE_STARTUP_MODE` (default `manual`), `JvmMs` and
`JvmMx` (default: the JVM's).

The service runs `org.apache.directory.server.UberjarMain` inside procrun, with the instance folder and `start`, and
the system properties of ApacheDS's `bin\apacheds.bat` and of its installer's `wrapper.conf`, as absolute paths. To
stop, procrun calls `UberjarMain` with `stop`, which sends the instance's shutdown password to ApacheDS's local
shutdown port; the JVM ends once ApacheDS has stopped. Not `System.exit`, as for Keycloak: ApacheDS has no shutdown
hook. As the start method returns, procrun logs "Start method returned before stop method was called" at each
start: this is expected. Keep the stop timeout above 0, in `apacheds-defaultw.exe`: procrun only waits for the
stop method then. It runs as `NT AUTHORITY\LocalService`. Logs: the instance's `log\` folder (`apacheds.log`, `procrun.*.log`,
`<service>-stdout.*.log`, `<service>-stderr.*.log`).

`service.bat remove` stops and removes the service, and keeps ApacheDS's folder and data.

### What was tested

On Linux, with the ApacheDS 2.0.0.AM27 zip (its GPG signature checked against Apache Directory's KEYS), started the
way the service starts it: absolute paths, another current folder, a space in the path.
- **Java 11, 17, 21 and 25:** ApacheDS starts in 2 to 7 seconds, with the system properties `service.bat` gives,
  and the administrator can bind.
- **Clean stop:** after `UberjarMain stop`, the JVM exits by itself, with code 0, in about half a second, also with
  start and stop called in one JVM, as procrun does. An entry written before a stop is there after a restart.
- **Readiness:** ApacheDS writes `run\.shutdown.port` after it starts listening; LDAP answers once the file exists.
- **procrun:** read in its 1.6.1 source, not run: it attaches the start thread as a non-daemon thread, so the JVM
  waits for ApacheDS to stop, and it tolerates a start method that returns while the stop timeout is above 0.
- **Configuration options:** the deployer's PowerShell code, run under PowerShell 7, edited the zip's `config.ldif`
  for the ports, the address, anonymous access and the keystore, and refused a missing entry, a repeated attribute
  and a missing attribute. ApacheDS then listened on the new ports and address only, served the keystore's
  certificate on LDAPS, and refused anonymous searches. It refused a wrong keystore password.
- **Administrator password:** the deployer's PowerShell code, under PowerShell 7, replaced `secret` with an awkward
  password (spaces, quotes, `$`, `&`, `%`, a non-ASCII letter). Java's LDAP client then confirmed that the new
  password binds and `secret` no longer does, also after a restart. A second run exits with code 5, as does a
  wrong port. On Linux, PowerShell cannot encrypt the stored password with DPAPI; that part runs only on Windows.

On Windows, the CI runs the `.bat` scripts on each push, as for Keycloak:
- **Before installing:** the usage text; a wrong `/ldap-port` or `/heap-max` stops at once, in `deploy-common.bat`,
  from the release layout and from the repository's; `/firewall` without `/admin-password` is refused.
- **Default instance**, as `README.txt` shows it: the zip's SHA-512 is verified, the service runs and the
  administrator binds with `secret`; after a stop and start it binds again; removal.
- **A setup with options**, in a folder with a space and under another service name: `/ldap-port`,
  `/ldaps-port`, `/no-anonymous`, `/keystore` with a PKCS12 file and its password from
  `APACHEDS_KEYSTORE_PASSWORD`, `/admin-password` with an awkward password from `APACHEDS_ADMIN_PASSWORD`,
  `/firewall`, `/firewall-ldaps` and `/recovery`. The new password binds and `secret` no longer does, anonymous
  searches are refused, LDAPS serves the keystore's certificate, nothing listens on the default port, and both
  firewall rules exist; the same after a stop and start; removal.

Not run on Windows yet: `/config`, `/bind-address`, the password prompts, a non-ASCII password, and a translated
Windows. To check one by hand: `bin\apacheds-default.exe //PS//apacheds-default` prints what procrun stored, and
the instance's `log\` folder holds the logs.

## Installing ActiveMQ Classic as a Windows service

ActiveMQ Classic's zip ships the Tanuki Java Service Wrapper, in `bin\win64\`, to run the broker as a service.
`deploy-activemq-service.bat` runs it with procrun instead, as for Keycloak, ApacheDS and Tomcat. It leaves the
broker's configuration, `conf\`, as the zip ships it.

### Requirements

- 64-bit Windows 10 1803, Windows Server 2019 or later, and a command prompt opened as Administrator, in 64-bit
  `cmd.exe`.
- A 64-bit Java 17 to 25, JDK or JRE, the versions ActiveMQ 6.4 supports: `JAVA_HOME`, `/java-home`, or the one
  `java` on PATH runs. A newer Java gets a warning, not a refusal.
- `deploy-activemq-service.bat`, `service.bat`, `deploy-common.bat` and `procrun-release.properties` in the same
  folder, as in the release. In this repository, the deployer finds the last two in the parent folder.
- The two zips: ActiveMQ's, `apache-activemq-6.4.0-bin.zip`, with its `.sha512` if you can, and procrun 1.6.1's (see
  [Getting the two zips](#getting-the-two-zips)).

### Quick start

From the folder of this project's ActiveMQ release (`scripts\windows\activemq\` in this repository), in an
administrator prompt, with the two zips in `C:\Deploy\`:

```bat
deploy-activemq-service.bat C:\Deploy\apache-activemq-6.4.0-bin.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

The broker then runs as the service `activemq-broker`, with the configuration the zip ships, which is not for
production:
- OpenWire listens on port 61616 on every network interface, and the broker asks clients for no credentials: the
  authentication plugin is commented out in `conf\activemq.xml`. While Windows Firewall is on, it blocks other
  computers until a rule lets them in, and the deployer makes none.
- The web console, `http://127.0.0.1:8161/admin/`, is reachable from the server only, and logs in as `admin` with
  the well-known password `admin`, from `conf\users.properties`.

Review `conf\` before letting other computers in, then restart the service. ActiveMQ's `conf\activemq.xml` explains
how to turn on authentication; the deployer has no option for it yet.

### Options

```
deploy-activemq-service.bat [/java-home DIR] [/heap-min MB] [/heap-max MB] [/startup MODE] [/recovery]
    [/nostart] ACTIVEMQ_ZIP PROCRUN_ZIP [INSTALL_ROOT] [SERVICE_NAME]
```

| Option | Effect |
|---|---|
| `/java-home DIR` | The Java to use, instead of `JAVA_HOME` |
| `/heap-min MB`, `/heap-max MB` | Java heap sizes; default 1024 each, as ActiveMQ's launchers |
| `/startup MODE` | `auto` (default), `delayed` or `manual` |
| `/recovery` | Windows restarts the service when it fails |
| `/nostart` | Installs the service without starting it |
| `INSTALL_ROOT` | The folder that receives `apache-activemq-<version>\`; default `%ProgramFiles%\ActiveMQ` |
| `SERVICE_NAME` | Default `activemq-broker`. Not `ActiveMQ`, the name `bin\win64\InstallService.bat` gives its own service: `bin\activemq.exe` would shadow `bin\activemq.bat` |

### What the deployer does

1. Checks the options, the administrator rights, the service name, the install folder (no `;` or `#`, on which
   procrun splits its options) and Java.
2. Checks the procrun zip against the SHA-512 pinned in `procrun-release.properties`, and the ActiveMQ zip against
   the `.sha512` file next to it, if present.
3. Unzips ActiveMQ into `INSTALL_ROOT\apache-activemq-<version>\`.
4. Sets the permissions, by SID: nothing inherited; administrators and SYSTEM have full control; LocalService and
   users may read the program. Only administrators, SYSTEM and LocalService, which may read it, reach `conf\`: it
   holds the broker's, console's and JMX accounts and passwords, and keystores. Only administrators, SYSTEM and
   LocalService, which may modify it, reach `data\`: the messages, in KahaDB, and the logs. In `data\tmp`, the
   JVM's temporary folder, LocalService may also delete what it holds: there Jetty makes a folder, deletes it and
   makes it again, and the web console and Jolokia do not start without it.
5. Copies procrun into `bin\` as `activemq-broker.exe` and `activemq-brokerw.exe`, with its licence and notice,
   and `service.bat`, then runs `bin\service.bat install`, which renames the executables after another service name.
6. Sets the recovery actions if asked, starts the service, and waits until the broker logs that it started, in
   `data\activemq.log`. A start that procrun reports as failed is not the end: procrun gives up when the JVM takes
   over about 3 seconds to load, while the service goes on starting.

Exit codes: `0` done; `1` not installed; `3` installed, but ActiveMQ stopped while starting.

### The service script: bin\service.bat

`service.bat install|remove [service_name [--rename]] [--user username]`, as the others and Tomcat's. Its
environment variables: `ACTIVEMQ_HOME` (default: the folder above `bin\`), `JRE_HOME` or `JAVA_HOME`,
`SERVICE_STARTUP_MODE` (default `manual`), `JvmMs` and `JvmMx` (default 1024 each).

The service runs `org.apache.activemq.console.Main start` inside procrun, with the system properties of ActiveMQ's
`bin\activemq.bat`, as absolute paths, and the module options and `-XX:+ExitOnOutOfMemoryError` of its Unix
`bin/activemq`, which `bin\activemq.bat` lacks. `Main start` returns only once the broker has stopped. To stop,
procrun calls `System.exit(0)`, as for Keycloak: the shutdown hook `Main start` sets closes the connectors and
KahaDB, as Ctrl+C does. It runs as `NT AUTHORITY\LocalService`. Logs: `data\` (`activemq.log`, `audit.log`,
`procrun.*.log`, `<service>-stdout.*.log`, `<service>-stderr.*.log`).

`service.bat remove` stops and removes the service, and keeps ActiveMQ's folder, configuration and messages.

### What was tested

On Linux, with the ActiveMQ 6.4.0 zip, its SHA-512 and its GPG signature checked against ActiveMQ's KEYS, started
the way procrun starts it: `Main start` in a thread of one JVM, in a folder with a space, with the service's options,
then `System.exit(0)` from another thread.
- **Java 17, 21 and 25:** the broker starts in about 4 seconds, with no warning from Java; its only warnings say
  that its store limits exceed the free disk space. OpenWire listens on every interface, the web console on
  127.0.0.1 only, and it asks for admin/admin.
- **Clean stop:** about a second after `System.exit`, the broker logs "is shutdown" and KahaDB is closed: the next
  start does not recover the journal, which a killed broker does ("Recovering pageFile free list due to prior
  unclean shutdown").
- **Persistent messages:** sent with ActiveMQ's own client, `bin/activemq producer`, they are there after a stop and
  start, and `bin/activemq consumer` receives them.
- **Jolokia**, the console's JMX API: it reads its access policy from `conf\jolokia-access.xml` through the
  `file:` URL the service gives, as its POST-only rule and origin check show.

On Windows, the CI runs the `.bat` scripts on each push, as for the others, with Java 21 unless said otherwise:
- **Before installing:** the usage text; a wrong `/heap-max`, from the release layout and from the repository's; an
  install folder holding a `#`.
- **Default broker**, as `README.txt` shows it: the zip's SHA-512 is verified; the service runs; OpenWire listens;
  the web console asks for credentials and takes admin/admin; Jolokia reports the version, and refuses a request
  without an `Origin` header, as `conf\jolokia-access.xml` asks. Five persistent messages
  sent before a stop and start are there after it, KahaDB logs no recovery, and they are received; removal keeps
  `data\kahadb`.
- **A setup with options**, in a folder with a space and under another service name: Java 25, `/heap-max 512`
  alone, which takes the minimum down with it, `/startup delayed` and `/recovery`, checked through Jolokia, the
  JVM arguments the broker prints and `sc`; a stop and start; removal.

All passed, the first time on 2026-12-16. The earlier runs found the two points above that the Linux tests could
not: procrun's early give-up, and the folder Jetty could not delete in `data\tmp` under Modify alone. Before
removing each service, the test saves a report on `data\tmp` with its logs: why Modify was not enough is not known.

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
| Apache Directory Server (ApacheDS) 2.0.0.AM27, zip distribution | https://directory.apache.org/apacheds/downloads.html | Apache License 2.0 |
| Apache ActiveMQ Classic 6.4.0, `apache-activemq-6.4.0-bin.zip` | https://activemq.apache.org/components/classic/download/ | Apache License 2.0 |

The Windows CI also uses, on GitHub's runners only: the GitHub Actions `checkout`, `cache`, `upload-artifact` and
`download-artifact` (MIT License), and the runner image's Java 17, 21 and 25, OpenJDK builds, and PostgreSQL 17
(PostgreSQL License). The CI caches the zips above in the repository's Actions cache.

None is stored in this repository: each is downloaded when needed. The Windows deployer copies procrun's
`LICENSE.txt` and `NOTICE.txt` next to its executables, as the Apache License asks. See `NOTICE`.

`scripts/windows/keycloak/service.bat`, `scripts/windows/apacheds/service.bat` and `scripts/windows/activemq/service.bat`
take their commands, arguments and environment variables from Apache Tomcat's `bin\service.bat` (Apache License 2.0),
so that Keycloak, ApacheDS and ActiveMQ are managed the same way. Their code is this project's own: no
Tomcat code is copied.

`scripts/windows/keycloak/service.bat` gives Keycloak the Java options of Keycloak's own `bin/kc.bat` (Apache License 2.0).
`scripts/windows/apacheds/service.bat` gives ApacheDS the system properties of its `bin\apacheds.bat` and of its
installer's `conf\wrapper.conf` (Apache License 2.0).
`scripts/windows/activemq/service.bat` gives ActiveMQ the Java options of its `bin\activemq.bat`, `bin/activemq` and
`bin\win64\wrapper.conf` (Apache License 2.0).

## Releases

Each release on GitHub has one zip per product. Keycloak's, `JServiceDeployer-keycloak-<version>.zip`, holds only
what deploys Keycloak, in one folder:
- `deploy-keycloak-service.bat`;
- `service.bat`, which the deployer installs into Keycloak's `bin\`;
- `deploy-common.bat`, the subroutines the deployers share, which stays next to the deployer;
- `procrun-release.properties`, procrun's pinned checksum;
- `README.txt`, the short instructions;
- `LICENSE`, which the Apache License asks to give to recipients.

ApacheDS's, `JServiceDeployer-apacheds-<version>.zip`, holds the same files for ApacheDS:
`deploy-apacheds-service.bat`, its `service.bat` and `README.txt`, `deploy-common.bat`, `procrun-release.properties`
and `LICENSE`. Releases up to 1.2.0 have no `deploy-common.bat`: each deployer held its own copy of those subroutines.
ActiveMQ's, `JServiceDeployer-activemq-<version>.zip`, holds the same for ActiveMQ, from the release after
1.3.0 on.

The project was named Windows Service Scripts up to 1.3.0, and the zips of those releases keep that name:
`windows-service-scripts-<product>-<version>.zip`, and `windows-service-scripts-for-keycloak-1.0.0.zip` for 1.0.0.

None includes the product or procrun, which the administrator downloads, nor the documentation, which stays
here. To build them, tag the commit `v<version>` and run `scripts/make-release.sh <version>`, which builds every
product's zip, or `scripts/make-release.sh <version> keycloak` for one only; `CHANGELOG.md` lists the
changes of each version.

## Licence

This project is licensed under the [Apache License 2.0](LICENSE). See `NOTICE` for its attributions.

## Trademarks

Keycloak™ is a trademark of its respective owner. Apache, Apache Commons, Commons Daemon, Apache Directory, ApacheDS,
ActiveMQ, Apache ActiveMQ and Tomcat are trademarks of the Apache Software Foundation. Windows is a trademark of Microsoft Corporation. GitHub is a
trademark of its respective owner. Postgres and PostgreSQL are trademarks or registered trademarks of the PostgreSQL
Community Association of Canada. This project is an independent work,
not affiliated with, endorsed or sponsored by any of them; it names them only to say what it works with.
