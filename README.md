# Docker and Kubernetes: Lakeview Patient Portal

> **Loom walkthrough:** _link coming soon_

**AWS Lab 4 of the Lakeview Health cloud engineering series.**

The Lakeview patient portal, containerized and taken from a laptop to production style Amazon EKS. Docker Compose for local development; a kind cluster for Kubernetes fundamentals, troubleshooting drills, Helm, autoscaling, disruption budgets, network policies and RBAC; then a 3 AZ EKS cluster with private nodes, an ALB created from a Kubernetes Ingress (HTTPS and DNS ready when a domain is set), External Secrets from Secrets Manager, encrypted EBS storage, Pod Identity for every controller, and Okta users mapped into the cluster through Identity Center. CI deploys the Helm chart into a real cluster on every push.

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
| Helm | One chart, per environment values for kind and EKS, upgrade and rollback ([`charts/portal`](charts/portal)) |
| Scaling and resilience | HPA on CPU, PodDisruptionBudget, topology spread across nodes and AZs, node drain without an outage |
| Network and access control | NetworkPolicy (only the app reaches Postgres); RBAC support role that can't delete, exec or read Secrets |
| Amazon EKS | 3 AZ private nodes, API restricted to one IP, access entries, KMS encrypted Secrets, audit logs ([`eks/terraform`](eks/terraform)) |
| Pod Identity | Separate least privilege IAM roles for the load balancer controller, External Secrets, EBS CSI (and ExternalDNS when a domain is used) |
| Ingress to ALB | AWS Load Balancer Controller builds the ALB, restricted to one IP; optional ACM HTTPS and ExternalDNS through one variable |
| Identity integration | Okta → Identity Center read only role → EKS access policy scoped to one namespace |
| CI | Unit tests, Helm lint, Terraform validate, and an end to end Helm deploy plus RBAC checks on a fresh cluster ([`ci.yml`](.github/workflows/ci.yml)) |

## Results

| Test | Expected | Result |
| --- | --- | --- |
| Compose stack | `/db` connected; data survives `down` / `up` | _pending_ |
| Cluster deploy | 3 portal pods across 2 workers, Postgres ready | _pending_ |
| Self healing | Deleted pod replaced automatically | _pending_ |
| Rolling update + rollback | v1 → v2 with no downtime, `rollout undo` back to v1 | _pending_ |
| Drills | 5 failures found and fixed with `kubectl` | _pending_ |
| Helm + HPA | Scaled 3 → 8 under load and back | _pending_ |
| Node drain | PDB kept 2+ pods serving | _pending_ |
| NetworkPolicy | Random pod blocked from Postgres, app still connected | _pending_ |
| EKS | ALB address serves the app, `/db` connected | _pending_ |
| Okta read only | Ava can list pods, gets Forbidden on delete and Secrets | _pending_ |
| Audit | Ava's denied delete found in EKS audit logs | _pending_ |
| CI | End to end test green on a fresh cluster | _pending_ |

## Engineering standards

- **Every push:** format and validate checks, tests, and a Trivy scan for misconfigurations and committed secrets, published to the repo's Security tab.
- **Dependabot** (paused until this project is built) will open grouped monthly pull requests to keep GitHub Actions, Terraform providers, packages and base images current.
- **Changes go through pull requests** with a template (what and why, testing, risk and rollback, security impact) and a CODEOWNERS review.

## Run it

See [LAB-GUIDE.md](LAB-GUIDE.md). Parts 1 to 4 are free on your Mac; Parts 5 and 6 run on EKS (about $0.60 an hour while up).

---

## Lakeview Health cloud engineering series

| # | Project | Focus |
| --- | --- | --- |
| 1 | [aws-landing-zone](https://github.com/jasonroland-tech/aws-landing-zone) | Organizations, SCPs, org CloudTrail, Okta sign in |
| 2 | [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) | VPC, ECS Fargate, ALB with WAF, Multi AZ RDS |
| 3 | [aws-cicd-oidc](https://github.com/jasonroland-tech/aws-cicd-oidc) | GitHub Actions to ECS with OIDC, no stored keys, then Terraform through a PR pipeline |
| 4 | **docker-kubernetes-lab** (this repo) | Docker, Kubernetes, Helm, then EKS |
| 5 | [aws-ssm-linux-ops](https://github.com/jasonroland-tech/aws-ssm-linux-ops) | Linux and Windows fleet ops with Systems Manager |
| 6 | [aws-observability-dr](https://github.com/jasonroland-tech/aws-observability-dr) | Alarms, backups, restore testing and a cost review |
| 7 | [aws-security-automation](https://github.com/jasonroland-tech/aws-security-automation) | GuardDuty, Security Hub, auto remediation, DynamoDB audit log |
| 8 | [aws-cloud-migration](https://github.com/jasonroland-tech/aws-cloud-migration) | Rehost an Azure VM with MGN, then make it highly available |

Identity and access management labs: see the [identity lab series](https://github.com/jasonroland-tech/active-directory-lab#lakeview-health-identity-lab-series).
