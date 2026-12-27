# Campus time server

**Owner:** Baha

**Holds:** chrony config and its installer

Gives one time to the whole campus, on `10.1.60.123` port 123 (UDP).

**Why:** the campus has no Internet, so each clock drifts alone. Tokens (3 minutes), certificates, the 5-minute limit on device reports, finance hours and the dates in the logs all depend on the clock. With one source, every machine agrees.

`zt-core` takes the time from the Internet while it still has a NAT card. Without it, it gives its own time: the campus stays in agreement, and only the real hour can drift slowly.

## Deploy

1. On `zt-core`, **while it still has Internet** (it installs one package): `sudo bash installer-ntp.sh`. Compare the time it prints with your phone.
2. On VyOS-A, load `sites/site-a/vyos-a.stage4.txt`. Then the same on VyOS-B and VyOS-C with their own file: `configure`, paste, `compare`, `commit`, `save`.
3. On each Linux machine inside the campus without Internet:

```
sudo mkdir -p /etc/systemd/timesyncd.conf.d
printf '[Time]\nNTP=10.1.60.123\n' | sudo tee /etc/systemd/timesyncd.conf.d/campus.conf
sudo systemctl restart systemd-timesyncd
```

## Check

| Where | Command | Expected |
|---|---|---|
| A router | `show ntp` | `^*` in front of `10.1.60.123`, after about 10 seconds |
| A PC | `timedatectl timesync-status` | `Server: 10.1.60.123` |

Guests and the applications cannot reach it. Neither needs it.

## Limits

- One server: if it stops, the clocks keep running and drift slowly.
- The time is not signed. Inside a site, a machine in the middle could lie about it. NTS would fix that, and is out of scope.
- The posture collector dates each report with its own clock, so a PC with a wrong clock cannot make a report look fresh.
