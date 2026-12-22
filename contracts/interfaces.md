# Interfaces between our parts

## 1. Token: Keycloak (Baha) to OPA (Shino)

| Claim | Example | Use |
|---|---|---|
| `preferred_username` | `admin01` | Device owner check |
| `realm_access.roles` | `["ADMIN_STAFF"]` | Role check |
| `acr` | `silver` (level 1), `gold` (level 2) | Login strength |
| `student_id` | `S001`, students only | Own record check |
| `iss`, `aud`, `exp` | | Checked by Envoy |

Access tokens last 3 minutes.

## 2. Request: Envoy (Baha) to OPA (Shino)

| OPA input | Meaning |
|---|---|
| `input.attributes.request.http.headers.authorization` | The token, already verified by Envoy |
| `input.attributes.request.http.host`, `.path`, `.method` | Requested resource |
| `input.attributes.source.principal` | Device, e.g. `urn:campus:device:ADMIN-PC-01`; empty without a certificate |
| `input.attributes.source.address.socketAddress.address` | Client IP, used to find the zone |

Capture one real request on day one and save it as `policies/opa/tests/sample-input.json`. If a field differs, fix this file first.

## 3. Device record: posture collector to OPA (both Shino)

Stored at `data.devices["ADMIN-PC-01"]`:

```json
{
  "owner": "admin01",
  "revoked": false,
  "flagged": false,
  "firewall_enabled": true,
  "disk_encrypted": true,
  "security_agent_running": true,
  "updates_ok": true,
  "ip": "10.2.40.15",
  "last_seen": "2026-12-22T18:00:00Z"
}
```

The device ID comes from the certificate, never from the report. The collector sets `last_seen` from its own clock.

## 4. Logs: everyone to the log server (Baha)

Syslog to `10.1.90.10`. JSON where the tool supports it. Envoy and OPA lines both carry `x-request-id`. No tokens, cookies or passwords.
