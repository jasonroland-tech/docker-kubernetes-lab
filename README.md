# Docker and Kubernetes: Lakeview Patient Portal

> **Loom walkthrough:** _link coming soon_

The Lakeview patient portal, containerized and run two ways: with Docker Compose for local development (app plus PostgreSQL in one command), and on a 3 node Kubernetes cluster (kind) with replicas, health probes, a StatefulSet database on a persistent volume, zero downtime rolling updates, rollbacks, and a set of break and fix troubleshooting drills. CI spins up a real cluster on every push and tests the deployment end to end.

## What this proves

| Skill | Evidence |
| --- | --- |
| Docker | Layer cached, non root image ([`Dockerfile`](app/Dockerfile)); run, logs, exec, inspect |
| Docker Compose | App + Postgres, health check gating, named volume ([`compose.yaml`](compose.yaml)) |
| Kubernetes workloads | Deployment (3 replicas), StatefulSet with a PVC, Services, Namespace ([`k8s/`](k8s)) |
| Configuration and secrets | ConfigMap for settings; password in a Secret created at deploy time, never in Git |
| Reliability | Readiness and liveness probes, resource requests and limits, `maxUnavailable: 0` rolling updates, `rollout undo` |
| Container security | runAsNonRoot, read only root filesystem, all capabilities dropped, no privilege escalation |
| Troubleshooting | ImagePullBackOff, Pending (insufficient memory), failed readiness, bad config, StatefulSet recovery ([`docs/troubleshooting.md`](docs)) |
| CI | GitHub Actions builds, creates a kind cluster, deploys and checks the database connection ([`ci.yml`](.github/workflows/ci.yml)) |

## Results

| Test | Expected | Result |
| --- | --- | --- |
| Compose stack | `/db` connected; data survives `down` / `up` | _pending_ |
| Cluster deploy | 3 portal pods across 2 workers, Postgres ready | _pending_ |
| Self healing | Deleted pod replaced automatically | _pending_ |
| Rolling update + rollback | v1 → v2 with no downtime, `rollout undo` back to v1 | _pending_ |
| Drills | 5 failures found and fixed with `kubectl` | _pending_ |
| CI | End to end test green on a fresh cluster | _pending_ |

## Run it

See [LAB-GUIDE.md](LAB-GUIDE.md). Cost: $0, everything runs on your Mac.
