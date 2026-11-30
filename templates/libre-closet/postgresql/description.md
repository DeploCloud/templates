Deploys Libre Closet with a bundled PostgreSQL service in place of the default SQLite database; migrations run automatically on start.
Garment data persists in the PostgreSQL volume and uploaded photos in the app data volume.
User accounts are enabled with a generated JWT secret; register your account after the first start, then set DISABLE_REGISTRATION to true and redeploy to close sign-ups.
