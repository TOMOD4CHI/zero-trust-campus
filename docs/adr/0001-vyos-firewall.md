# VyOS as firewall and router

**Status:** accepted

**Why it came up:** Each site needs routing, a layer 3/4 firewall and IPsec, on PCs with little memory.

**Decision:** One VyOS node per site does all three. Its text config fits in Git.

**What it costs us:** No application-layer filtering; Envoy covers that for web apps. Everyone must run the same build.
