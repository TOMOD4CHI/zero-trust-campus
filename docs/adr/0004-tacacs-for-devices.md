# TACACS+ for network devices

**Status:** accepted

**Why it came up:** Administrators reach routers over SSH, which Envoy does not see.

**Decision:** TACACS+ checks logins, limits commands by role and records what was run.

**What it costs us:** A second account store beside Keycloak, and weak built-in encryption. Traffic stays inside campus VLANs and IPsec.
