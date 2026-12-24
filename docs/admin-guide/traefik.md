---
title: "Traefik · Operate"
description: "Configure Traefik entrypoints, routes, TLS, and forward-auth."
---

<nav class="guide-switcher" aria-label="Traefik guide sections"><a href="/user-guide/traefik/">Use</a><a href="/infrastructure/traefik/">Architecture</a><a aria-current="page" href="/admin-guide/traefik/">Operate</a></nav>

Use `apps/traefik/` with the [shared deployment workflow](/admin-guide/deploy-an-application/) to render manifests, prepare credentials, and reconcile the Application.

## 1. Prepare dependencies and inputs

1. Deploy MetalLB, reserve `INGRESS_LOAD_BALANCER_IP`, and set `TRAEFIK_HOST` and chart version.

2. Prepare cert-manager and Authentik before relying on the protected dashboard. Keep protocol ports aligned across chart entry points, Services, and upstream firewall rules.

## 2. Reconcile the application

Push the reviewed manifests and variables to the branch Argo CD tracks. Let the root app-of-apps discover the Application and run its hooks in order. Keep unresolved templates out of direct Kubernetes applies.

From the repository root, inspect the Application and its namespace:

```bash title="Inspect deployment state"
/home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig kubeconfig \
  -n argocd get application traefik

/home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig kubeconfig \
  -n traefik get pods,svc,pvc
```

Confirm the expected Git revision synced and the required workloads are ready. Then test the service.

## 3. Complete identity and first access

The dashboard uses Authentik forward-auth. Create a proxy provider for the dashboard origin and assign it to the embedded outpost. The manifest includes a dashboard-host `/outpost.goauthentik.io/` route that bypasses the auth middleware. Other protected apps need equivalent host-specific routes; adding the middleware annotation alone does not create those callbacks.

## 4. Connect and operate the service

1. Test the dashboard with an allowed and a denied user. Confirm the root redirect reaches `/dashboard/`.

2. Exercise representative HTTP, TLS, TCP, and UDP routes from the network where clients run.

3. Keep auth callbacks and non-browser protocol paths free from recursive interactive login challenges.

### Publish HTTPS routes

The `publichttps` entrypoint requires explicit opt-in. For a Kubernetes Ingress that serves a whole public hostname, set `traefik.ingress.kubernetes.io/router.entrypoints` to `websecure,publichttps` so the host also works through private DNS. For an application with a public webhook and private UI, create a separate Ingress on `publichttps` with `Exact` webhook paths. Keep the application's main Ingress on `websecure`. The entrypoint uses the existing TLS Secrets and CrowdSec middleware.

Follow the [Azure HTTPS cutover](/admin-guide/azure-edge/#cut-over-public-https) when enabling this path on existing proxies.

The Jellyfin route in `apps/jellyfin/` uses a selectorless Service and EndpointSlice to reach the Debian Caddy proxy over HTTPS. Set `JELLYFIN_HOST` and `JELLYFIN_CADDY_ADDRESS` in `apps/variables.yaml`. Traefik requests its public certificate through cert-manager and uses the Jellyfin hostname to verify Caddy's certificate. To check the public path, resolve the hostname using public DNS and request `/System/Info/Public` with TLS verification enabled.

## Availability before maintenance

**HA ingress process tier for one serving-node loss; upstream routing and established connections remain separate.**

The declared rolling strategy retains a serving instance and does not require a third anti-affined placement. Client connections on a terminating instance still need graceful completion or reconnect.

Exercise HTTP, TCP, UDP, and WSS separately, document router/DNS availability, and measure client reconnection rather than equating a surviving proxy with uninterrupted sessions.

Review [failure behavior](/infrastructure/traefik/#availability-and-failure-behavior) before maintenance.

## 5. Maintain and recover

Routes, middleware, entry points, and certificates are declarative. Preserve authentication-provider configuration and DNS/router state alongside Git. Traefik does not persist application sessions or files.

Read the target version’s release notes and record a recovery point before upgrading. See [routine operations](/admin-guide/operations/) and [disaster recovery](/admin-guide/disaster-recovery/).

## Troubleshooting

An HTTP 404 often means no router matched; a 502/503 points toward backend connectivity or readiness. A 404 specifically on the outpost path needs provider and host-route inspection. Examine the layer that generated the response before changing application replicas.

## Manifest and upstream reference

- [`app.yaml`](https://github.com/antblu/antalos/blob/main/apps/traefik/app.yaml)
- [`certificate.yaml`](https://github.com/antblu/antalos/blob/main/apps/traefik/certificate.yaml)
- [`forward-auth.yaml`](https://github.com/antblu/antalos/blob/main/apps/traefik/forward-auth.yaml)
- [`metrics.yaml`](https://github.com/antblu/antalos/blob/main/apps/traefik/metrics.yaml)
- [`rustdesk-udp.yaml`](https://github.com/antblu/antalos/blob/main/apps/traefik/rustdesk-udp.yaml)

[Official Traefik documentation](https://doc.traefik.io/traefik/).
