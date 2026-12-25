# Lab certificates

**Owner:** Shino

**Holds:** the public CA certificate, `ca.crt`, and the steps to issue certificates

**Tasks:** S2 in [the plan](../docs/plan.md)

The CA lives in `~/campus-ca` on Shino's PC, outside Git. **`ca.key` never leaves that folder**, except for an offline backup: whoever holds it and its password can create a trusted device.

## Deploy

We use [`step`](https://github.com/smallstep/cli) in Docker. Run this once per terminal:

```
mkdir -p ~/campus-ca && chmod 700 ~/campus-ca && cd ~/campus-ca
step() { docker run --rm -it --user $(id -u):$(id -g) -e HOME=/tmp -v ~/campus-ca:/w -w /w --entrypoint step smallstep/step-cli "$@"; }
```

**The CA, once.** Already done. A second CA would break every certificate issued so far.

```
step certificate create "Campus CA" ca.crt ca.key --profile root-ca --not-after 8760h
```

**A device.** The ID in the SAN is what OPA receives.

```
step certificate create ADMIN-PC-01 ADMIN-PC-01.crt ADMIN-PC-01.key --profile leaf --ca ca.crt --ca-key ca.key --san urn:campus:device:ADMIN-PC-01 --not-after 1440h --no-password --insecure
step certificate p12 ADMIN-PC-01.p12 ADMIN-PC-01.crt ADMIN-PC-01.key
```

The `.p12` file is for the browser. The `.key` and `.p12` files go only on that device.

**A server.** Its owner creates the key and sends only the request (`.csr`). Read the request before signing, because every name in it is copied into the certificate:

```
openssl req -in envoy.csr -noout -verify -subject -text | grep -E 'verify|subject|DNS|URI|CA:'
openssl x509 -req -in envoy.csr -CA ca.crt -CAkey ca.key -copy_extensions copy -days 60 -out envoy.crt
```

Sign only if the names are the ones in `contracts/addressing-plan.yml`, and neither `URI:` nor `CA:TRUE` appears. A `URI:urn:campus:device:...` in a server request would create a valid device identity.

## Devices

| Certificate | Used for |
|---|---|
| `ADMIN-PC-01` | `admin01`'s own device |
| `STU-PC-01` | Student scenarios, and scenario 14 (`admin01` on someone else's device) |
| `IT-PC-01` | To issue if not done yet. `itadm01`'s own device: netmgmt refuses any other |

## Check

```
openssl verify -CAfile ca.crt ADMIN-PC-01.crt
openssl x509 -in ADMIN-PC-01.crt -noout -ext subjectAltName
```

Expected: `OK`, and `URI:urn:campus:device:ADMIN-PC-01`.

SHA-256 of the `ca.crt` file:

`0a06dbcebb9baae54dce686322c965f5316f5c9507e880468825977ae548181d`
