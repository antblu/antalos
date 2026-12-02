---
title: LittleLink-Server
description: Publish a stateless profile page and verify its public HTTPS route.
---

LittleLink-Server publishes a public profile page with links configured through environment variables. The serving Deployment lives in `k3s-apps/littlelink/`. Set the profile, links, and image tag in `k3s-apps/variables.yaml`. The hostname and Talos ingress are declared in the Talos application tree. The upstream container registry publishes the `latest` tag, which Kubernetes resolves at container startup. [LittleLink-Server configuration](https://github.com/timothystewart6/littlelink-server)

## Publish and verify

1. Point the hostname at the public HTTPS edge used by the cluster. Cert-manager uses the `letsencrypt-prod` DNS-01 issuer to obtain the certificate consumed by Traefik.
2. Publish the manifests to the branch watched by Argo CD and apply the rendered k3s workload with the operator kubeconfig. Confirm that the `k3s-littlelink` Application is Synced and Healthy, all three pods are Ready on separate nodes, and the Talos `littlelink-tls` Certificate is Ready.
3. Open the HTTPS hostname from outside the cluster and verify the profile page and its outbound link destinations. The `/healthcheck` endpoint should return HTTP 200.

## Availability

The ClusterIP Service routes to three stateless replicas, one per k3s node. A rolling update replaces one replica at a time, and the disruption budget requires two available replicas for voluntary evictions. During graceful termination, a ten-second pre-stop delay keeps the process running while Traefik updates its endpoints. After Kubernetes removes a failed endpoint, new requests can reach the surviving replicas through Traefik and the k3s bridge. A replacement waits for another eligible worker. Public access depends on DNS, the shared edge, Traefik, and valid TLS.

Git holds the configuration needed to reconstruct the workload. The service has no database or persistent volume. Profile images and outbound destinations are fetched by visitors and depend on their own hosts.
