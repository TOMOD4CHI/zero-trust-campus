# WireGuard between PCs, IPsec between sites

**Status:** accepted

**Why it came up:** The PCs are in different homes, and the simulated campus needs its own site-to-site VPN.

**Decision:** WireGuard stands in for the Internet and carries only site WAN addresses. IPsec carries campus traffic between the VyOS firewalls.

**What it costs us:** Two layers of encryption lower the usable packet size and speed. We measure both.
