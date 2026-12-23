# Deploying Keycloak as a Windows service, step by step

This guide installs Keycloak™ as a Windows service from two zips, and nothing else:
- **Steps 1 to 4** give you a trial Keycloak running as a service in a few minutes.
- **Going to production** then adds a hostname, HTTPS and a database.

Every option, and other setups, are in the project's `README.md`. Versions below are those of this guide:
Keycloak 26.8.2 and procrun 1.6.1. Use yours.

## What you need

You download two zips, in step 1. On the server:
- 64-bit Windows Server 2019, Windows 10 1803, or later, and an administrator account.
- A 64-bit Java 21 or later, JDK or JRE, installed in a folder every account can read, such as `C:\Program Files\...`.
  Keycloak is a Java program; the deployer finds the installed Java by itself.
- This project's Keycloak release, `JServiceDeployer-keycloak-<version>.zip`, from
  https://github.com/j4ckk0/JServiceDeployer/releases, unzipped into `C:\Deploy\`. It creates
  `C:\Deploy\JServiceDeployer-keycloak-<version>\`, with the deployer, `service.bat`, `deploy-common.bat`,
  `procrun-release.properties`, a short `README.txt` and `LICENSE`.
  Up to 1.3.0, the zip and its folder are named `windows-service-scripts-keycloak-<version>`.

## Step 1: download the two zips

The deployer works from two zips, which you download from their publishers: Keycloak's, and procrun's, the Apache
Commons Daemon program that runs Keycloak as a service. Put them in one folder on the server, for instance
`C:\Deploy\`. If the server has no Internet access, download them on another computer and copy them over: the
deployer itself downloads nothing.

**Keycloak:** from https://www.keycloak.org/downloads, the server zip, `keycloak-26.8.2.zip` for the version of this
guide. It links to the release on GitHub, from which you also need the `.sha1` file:
- https://github.com/keycloak/keycloak/releases/download/26.8.2/keycloak-26.8.2.zip
- https://github.com/keycloak/keycloak/releases/download/26.8.2/keycloak-26.8.2.zip.sha1

Keep `keycloak-26.8.2.zip.sha1` next to the zip: the deployer checks the zip against it.

**Procrun:** Apache Commons Daemon 1.6.1 for Windows, `commons-daemon-1.6.1-bin-windows.zip`, from the Apache
archive:
- https://archive.apache.org/dist/commons/daemon/binaries/windows/commons-daemon-1.6.1-bin-windows.zip

Use exactly this version: the deployer checks the zip against the SHA-512 it has pinned for 1.6.1, and refuses any
other. The project's page, https://commons.apache.org/proper/commons-daemon/, describes procrun.

You should now have:

```text
C:\Deploy\keycloak-26.8.2.zip
C:\Deploy\keycloak-26.8.2.zip.sha1
C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

## Step 2: run the deployer

Open a command prompt **as Administrator** (right-click, "Run as administrator"). Go to the release's folder, and
give the deployer the two zips. Replace `<version>` with the release's:

```bat
cd /d C:\Deploy\JServiceDeployer-keycloak-<version>
deploy-keycloak-service.bat C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

The deployer checks the zips and Java before it changes anything. A problem stops it with an `ERROR:` line, and
nothing is installed: see [If something goes wrong](#if-something-goes-wrong). Then it:
1. unzips Keycloak into `C:\Program Files\Keycloak\keycloak-26.8.2`;
2. sets the permissions;
3. configures a trial setup;
4. builds Keycloak;
5. installs the service `Keycloak`, started automatically with Windows;
6. starts it.

It takes a minute or two, and ends with:

```text
Service Keycloak installed: Keycloak 26.8.2 in C:\Program Files\Keycloak\keycloak-26.8.2
It starts automatically with Windows.
Keycloak is running. If it has no administrator yet, stop the service, then create one:
...
TRIAL SETUP, NOT FOR PRODUCTION: plain HTTP, no fixed hostname, embedded database.
  Admin console, from this server: http://localhost:8080/admin
```

The trial setup:
- **Plain HTTP** on port 8080, without a fixed hostname;
- **Embedded database**, in `C:\Program Files\Keycloak\keycloak-26.8.2\data\h2\`;
- **Local only:** Windows Firewall, when on, as by default, keeps it reachable from the server only.

It is meant for trying Keycloak and the service, not for real users: see [Going to production](#going-to-production).

## Step 3: create the first administrator

A new Keycloak has no administrator. Create one, from the same administrator prompt:

```bat
sc stop Keycloak
"C:\Program Files\Keycloak\keycloak-26.8.2\bin\kc.bat" bootstrap-admin user --optimized
sc start Keycloak
```

`bootstrap-admin` asks for a user name and a password. It creates a temporary administrator: log in with it, then
create your permanent administrators in the admin console, and delete the temporary one.

## Step 4: check that it works

- `sc query Keycloak` shows `RUNNING`.
- On the server, http://localhost:8080/admin shows the admin console, and the temporary administrator can log in.

The logs are in `C:\Program Files\Keycloak\keycloak-26.8.2\data\log\`:
- `keycloak-stdout.<date>.log`: Keycloak's own log;
- `keycloak-stderr.<date>.log`: its errors;
- `procrun.<date>.log`: the service's start and stop.

## Going to production

A production Keycloak needs three more things:

| What | Details |
|---|---|
| A hostname | The name users will reach Keycloak at, for instance `sso.example.com`, in your DNS |
| An HTTPS certificate | For that hostname: a certificate and its private key in PEM format, or a `.p12` / `.pfx` keystore |
| A database | An empty database and a user who owns it, on PostgreSQL, MySQL, MariaDB or SQL Server |

Then you deploy again, with them.

### Write keycloak.conf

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

Do not put the HTTPS certificate or the ports in this file: the deployer's options set them. Keep the file private:
it holds the database password. The deployer installs it where only administrators and the service can read it.

Without a file of your own, the deployer's options can set the same: `/hostname https://sso.example.com /db postgres
/db-host dbserver.example.com /db-name keycloak /db-username keycloak`. It then asks for the database password, or
reads it from `KC_DB_PASSWORD`, and escapes it for you. Add `/admin-user admin` to create the first administrator
during the deployment, instead of Step 3.

### Prepare the HTTPS certificate

Put your certificate files somewhere on the server, for instance in `C:\Deploy\`. Use one of these two forms:

- **PEM files:** `server.crt.pem`, the certificate followed by its chain, and `server.key.pem`, its private key.
- **A keystore:** `server.p12` (or `.pfx`, or `.jks`), with its password. The deployer asks for the password, or
  reads it from the `KC_HTTPS_KEY_STORE_PASSWORD` variable. It never appears on a command line.

If Keycloak must trust a company CA, for instance to reach the database or an LDAP directory over TLS, export that CA
certificate in PEM format too, for instance `C:\Deploy\company-ca.pem`. A DER `.cer` file converts with:

```bat
certutil -encode company-ca.cer company-ca.pem
```

### Deploy again

Remove the trial service, then delete the trial's folder, `C:\Program Files\Keycloak\keycloak-26.8.2`. Its
embedded database goes with it: realms, users and settings created during the trial stay in that database, not in
the new one. Recreate them in the production Keycloak, or export them first with `kc.bat export`.

```bat
"C:\Program Files\Keycloak\keycloak-26.8.2\bin\service.bat" remove
rmdir /s "C:\Program Files\Keycloak\keycloak-26.8.2"
```

Then run the deployer with your files, from the release's folder. With PEM files:

```bat
cd /d C:\Deploy\JServiceDeployer-keycloak-<version>
deploy-keycloak-service.bat ^
  /conf C:\Deploy\keycloak.conf ^
  /cert C:\Deploy\server.crt.pem /key C:\Deploy\server.key.pem ^
  /https-port 443 /firewall ^
  /heap-max 2048 /recovery ^
  C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip
```

With a keystore, replace the `/cert` and `/key` line with `/keystore C:\Deploy\server.p12`. To trust a company CA,
add `/truststore C:\Deploy\company-ca.pem`. If the database runs on the same server, add `/startup delayed`, so that
Keycloak starts after it.

What these options do:

| Option | Effect |
|---|---|
| `/conf` | Installs your `keycloak.conf`; with it, there is no trial setup |
| `/cert`, `/key` | Install the HTTPS certificate and its key |
| `/https-port 443` | Serves HTTPS on port 443 instead of 8443 |
| `/firewall` | Opens that port in Windows Firewall, for Keycloak only |
| `/heap-max 2048` | Gives Java up to 2 GB of memory, instead of 512 MB |
| `/recovery` | Makes Windows restart the service if it fails |

The deployer ends as in step 2, without the trial warning. Then create the first administrator, as in step 3, and
check:
- https://sso.example.com/admin shows the admin console.
- From another computer, the same address works: the firewall port is open.

If it ends with `ERROR: Keycloak stopped while starting`, the service is installed, but Keycloak refused its
configuration: see below.

## If something goes wrong

**The deployer stops with `ERROR:` before installing.** Nothing changed. The message says what to fix:

| Message | Fix |
|---|---|
| `Run this script from a command prompt opened as Administrator.` | Open the prompt with "Run as administrator" |
| `No Java found` or `Keycloak needs Java 21 or later` | Install a 64-bit Java 21+, or give its folder with `/java-home "C:\Program Files\Java\jdk-21"` |
| `A service named Keycloak already exists` | Remove it first: `"C:\Program Files\Keycloak\keycloak-26.8.2\bin\service.bat" remove`, with the path of its Keycloak folder |
| `... already exists; remove it or choose another INSTALL_ROOT` | An earlier install left its folder: delete it, or add another install folder after the two zips |
| `... does not match the SHA-512 in procrun-release.properties` | The procrun zip is damaged or not version 1.6.1: download it again, from the address in step 1 |
| `SHA-1 mismatch for ...` | The Keycloak zip is damaged, or its `.sha1` belongs to another version: download both again |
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
scratch: remove the service, delete the Keycloak folder, and deploy again.

## Later tasks

**Change the configuration.** Edit `conf\keycloak.conf` as above, then restart the service: `sc stop Keycloak`,
then `sc start Keycloak`. After changing `db`, `features`, `health-enabled` or another build option, run
`kc.bat build` before starting.

**Update Java.** The service keeps the Java folder it was installed with. If the update installs Java in another
folder, open `C:\Program Files\Keycloak\keycloak-26.8.2\bin\keycloakw.exe`, the service's settings window. Set the
new folder in its Java tab, then restart the service.

**Upgrade Keycloak.**
1. Back up the database.
2. Download the new version's zip and `.sha1` (step 1).
3. Remove the service: `"C:\Program Files\Keycloak\keycloak-26.8.2\bin\service.bat" remove`. It keeps the old folder.
4. Deploy the new zip with the same options.

The new folder sits next to the old one. Keycloak updates the database itself when it first starts. Compare
the new version's `bin\kc.bat` Java options with those in `bin\service.bat`, as the README explains.

**Remove Keycloak.** Run `"C:\Program Files\Keycloak\keycloak-26.8.2\bin\service.bat" remove`. It stops and removes the service, and keeps the Keycloak
folder: delete it once you no longer need its configuration and logs. Firewall rules the deployer opened stay: delete
them with `netsh advfirewall firewall delete rule name="Keycloak Keycloak HTTPS"` (or `... HTTP`, `... management`).
A later deploy replaces them anyway.

Keycloak™ is a trademark of its respective owner, and Windows a trademark of Microsoft Corporation; this project is
not affiliated with or endorsed by either. See the README.
