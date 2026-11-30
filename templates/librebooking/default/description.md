Deploys LibreBooking, a web application for reserving rooms, equipment and other shared resources, together with a MariaDB database and a cron container that runs reminder and cleanup jobs.
The configuration file, uploaded images, reservation attachments, the terms of service file and the database are stored in persistent volumes.
After the first start, run the installer at /Web/install with the generated install password and the database credentials, then register an account using the LB_ADMIN_EMAIL address to become administrator.
