# Diagrams

Addresses and rules come from [`contracts/`](../../contracts/). If a contract changes, update the diagram in the same PR.

## Architecture

### The three sites

The drawing on the first page of the repository.

![The three sites](architecture/00-sites.svg)

### Overview

The three sites, what each one runs and who owns it. WireGuard stays outside the campus, on the gateways. ([source](architecture/01-overview.mmd))

![Overview](architecture/01-overview.png)

### Two tunnels

WireGuard joins the sites' gateways through the hub. IPsec runs inside it, from router to router, and carries the campus traffic. A to B is shown; the other links work the same way. ([source](architecture/02-tunnels.mmd))

![Two tunnels](architecture/02-tunnels.png)

### Site A, datacenter

Zero Trust core, protected apps and log server. ([source](architecture/03-site-a.mmd))

![Site A, datacenter](architecture/03-site-a.png)

### Site B, main campus

User networks and the public portal. ([source](architecture/04-site-b.mmd))

![Site B, main campus](architecture/04-site-b.png)

### Site C, annex

Small remote site, with a real laptop as the test device. ([source](architecture/05-site-c.mmd))

![Site C, annex](architecture/05-site-c.png)

### Firewall rules

What each zone may reach. Everything not shown is dropped. ([source](architecture/06-firewall-zones.mmd))

![Firewall rules](architecture/06-firewall-zones.png)

### Zero Trust control plane

Who gives facts, who decides and who enforces. ([source](architecture/07-control-plane.mmd))

![Zero Trust control plane](architecture/07-control-plane.png)

### Monitoring

Where logs come from and where they end up. Dotted parts are optional. ([source](architecture/08-monitoring.mmd))

![Monitoring](architecture/08-monitoring.png)

## Workflow

### Access request

One request to the finance app, from login to answer. ([source](workflow/01-access-request.mmd))

![Access request](workflow/01-access-request.png)

### Step-up login

When a password is enough and when the OTP is needed. ([source](workflow/02-step-up-login.mmd))

![Step-up login](workflow/02-step-up-login.png)

### Policy decision

The five checks OPA makes. One failure is enough to deny. ([source](workflow/03-policy-decision.mmd))

![Policy decision](workflow/03-policy-decision.png)

### Device posture

How a device proves its health, and what happens when it stops. ([source](workflow/04-device-posture.mmd))

![Device posture](workflow/04-device-posture.png)

### Network device administration

How TACACS+ controls and records router and switch commands. ([source](workflow/05-device-admin.mmd))

![Network device administration](workflow/05-device-admin.png)

### Git workflow

From picking a task to a tagged version. ([source](workflow/06-git-workflow.mmd))

![Git workflow](workflow/06-git-workflow.png)

### Task dependencies

What waits for what. Blue: Saif. Green: Baha. Orange: Ayoub. Thick line: longest chain. ([source](workflow/07-task-dependencies.mmd))

![Task dependencies](workflow/07-task-dependencies.png)

### Schedule

22 to 31 December. Orange bars must not slip. ([source](workflow/08-schedule.mmd))

![Schedule](workflow/08-schedule.png)

## Changing a diagram

Edit the `.mmd` file, then rebuild its image from this folder:

```
npx -p @mermaid-js/mermaid-cli mmdc -i architecture/01-overview.mmd -o architecture/01-overview.png -c theme.json -s 2
```

You can also paste the source into https://mermaid.live and export a PNG.
