# Deploying Keycloak as a Windows service, step by step

This guide takes you from nothing to Keycloak™ running as a Windows service, started with Windows, on HTTPS, with
its own database. It follows one typical production setup. Every option, and the other setups, are in the
project's `README.md`.

At the end, you will have:
- Keycloak in `C:\Program Files\Keycloak\keycloak-26.8.2`, run by the Windows service `Keycloak`;
- the service started automatically with Windows, and restarted by Windows if it fails;
- HTTPS on port 443, open in Windows Firewall;
- a first administrator to log in to the admin console.

Versions below are those of this guide: Keycloak 26.8.2 and procrun 1.6.1. Use yours.

## Before you start

You need:

| What | Details |
|---|---|
| The server | 64-bit Windows Server 2019, Windows 10 1803, or later, and an administrator account on it |
| Java | A 64-bit Java 21 or later, JDK or JRE, installed in a folder every account can read, such as `C:\Program Files\...` |
| This project | The project folder on the server, for instance `C:\Deploy\windows-service-scripts-for-keycloak` |
| A hostname | The name users will reach Keycloak at, for instance `sso.example.com`, in your DNS |
| An HTTPS certificate | For that hostname: a certificate and its private key in PEM format, or a `.p12` / `.pfx` keystore |
| A database | An empty database and a user who owns it, on PostgreSQL, MySQL, MariaDB or SQL Server |

Keycloak can run without a database server, on an embedded database, but only for trials: do not use that in
production.

## Step 1: get the two zips

The deployer works from two zips: Keycloak's, and procrun's, the Apache Commons Daemon program that runs Keycloak
as a service. Download them on any machine with Internet access, from the project folder:

```bat
scripts\windows\download-keycloak.bat
scripts\windows\download-procrun.bat
```

On Linux, `scripts/download-keycloak.sh` and `scripts/download-procrun.sh` do the same. Each script checks what it
downloads, and puts it in `externals\`:

```text
externals\keycloak\keycloak-26.8.2.zip
externals\keycloak\keycloak-26.8.2.zip.sha1
externals\procrun\commons-daemon-1.6.1-bin-windows.zip
```

If the server has no Internet access, copy the project folder to it, `externals\` included. The deployer itself
downloads nothing.

## Step 2: check Java

On the server, open a command prompt **as Administrator** (right-click, "Run as administrator"). Check Java:

```bat
"%JAVA_HOME%\bin\java" -version
```

The output must show version 21 or later, and `64-Bit`. If `JAVA_HOME` is not set, either set it for this prompt:

```bat
set "JAVA_HOME=C:\Program Files\Java\jdk-21"
```

or give that folder to the deployer later, with `/java-home "C:\Program Files\Java\jdk-21"`. Use your Java's real
folder.

## Step 3: write keycloak.conf

Create a file, for instance `C:\Deploy\keycloak.conf`, with your hostname and database:

```properties
hostname=https://sso.example.com
db=postgres
db-url-host=dbserver.example.com
db-url-database=keycloak
db-username=keycloak
db-password=the-database-password
```

For another database, set `db` to `mysql`, `mariadb` or `mssql`; Keycloak includes their drivers. In a password,
write `\\` for a `\`, and `$$` for a `$`: `keycloak.conf` gives both a special meaning.

Do not put the HTTPS certificate or the ports in this file: the deployer's options set them, in step 5. Keep the file
private: it holds the database password. The deployer installs it where only administrators and the service can read
it.

## Step 4: prepare the HTTPS certificate

Put your certificate files somewhere on the server, for instance in `C:\Deploy\`. Use one of these two forms:

- **PEM files:** `server.crt.pem`, the certificate followed by its chain, and `server.key.pem`, its private key.
- **A keystore:** `server.p12` (or `.pfx`, or `.jks`), with its password. The deployer asks for the password, or
  reads it from the `KC_HTTPS_KEY_STORE_PASSWORD` variable. It never appears on a command line.

If Keycloak must trust a company CA, for instance to reach the database or an LDAP directory over TLS, export that CA
certificate in PEM format too, for instance `C:\Deploy\company-ca.pem`. A DER `.cer` file converts with:

```bat
certutil -encode company-ca.cer company-ca.pem
```

## Step 5: run the deployer

In the administrator prompt, go to the project folder and run the deployer. With PEM files:

```bat
cd /d C:\Deploy\windows-service-scripts-for-keycloak
scripts\windows\deploy-keycloak-service.bat ^
  /conf C:\Deploy\keycloak.conf ^
  /cert C:\Deploy\server.crt.pem /key C:\Deploy\server.key.pem ^
  /https-port 443 /firewall ^
  /heap-max 2048 /recovery ^
  externals\keycloak\keycloak-26.8.2.zip externals\procrun\commons-daemon-1.6.1-bin-windows.zip
```

With a keystore, replace the `/cert` and `/key` line with `/keystore C:\Deploy\server.p12`. To trust a company CA,
add `/truststore C:\Deploy\company-ca.pem`. If the database runs on the same server, add `/startup delayed`, so that
Keycloak starts after it.

What these options do:

| Option | Effect |
|---|---|
| `/conf` | Installs your `keycloak.conf` |
| `/cert`, `/key` | Install the HTTPS certificate and its key |
| `/https-port 443` | Serves HTTPS on port 443 instead of 8443 |
| `/firewall` | Opens that port in Windows Firewall, for Keycloak only |
| `/heap-max 2048` | Gives Java up to 2 GB of memory, instead of 512 MB |
| `/recovery` | Makes Windows restart the service if it fails |

The deployer checks every file and option before it changes anything. A wrong value stops it with an `ERROR:` line,
and nothing is installed: fix the value and run it again. Then it:
1. unzips Keycloak into `C:\Program Files\Keycloak\keycloak-26.8.2`;
2. sets the permissions;
3. installs the configuration and the certificate;
4. builds Keycloak;
5. installs the service;
6. opens the firewall port;
7. starts the service.

It takes a minute or two, and ends with:

```text
Service Keycloak installed: Keycloak 26.8.2 in C:\Program Files\Keycloak\keycloak-26.8.2
It starts automatically with Windows.
Keycloak is running. If it has no administrator yet, stop the service, then create one:
```

If it ends with `ERROR: Keycloak stopped while starting`, the service is installed, but Keycloak refused its
configuration: see [If something goes wrong](#if-something-goes-wrong).

## Step 6: create the first administrator

A new Keycloak has no administrator. Create one, from the same administrator prompt:

```bat
sc stop Keycloak
"C:\Program Files\Keycloak\keycloak-26.8.2\bin\kc.bat" bootstrap-admin user --optimized
sc start Keycloak
```

`bootstrap-admin` asks for a user name and a password. It creates a temporary administrator: log in with it, then
create your permanent administrators in the admin console, and delete the temporary one.

## Step 7: check that it works

- `sc query Keycloak` shows `RUNNING`.
- https://sso.example.com/admin shows the admin console, and the temporary administrator can log in.
- From another computer, the same address works: the firewall port is open.

The logs are in `C:\Program Files\Keycloak\keycloak-26.8.2\data\log\`:
- `keycloak-stdout.<date>.log`: Keycloak's own log;
- `keycloak-stderr.<date>.log`: its errors;
- `procrun.<date>.log`: the service's start and stop.

## If something goes wrong

**The deployer stops with `ERROR:` before installing.** Nothing changed. The message says what to fix:

| Message | Fix |
|---|---|
| `Run this script from a command prompt opened as Administrator.` | Open the prompt with "Run as administrator" |
| `JAVA_HOME is not set` or `Keycloak needs Java 21 or later` | Install a 64-bit Java 21+, then set `JAVA_HOME` or use `/java-home` |
| `A service named Keycloak already exists` | Remove it first: `scripts\windows\undeploy-keycloak-service.bat` |
| `... already exists; remove it or choose another INSTALL_ROOT` | An earlier install left its folder: delete it, or add another install folder after the two zips |
| `... does not match the SHA-512 in procrun-release.properties` | The procrun zip is damaged or the wrong one: download it again |
| `The keystore password holds a backslash just before a dollar sign` or `starts or ends with a space` | Keycloak cannot read such a password: change it with `keytool -storepasswd` |

**The deployer ends with `ERROR: Keycloak stopped while starting`.** The service is installed, but Keycloak refused
to start. Above the error, the deployer shows the end of Keycloak's logs:
- **HTTPS:** `Key material not provided to setup HTTPS` means no certificate was given.
- **Hostname:** a message about the hostname means `hostname` is missing from `keycloak.conf`.
- **Database:** a connection error means `db-url-host`, the port, the database name, the user or the password is
  wrong, or the database server is not reachable.
- **Port:** an "address already in use" error means another program has the port, for instance IIS on 443.

Fix it in `C:\Program Files\Keycloak\keycloak-26.8.2\conf\keycloak.conf`, opened from an administrator prompt or
editor. If you changed `db` or another build option, rebuild first:

```bat
"C:\Program Files\Keycloak\keycloak-26.8.2\bin\kc.bat" build
sc start Keycloak
```

Run `kc.bat build` from a prompt without `KC_...` variables: Keycloak would read them as options. Or start again from
scratch: undeploy, delete the Keycloak folder, and deploy again.

## Later tasks

**Change the configuration.** Edit `conf\keycloak.conf` as above, then restart the service: `sc stop Keycloak`,
then `sc start Keycloak`. After changing `db`, `features`, `health-enabled` or another build option, run
`kc.bat build` before starting.

**Update Java.** The service keeps the Java folder it was installed with. If the update installs Java in another
folder, open `C:\Program Files\Keycloak\keycloak-26.8.2\bin\keycloakw.exe`, the service's settings window. Set the
new folder in its Java tab, then restart the service.

**Upgrade Keycloak.**
1. Back up the database.
2. Download the new version's zip (step 1).
3. Remove the service: `scripts\windows\undeploy-keycloak-service.bat`. It keeps the old folder.
4. Deploy the new zip with the same options (step 5).

The new folder sits next to the old one. Keycloak updates the database itself when it first starts. Compare
the new version's `bin\kc.bat` Java options with those in `bin\service.bat`, as the README explains.

**Remove Keycloak.** Run `scripts\windows\undeploy-keycloak-service.bat`. It removes the service and its firewall
rules, and keeps the Keycloak folder: delete it once you no longer need its configuration and logs.

Keycloak™ is a trademark of its respective owner, and Windows a trademark of Microsoft Corporation; this project is
not affiliated with or endorsed by either. See the README.
