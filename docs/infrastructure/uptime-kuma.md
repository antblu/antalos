---
title: Uptime Kuma · Architecture
description: Understand the single monitoring process and its Litestream-backed SQLite recovery.
---

<nav class="guide-switcher" aria-label="Uptime Kuma guides"><a href="/user-guide/uptime-kuma/">Use</a><a aria-current="page" href="/infrastructure/uptime-kuma/">Architecture</a><a href="/admin-guide/uptime-kuma/">Operate</a></nav>

Uptime Kuma runs as one Deployment replica. Its live SQLite database is in pod-local storage; a Litestream sidecar copies database state to an NFS-backed backup volume. Replacement starts with a restore attempt before the application runs.

## Components and state

| Component | Declared behavior |
| --- | --- |
| Application | One replica serving on container port 3001 |
| Live data | `/app/data` in an `emptyDir` volume |
| Database | `/app/data/kuma.db` |
| Restore | Init container restores only when the database is absent and a replica exists |
| Continuous copy | Litestream native sidecar writes the configured backup |
| Durable backup mount | `uptime-kuma-backup` claim from `storage.yaml` |
| Public ingress | `UPTIME_KUMA_HOST` serves status-page paths and published status APIs only |
| Administrator ingress | `UPTIME_KUMA_ADMIN_HOST` uses Authentik forward auth with an unprotected outpost callback route; Kuma's own login is disabled in application settings |
| TLS | `uptime-kuma-tls` covers both hostnames |
| Pod ingress policy | Only Traefik pods may reach Kuma on port 3001 |

## Availability and failure behavior

**A recoverable singleton, without a hot serving replica.** Replacement interrupts checks and the UI while a new process restores and starts. The rollout permits the one application replica to be unavailable. A `minAvailable: 1` PDB can block voluntary eviction; it does not turn the workload into an HA monitor.

The restore flags allow startup without a backup. After startup, check that Kuma recovered its monitor definitions and history. Litestream covers the configured SQLite database. Back up other required files under `/app/data` yourself.

The monitor is inside the same cluster it observes. Cluster, ingress, or external-storage failure can remove both the service and its monitoring view. An independent external monitor is required to observe those failures from outside this failure domain.

The staging manifests in `k3s-apps/uptime-kuma/` prepare a single k3s writer using the same Litestream export. After cutover, Talos Traefik still terminates public TLS and enforces the Authentik and public status-page rules. It reaches k3s through a mutually authenticated phone bridge. The pod mounts status-page uploads from NFS separately from its restored SQLite database. Checks for Talos-only TCP services use a private authenticated HTTPS probe on Talos. Each probe opens and closes a connection to a target from the repository allowlist and reports the result without forwarding application traffic. The two probe replicas run on separate Talos nodes and depend on Talos DNS and ingress.

Kuma uses the home resolver for private monitor names. The phone boot script in `infrastructure/phone-k3s/kuma-monitor-routes.sh` routes only the approved TCP destinations on the Debian guests from the k3s CNI bridge through Tailscale. Install the script as `/data/adb/service.d/96-antalos-kuma-monitor-routes.sh` on each eligible Android host and run it once for live activation. The `remove` argument removes only its own rules. `UPTIME_KUMA_NODE` keeps the writer on the phone that passed the full monitor reachability check. Failure of that phone interrupts monitoring until it recovers or an operator verifies another phone and changes placement.

## Ownership

`apps/uptime-kuma/` declares the workload, storage, Litestream configuration, certificate, and two ingress paths. `UPTIME_KUMA_*` values belong in application variables. Monitors, notification targets, status-page definitions, and the disabled-auth setting are application state stored after deployment. The public root displays a status page only after an administrator publishes it and assigns `status.antblu.net` in Kuma's domain settings. The public path allowlist must be reviewed when Kuma changes its frontend or status API paths.

See [administration](/admin-guide/uptime-kuma/) and the [upstream wiki](https://github.com/louislam/uptime-kuma/wiki).
