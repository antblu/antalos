---
title: "Renovate · Architecture"
description: "A non-HA scheduled dependency updater with disposable local state and GitHub App authentication."
---

<nav class="guide-switcher" aria-label="Renovate guide sections"><a href="/user-guide/renovate/">Use</a><a aria-current="page" href="/infrastructure/renovate/">Architecture</a><a href="/admin-guide/renovate/">Operate</a></nav>

Renovate runs on k3s as a **non-HA stateless CronJob**. The k3s operator creates the namespace and applies manifests from `k3s-apps/renovate/`. The `k3s-renovate` Application in Argo CD reports ConfigMap and CronJob drift through Rancher. Each hourly Job runs one pod, processes repositories accessible to the GitHub App installation, and exits. `concurrencyPolicy: Forbid` prevents scheduled runs from overlapping.

## Placement and availability

The hostname selector uses `RENOVATE_NODE` and currently targets `vegas26-node-0`. The k3s operator installs the `renovate-batch` PriorityClass so serving workloads at default priority can reclaim capacity. Each pod requests 100m CPU, 512Mi memory, and 1Gi ephemeral storage. Limits are two CPUs, 2Gi memory, and 10Gi ephemeral storage.

A lost target node interrupts its current run. Kubernetes can retry within the Job's one-retry budget and 50-minute deadline once the node is schedulable again. An operator can change the node selector for future Jobs. GitHub stores durable branches, pull requests, and onboarding state. Each run rebuilds local clones and cache.

## Authentication and storage

The SealedSecret is encrypted for the k3s controller and scoped to `renovate/renovate-github-app`. Its PEM key is mounted read-only and used by `config.js` to obtain a fresh installation token. The token exists in process memory and expires after an hour. The Job deadline prevents a run from deliberately extending past that lifetime. The pod uses UID and GID 8000 for non-root network access on the Android-backed nodes. Verify that the UID is unassigned on a replacement phone and can resolve DNS and reach the GitHub API before changing placement.

The pod runs as UID/GID 12021, has no Kubernetes API token, and drops Linux capabilities. `/tmp` uses an 8Gi `emptyDir`; other container-local files are ephemeral too. No persistent cache or shared filesystem is required. Outbound access to GitHub and dependency registries is required; no inbound endpoint is exposed.

Image tag, schedule, node selector, and public App identifiers live in `k3s-apps/variables.yaml`. Dependency discovery covers centralized application Helm, image, and library pins, project-local VM workload pins, and native package, provider, and action manifests. The coverage workflow checks discovery with Renovate itself. Sealed credentials and the service's Kubernetes resources live under `k3s-apps/renovate/`. See the [runbook](/admin-guide/renovate/) for deployment, rotation, and verification.
