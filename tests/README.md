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

## Check

To be written with the first working version.
