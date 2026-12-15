Windows Service Scripts
=======================

Deploys Keycloak(TM) as a Windows service, run by Apache Commons Daemon procrun.


1. Download the two zips into one folder, for instance C:\Deploy\

   Keycloak 26.8.2, with its .sha1 file:
     https://github.com/keycloak/keycloak/releases/download/26.8.2/keycloak-26.8.2.zip
     https://github.com/keycloak/keycloak/releases/download/26.8.2/keycloak-26.8.2.zip.sha1

   Procrun, exactly this version:
     https://archive.apache.org/dist/commons/daemon/binaries/windows/commons-daemon-1.6.1-bin-windows.zip

   The server also needs a 64-bit Java 21 or later, installed.


2. Keep this zip's files together: the deployer needs deploy-common.bat and
   procrun-release.properties next to it. In a command prompt opened as
   Administrator, in this folder:

     deploy-keycloak-service.bat C:\Deploy\keycloak-26.8.2.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip

   Keycloak then runs as the service "Keycloak", in a trial setup, not for production:
     http://localhost:8080/admin

   For production (hostname, HTTPS, database, first administrator...), see the options:
     deploy-keycloak-service.bat /?


3. Without /admin-user, create the first administrator:

     sc stop Keycloak
     "C:\Program Files\Keycloak\keycloak-26.8.2\bin\kc.bat" bootstrap-admin user --optimized
     sc start Keycloak


To remove the service:
     "C:\Program Files\Keycloak\keycloak-26.8.2\bin\service.bat" remove

Documentation: https://github.com/j4ckk0/windows-service-scripts

Licensed under the Apache License 2.0 (see LICENSE). Keycloak is a trademark of its respective owner;
Apache Commons Daemon is a trademark of The Apache Software Foundation; Windows is a trademark of
Microsoft Corporation. This project is not affiliated with or endorsed by any of them.
