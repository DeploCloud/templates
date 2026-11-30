Deploys ClearFlask, an open-source feedback tool with voting boards, roadmaps and changelogs, in its single-tenant platform mode: the Connect frontend, the API server with an embedded DynamoDB store, and MariaDB for search.
The server volume keeps the generated configuration and secrets, the embedded database and uploaded files; MariaDB keeps the search index.
Sign up with the super-admin email (admin@ followed by your domain unless you change CLEARFLASK_SUPER_ADMIN_EMAIL), then create your project.
To send notification emails, add the CLEARFLASK_SMTP_HOST, CLEARFLASK_SMTP_PORT, CLEARFLASK_SMTP_USER and CLEARFLASK_SMTP_PASSWORD variables to the server service.
