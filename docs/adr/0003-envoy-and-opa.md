# Envoy and OPA for application access

**Status:** accepted

**Why it came up:** The brief wants access decided from identity, device state and context. RADIUS decides at connection time and per network, not per application.

**Decision:** Envoy stops every request and asks OPA. If OPA does not answer, access is denied.

**What it costs us:** More configuration than a plain reverse proxy, and one more service to keep running.
