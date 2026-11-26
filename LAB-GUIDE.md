# Lab guide: Docker and Kubernetes, hands on

**Scenario:** Lakeview's patient portal ships as a container. Developers run it locally with its database in one command, and the platform team runs it on Kubernetes with 3 replicas, health checks, a database with its own persistent disk, zero downtime updates and one command rollbacks. Then you break it in the ways it breaks in real life and fix it with `kubectl`.

**Three labs, 40 to 45 minutes each. Cost: $0.** Everything runs on your Mac.

📸 = screenshot for the README.

## Before you start

| Tool | Check | Install |
| --- | --- | --- |
| Docker Desktop | `docker version` | docker.com/products/docker-desktop (free for personal use). Open it once so the engine starts |
| kind | `kind version` | `brew install kind` |
| kubectl | `kubectl version --client` | `brew install kubectl` |

In Docker Desktop > Settings > Resources, give it at least **4 GB of memory**.

```bash
cd ~/Desktop/"Azure Project"
git clone https://github.com/jasonroland-tech/docker-kubernetes-lab.git && cd docker-kubernetes-lab
```

## Lab 1: Docker (40 min)

**1. Build an image.**
```bash
docker build --build-arg APP_VERSION=v1 -t portal:v1 app
docker images portal
```
*What happened:* Docker read [`app/Dockerfile`](app/Dockerfile) top to bottom. Each line is a **layer**. Build again and it finishes in seconds, because unchanged layers are cached. That's why `requirements.txt` is copied before the code: changing code doesn't reinstall packages.

**2. Run it.**
```bash
docker run -d --name portal -p 8080:8080 portal:v1
curl localhost:8080/            # {"version":"v1", ...}
curl localhost:8080/db          # "not configured": no database yet
```
`-d` runs it in the background. `-p 8080:8080` maps your Mac's port to the container's port.

**3. Look inside.**
```bash
docker ps                        # running containers
docker logs portal               # gunicorn's output, including your two requests
docker exec portal whoami        # "portal": it does NOT run as root (Dockerfile USER line)
docker inspect portal --format '{{.Config.Env}}'
docker stop portal && docker rm portal
```
📸 `whoami` returning `portal`.

**4. The app plus its database, one command.** Create a `.env` file (Git ignores it) and start the stack:
```bash
echo "DB_PASSWORD=$(openssl rand -hex 16)" > .env
docker compose up --build -d
docker compose ps                # db shows (healthy); app started only after it was
curl localhost:8080/db           # "database": "connected"
```
Read [`compose.yaml`](compose.yaml): two services on a private network where the app reaches the database by the name `db`, a health check, `depends_on` that waits for it, and a **volume** so data survives restarts. 📸 the `connected` response.

**5. Prove the volume.**
```bash
docker compose down              # containers gone, volume kept
docker volume ls | grep pgdata   # still there
docker compose up -d             # same data comes back
docker compose down -v           # -v deletes the volume too
```

## Lab 2: Kubernetes basics (40 min)

**6. Create a 3 node cluster.**
```bash
kind create cluster --config kind-config.yaml
kubectl get nodes                # 1 control-plane, 2 workers, all Ready
```
Each "node" is a Docker container pretending to be a server. Real clusters (EKS, AKS) work the same from `kubectl`'s point of view.

**7. Give the cluster your image.** kind can't see images on your Mac until you load them:
```bash
kind load docker-image portal:v1 --name lakeview
```

**8. Deploy.**
```bash
kubectl apply -f k8s/00-namespace.yaml
kubectl -n portal create secret generic portal-db --from-literal=password="$(openssl rand -hex 16)"
kubectl apply -f k8s/
kubectl -n portal get pods -o wide -w        # Ctrl+C when all are Running and READY 1/1
```
| File | What it creates |
| --- | --- |
| `00-namespace.yaml` | A namespace: a folder for everything belonging to the portal |
| `10-postgres.yaml` | Postgres as a **StatefulSet** with its own **PersistentVolumeClaim** (a disk) and a stable name |
| `20-app.yaml` | A **ConfigMap** (settings), a **Deployment** (3 replicas, probes, limits, non root), a **Service** (one stable address in front of the pods) |

The password lives only in the cluster's Secret, created by a command, never in Git. 📸 `get pods -o wide` showing pods spread across both workers.

**9. Reach it.**
```bash
kubectl -n portal port-forward service/portal 8080:80
```
In another terminal: `curl localhost:8080/db` returns `connected`.

**10. The 5 commands you'll use every day.**
```bash
kubectl -n portal get pods                       # what's running
kubectl -n portal describe pod <pod-name>        # details + Events at the bottom (first stop when debugging)
kubectl -n portal logs deploy/portal             # app output
kubectl -n portal get events --sort-by=.lastTimestamp
kubectl -n portal exec -it postgres-0 -- psql -U portal_admin -d portal -c "select now();"
```

**11. Self healing and scaling.**
```bash
kubectl -n portal delete pod <one portal pod>    # a replacement appears within seconds
kubectl -n portal scale deploy/portal --replicas=5
kubectl -n portal get pods
kubectl -n portal scale deploy/portal --replicas=3
```
*Why it matters:* the Deployment says "3 replicas," and Kubernetes keeps making reality match. Same idea as Terraform and drift, but continuous.

## Lab 3: Day 2 operations and troubleshooting (45 min)

**12. Zero downtime update.**
```bash
docker build --build-arg APP_VERSION=v2 -t portal:v2 app
kind load docker-image portal:v2 --name lakeview
kubectl -n portal set image deploy/portal portal=portal:v2
kubectl -n portal rollout status deploy/portal
curl localhost:8080/            # restart port-forward if needed; version is v2
```
With `maxUnavailable: 0`, Kubernetes starts a new pod, waits for its readiness probe, then removes an old one, so there are always 3 serving.

**13. Roll back.**
```bash
kubectl -n portal rollout history deploy/portal
kubectl -n portal rollout undo deploy/portal     # back to v1 in seconds
```
📸 the history and the undo.

**14. Troubleshooting drills.** Break it, find the cause with the 5 commands, fix it. Write what you saw in `docs/troubleshooting.md`; that file is interview prep.

| Break it | What you'll see | Find it with | Fix |
| --- | --- | --- | --- |
| `kubectl -n portal set image deploy/portal portal=portal:v9` | **ImagePullBackOff** (no such image) | `describe pod` → Events | `rollout undo` |
| `kubectl -n portal set env deploy/portal DB_HOST=wrong-host` then curl `/db` | Pods fine, `/db` says **unavailable** | `logs deploy/portal` shows "database check failed" | `set env deploy/portal DB_HOST-` (removes the override, so the ConfigMap value applies again) |
| `kubectl -n portal set resources deploy/portal --requests=memory=64Gi` | New pods stuck **Pending** | `describe pod`: "Insufficient memory" | `rollout undo` |
| `kubectl -n portal patch deploy portal --type=json -p='[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/nope"}]'` | New pod stuck at **Running 0/1**; the rollout never finishes | `describe pod`: readiness probe failed, status code 404 | `rollout undo` |
| `kubectl -n portal delete pod postgres-0` | Postgres comes back with the **same data** | `get pvc` (the disk never went away) | nothing to fix: that's the point of a StatefulSet |

The rollout never takes the site down in the first, third and fourth drills: old pods keep serving because new ones never pass readiness. That's the readiness probe plus `maxUnavailable: 0` doing their job. 📸 one drill's `describe` Events.

**15. Clean up.**
```bash
kind delete cluster --name lakeview
docker compose down -v
```

**16. Push.** `git add . && git commit -m "Docker and Kubernetes labs done" && git push`. The CI workflow builds the image, creates a real kind cluster in GitHub Actions, deploys everything and checks `/db` says connected. 📸 the green run.

## How this maps to AWS

| Here | On AWS |
| --- | --- |
| kind cluster | **EKS** (managed Kubernetes) |
| `kind load docker-image` | Push to **ECR** (aws-cicd-oidc) |
| Secret created by command | **Secrets Manager** with the External Secrets operator |
| StatefulSet Postgres | Usually **RDS** instead (aws-app-platform). Running databases yourself is a choice teams make carefully |
| Service + port-forward | Service + **AWS Load Balancer Controller** (an ALB) |

## Interview talking points

- **"Docker vs. Kubernetes?"** Docker packages and runs one container. Kubernetes runs many across many machines and keeps them in the state you declared.
- **"A pod is in CrashLoopBackOff. What do you do?"** `describe` for events, `logs --previous` for the crash, check config and secrets, then roll back if a deploy caused it.
- **"How do you deploy without downtime?"** Rolling update, readiness probes, `maxUnavailable: 0`, and `rollout undo` if it goes wrong.
- **"Deployment vs. StatefulSet?"** Deployments are for interchangeable pods. StatefulSets give each pod a stable name and its own disk, for things like databases.
