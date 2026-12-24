/// Whether this is the public browser version (scripts/build_site_app.sh): it
/// cannot reach a PC, so every repair runs by copy and paste.
const siteApp = bool.fromEnvironment('SITE_APP');
