# Validation

**Owner:** Shino

**Holds:** Scenario scripts, measurements and evidence

**Tasks:** S7, S8 in [the plan](../docs/plan.md)

## Scripts

| Script | Runs on | Proves |
|---|---|---|
| `check-doors.sh` | Any user PC of Site B or C | Which services of Site A are open or closed |
| `trace-path.py` | Any user PC of Site B or C | At which router the packets stop |
| `play-site-a.py` | `zt-core`, with `sudo` | Scenarios 1, 2, 5, 12, 13 and 19, and the delays with and without Envoy. Stops OPA for a few seconds |
| `scenario-11.sh` | `zt-core`, with `sudo` | How long a disabled account keeps its access. It enables the account again at the end |
| `../underlay/gateway/test-home-leak.sh` | EVE-NG VM of Sites A and B, as root | The campus cannot reach the home network |

## Played by hand from Site C

27 December, `admin01` on the laptop `10.3.40.10` (VLAN 40), through IPsec to the real Site A.

| Scenario | Done | Result | Evidence |
|---|---|---|---|
| 3 | Password, then `records` | Second factor required, then the page | [scenario_03](evidence/scenario_03/) |
| 5 | Same user, no certificate sent (Cancel in the browser) | 403 `device` | [scenario_05](evidence/scenario_05/) |
| 15 | `finance` after 20:00 | 403 `hours` | [scenario_15](evidence/scenario_15/) |

The log server of Site A kept two of these denials. The request number links Envoy, which says who and where, to OPA, which says why ([screenshots](evidence/site-c-logs/), UTC time):

| Scenario | Envoy: time, client, device, page | Request | OPA |
|---|---|---|---|
| 15 | 21:08:40, `admin01` from `10.3.40.10`, `ADMIN-PC-01`, `finance` | `cb0cdc79-...` | `hours` |
| 5 | 21:18:31, `admin01` from `10.3.40.10`, no certificate, `records` | `8e7b0e1b-...` | `device` |

Not played yet: the `zone` half of scenario 15, and scenario 7 (agent stopped).

Type the whole address, with `https://`. Without it the browser tries port 80, which the firewalls drop, and the page loads forever.
