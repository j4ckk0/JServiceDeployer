Windows Service Scripts
=======================

Deploys an Apache ActiveMQ(TM) Classic broker as a Windows service, run by Apache Commons
Daemon procrun.


1. Download the two zips into one folder, for instance C:\Deploy\

   ActiveMQ Classic 6.4.0, the Windows zip, with its .sha512 file:
     https://archive.apache.org/dist/activemq/6.4.0/apache-activemq-6.4.0-bin.zip
     https://archive.apache.org/dist/activemq/6.4.0/apache-activemq-6.4.0-bin.zip.sha512

   Procrun, exactly this version:
     https://archive.apache.org/dist/commons/daemon/binaries/windows/commons-daemon-1.6.1-bin-windows.zip

   The server also needs a 64-bit Java 17 to 25, installed.


2. Keep this zip's files together: the deployer needs deploy-common.bat and
   procrun-release.properties next to it. In a command prompt opened as
   Administrator, in this folder:

     deploy-activemq-service.bat C:\Deploy\apache-activemq-6.4.0-bin.zip C:\Deploy\commons-daemon-1.6.1-bin-windows.zip

   ActiveMQ then runs as the service "activemq-broker", with the configuration the zip
   ships, not for production. Options (Java, heap, startup, recovery...):
     deploy-activemq-service.bat /?


3. Before other computers connect, review the configuration in
   "C:\Program Files\ActiveMQ\apache-activemq-6.4.0\conf":
   - OpenWire listens on port 61616 on every network interface, and the broker asks
     clients for no credentials: its authentication plugin is commented out in
     activemq.xml. While Windows Firewall is on, it keeps other computers out.
   - The web console, http://127.0.0.1:8161/admin/ from this server only, logs in as
     admin with the well-known password admin: change it in users.properties.
   Then restart the service: sc stop activemq-broker, then sc start activemq-broker.


To remove the service (the messages stay in data\kahadb):
     "C:\Program Files\ActiveMQ\apache-activemq-6.4.0\bin\service.bat" remove

Documentation: https://github.com/j4ckk0/windows-service-scripts

Licensed under the Apache License 2.0 (see LICENSE). Apache, ActiveMQ, Apache ActiveMQ and
Apache Commons Daemon are trademarks of The Apache Software Foundation; Windows is a trademark
of Microsoft Corporation. This project is not affiliated with or endorsed by any of them.
