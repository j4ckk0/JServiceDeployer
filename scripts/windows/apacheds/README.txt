Windows Service Scripts
=======================

Deploys Apache Directory Server (ApacheDS) as a Windows service, run by Apache Commons Daemon procrun.


1. Download the two zips into one folder, for instance C:\Deploy\

   ApacheDS 2.0.0.AM27, the zip, with its .sha512 file:
     https://archive.apache.org/dist/directory/apacheds/dist/2.0.0.AM27/apacheds-2.0.0.AM27.zip
     https://archive.apache.org/dist/directory/apacheds/dist/2.0.0.AM27/apacheds-2.0.0.AM27.zip.sha512

   Procrun, exactly this version:
     https://archive.apache.org/dist/commons/daemon/binaries/windows/commons-daemon-1.6.1-bin-windows.zip

   The server also needs a 64-bit Java 11 or later, installed.


2. Keep this zip's files together: the deployer needs deploy-common.bat and
   procrun-release.properties next to it. In a command prompt opened as
   Administrator, in this folder:

     deploy-apacheds-service.bat C:\Deploy\apacheds-2.0.0.AM27.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip

   ApacheDS then runs as the service "apacheds-default", with its default instance as ApacheDS
   ships it, not for production: ldap://localhost:10389

   Or set it up at once, for instance:

     deploy-apacheds-service.bat /no-anonymous /keystore C:\Config\ldap.p12 /admin-password /firewall /firewall-ldaps C:\Deploy\apacheds-2.0.0.AM27.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip

   All options (ports, address, LDAPS, Java, heap, startup...): deploy-apacheds-service.bat /?


3. Without /admin-password, change the administrator password at once: it is the well-known
   "secret". With an LDAP client, such as Apache Directory Studio, connect to localhost:10389 as
   uid=admin,ou=system, password secret, and change the userPassword of uid=admin,ou=system.
   Anonymous access is allowed too, unless /no-anonymous, and LDAP listens on every network
   interface: while Windows Firewall is on, it keeps other computers out; review the instance's
   configuration before letting them in.


To remove the service:
     "C:\Program Files\ApacheDS\apacheds-2.0.0.AM27\bin\service.bat" remove

Documentation: https://github.com/j4ckk0/windows-service-scripts

Licensed under the Apache License 2.0 (see LICENSE). Apache, Apache Directory, ApacheDS and Apache
Commons Daemon are trademarks of The Apache Software Foundation; Windows is a trademark of Microsoft
Corporation. This project is not affiliated with or endorsed by any of them.
