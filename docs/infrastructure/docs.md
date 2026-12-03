---
title: "antalos documentation · Architecture"
description: "Starlight builds, GHCR images, NGINX replicas, and HTTPS delivery."
---

<nav class="guide-switcher" aria-label="antalos documentation guide sections"><a href="/user-guide/docs/">Use</a><a href="/infrastructure/docs/">Architecture</a><a aria-current="page" href="/admin-guide/docs/">Operate</a></nav>

Astro Starlight reads Markdown from `docs/` through `site/src/content.config.ts`. The static build is copied into an unprivileged NGINX image and published by GitHub Actions. Two stateless k3s NGINX replicas serve the image on port 8080. Talos Traefik reaches the k3s Service through the home HAProxy bridge. cert-manager manages `docs-tls`.

## Components

<figure class="architecture-diagram" aria-label="antalos documentation · component flow">
<div class="diagram-heading">antalos documentation · component flow</div>
<ol class="diagram-flow" role="list"><li class="diagram-stage"><span class="diagram-label">Build</span><ul><li>docs/ + site/</li><li>Astro -> image in GHCR</li></ul></li><li class="diagram-stage"><span class="diagram-label">Delivery</span><ul><li>k3s Deployment</li><li>2 NGINX replicas</li></ul></li><li class="diagram-stage"><span class="diagram-label">Read</span><ul><li>Service <- Traefik HTTPS</li><li>Reader / static search index</li></ul></li></ol>
</figure>

## Data and recovery

Content, CSS, components, navigation, and build definitions live in Git. The serving pods have no application database. Preserve the source repository and access to published images for recovery.

## Availability and failure behavior

**replicated static serving tier with placement-compatible rolling updates.**

The expected behavior assumes healthy replicas with the intended placement and reachable dependencies. Verify it in a failure drill on your deployment.

### Component redundancy

| Component | Declared layout | Mechanism |
| --- | --- | --- |
| NGINX | 2 stateless k3s replicas; required host anti-affinity | The Service routes to ready copies of the same image. |
| Persistent state | None in serving pods | Pages and search assets are reconstructed from Git and the built image. |
| Eviction | PDB minimum 1 | A voluntary eviction should retain one healthy serving pod. |
| Rollout | maxSurge 0; maxUnavailable 1 | Replaces one replica at a time and requires two eligible nodes for both replicas to become ready. |

### Failover and recovery

The surviving NGINX pods serve new requests after endpoint detection/routing converges. No database promotion or volume restoration is required. The failed node does not contain the only copy of the site source or published image.

### Failure scenarios

| Failure | Expected behavior and remaining dependency |
| --- | --- |
| One k3s node | At least one frontend replica remains. Kubernetes can schedule a replacement on the spare node if it is eligible. If the failed node also hosts a bridge, the remaining bridge must be reachable. |
| A second failure before recovery | Check surviving endpoints and capacity before further maintenance. For replicated data or voting groups, check the remaining copies and quorum. |

Both ingress entrypoints depend on the home HAProxy bridge VIP.

### Upgrades and voluntary maintenance

The rollout frees one occupied slot before scheduling its replacement. A failed replacement leaves one old ready replica serving while operators inspect image pulls or readiness.

### Availability limits

Ingress, DNS, network, and API-driven endpoint updates remain shared dependencies. The k3s Deployment uses a digest-pinned GHCR image. Publish the image, update the pin in Git, then use the k3s operator workflow to roll it out. Check the running pod image IDs to verify the deployed image.

### Improving availability

Retain commit-tagged images for rollback and exercise real requests during one-node maintenance. Monitor refresh Jobs, rollout readiness, and public delivery separately.

See [platform availability](/infrastructure/availability/) for shared dependencies and failure-test criteria.

## Configuration ownership

Keep the serving workload in `k3s-apps/docs/` and its image pin in `k3s-apps/variables.yaml`. The Talos ingress and TLS resources remain in `apps/docs/`.

- [`app.yaml`](https://github.com/antblu/antalos/blob/main/apps/docs/app.yaml)
- [`certificate.yaml`](https://github.com/antblu/antalos/blob/main/apps/docs/certificate.yaml)
- [`deployment.yaml`](https://github.com/antblu/antalos/blob/main/apps/docs/deployment.yaml)

## Related guides

- [deployment guide](/admin-guide/docs/) for setup and recovery
- [official documentation](https://starlight.astro.build/) for product configuration
