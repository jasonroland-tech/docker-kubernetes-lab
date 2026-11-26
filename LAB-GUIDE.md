# Lab guide: Docker and Kubernetes, hands on

**Scenario:** Lakeview's patient portal ships as a container. Developers run it locally with its database in one command, and the platform team runs it on Kubernetes with 3 replicas, health checks, a database with its own persistent disk, zero downtime updates and one command rollbacks. Then you break it in the ways it breaks in real life and fix it with `kubectl`.

**Six labs.** Labs 1 to 4 run free on your Mac (kind). Labs 5 and 6 run on **Amazon EKS** with a real domain and HTTPS, about $0.60 an hour while up.

📸 = screenshot for the README.

## Before you start

| Tool | Check | Install |
| --- | --- | --- |
| Docker Desktop | `docker version` | docker.com/products/docker-desktop (free for personal use). Open it once so the engine starts |
| kind 0.24+ | `kind version` | `brew install kind` |
| Helm (Lab 4+) | `helm version` | `brew install helm` |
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

**15. Keep the cluster if you're going on to Lab 4.** Otherwise clean up:
```bash
kind delete cluster --name lakeview
docker compose down -v
```

**16. Push.** `git add . && git commit -m "Docker and Kubernetes labs done" && git push`. The CI workflow builds the image, creates a real kind cluster in GitHub Actions, deploys everything and checks `/db` says connected. 📸 the green run.

## Lab 4: How teams actually run it (45 min, still free)

Real teams don't `kubectl apply` loose files. They package apps with **Helm**, let Kubernetes **scale on load**, protect apps during **node maintenance**, restrict **network traffic between pods**, and give people **least privilege** inside the cluster.

**17. Install Helm and the metrics server.**
```bash
brew install helm
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
helm install metrics-server metrics-server/metrics-server -n kube-system --set 'args={--kubelet-insecure-tls}'
kubectl top nodes        # works after about a minute
```
(`--kubelet-insecure-tls` is a kind only shortcut; EKS ships a properly configured metrics server.)

**18. Move the portal onto Helm.** Rebuild v1 (the app now has a `/report` endpoint for load testing), then replace the loose manifests with the chart:
```bash
docker build --build-arg APP_VERSION=v1 -t portal:v1 app && kind load docker-image portal:v1 --name lakeview
kubectl -n portal delete -f k8s/20-app.yaml         # Postgres stays
helm install portal charts/portal -n portal --wait
helm list -n portal
kubectl -n portal get deploy,hpa,pdb,networkpolicy
```
Read [`charts/portal/`](charts/portal): one set of templates, and per environment differences live in values files (`values.yaml` for kind, `values-eks.yaml` for EKS). That's how one chart deploys to dev, staging and production.

**19. Autoscaling under load.** Open a second terminal with `kubectl -n portal get hpa -w`, then generate load:
```bash
for i in 1 2 3; do
  kubectl -n portal run load-$i --image=busybox:1.36 --restart=Never -- /bin/sh -c \
    "while true; do wget -q -O- 'http://portal/report?rounds=200000' > /dev/null; done"
done
```
Within 1 to 3 minutes CPU passes 60% and the replicas climb from 3 toward 8. 📸 the HPA scaling. Stop it with `kubectl -n portal delete pod load-1 load-2 load-3` and watch it scale back down.

**20. Node maintenance without an outage.** Find a worker that is NOT running `postgres-0` (`kubectl -n portal get pods -o wide`), then:
```bash
kubectl drain <that-worker> --ignore-daemonsets --delete-emptydir-data
kubectl -n portal get pods -o wide        # portal pods moved; at least 2 stayed up the whole time
kubectl uncordon <that-worker>
```
The **PodDisruptionBudget** (`minAvailable: 2`) makes Kubernetes evict pods one at a time and wait for replacements. This is exactly what happens during an EKS node upgrade. 📸
*Why not the Postgres node?* Its disk is tied to that node, so its pod can't move. In AWS the disk is tied to an AZ instead, which is one reason teams use RDS for databases.

**21. Only the app may talk to the database.** The chart added a **NetworkPolicy**. Prove it:
```bash
kubectl -n portal run probe --rm -it --image=postgres:16-alpine --restart=Never -- pg_isready -h postgres -t 3
# "no response": a random pod is blocked
curl localhost:8080/db    # (port-forward running) still "connected": portal pods are allowed
```
📸 both. (Network policies need kind 0.24 or newer; `kind version` to check.)

**22. Least privilege inside the cluster.**
```bash
kubectl apply -f k8s/30-rbac-support.yaml
for action in "list pods" "get pods/log" "delete pods" "get secrets" "create pods/exec"; do
  echo "$action: $(kubectl auth can-i $action -n portal --as=ava --as-group=lakeview:support)"
done
kubectl -n portal get pods --as=ava --as-group=lakeview:support                     # works
kubectl -n portal delete pod postgres-0 --as=ava --as-group=lakeview:support         # Forbidden
```
`lakeview:support` stands in for an Okta group. On EKS (Lab 6) the same idea is wired to real Identity Center sign in. 📸 the can-i table.

**23. Upgrade and roll back with Helm.**
```bash
docker build --build-arg APP_VERSION=v2 -t portal:v2 app && kind load docker-image portal:v2 --name lakeview
helm upgrade portal charts/portal -n portal --set image.tag=v2 --wait
helm history portal -n portal
helm rollback portal 1 -n portal --wait
```

## Lab 5: Production style EKS (60 min)

**This is the real thing:** a 3 AZ EKS cluster with private nodes, HTTPS on your own domain, an AWS load balancer, an encrypted EBS backed database, and the database password coming from Secrets Manager. No keys anywhere.

**Cost while running:** about $0.60 an hour (control plane, 3 t3.large nodes, 3 NAT gateways, a load balancer). Run the teardown at the end.

**Before you start**
- [ ] [aws-landing-zone](https://github.com/jasonroland-tech/aws-landing-zone) done, `aws sso login --profile lakeview-dev && export AWS_PROFILE=lakeview-dev`, and the state bucket from aws-app-platform exists.
- [ ] **A domain in Route 53 in the dev account.** Route 53 > Registered domains > Register, something like `lakeview-lab.com` (about $15 a year; registration can take up to an hour, so do it a day early). Route 53 creates the hosted zone for you. Keep it unrelated to your business or employer.
- [ ] `brew install helm kubectl`, and Docker Desktop running.

**24. Build the cluster.** (About 20 minutes; read [`eks/terraform/`](eks/terraform) while it runs.)
```bash
cd eks/terraform
cp terraform.tfvars.example terraform.tfvars    # your IP and your domain
terraform init -backend-config="bucket=lakeview-tfstate-$(aws sts get-caller-identity --query Account --output text)"
terraform apply
eval "$(terraform output -raw update_kubeconfig)"
kubectl get nodes -L topology.kubernetes.io/zone     # 3 nodes, 3 different AZs
```
| Design choice | Why |
| --- | --- |
| Nodes in private subnets, NAT per AZ | No node is reachable from the internet; losing one AZ doesn't cut the others off |
| API endpoint open to your IP only | The cluster's front door isn't on the open internet |
| `authentication_mode = API` | Access entries in IAM, not the old `aws-auth` ConfigMap that teams used to break |
| Secrets encrypted with a KMS key you own | Kubernetes Secrets are encrypted at rest with Lakeview's key |
| Audit logs on | Every `kubectl` action is recorded in CloudWatch |
| **Pod Identity** for every controller | Each controller gets its own narrowly scoped IAM role; no keys, no node wide permissions |
📸 `kubectl get nodes` with zones.

**25. Install the platform controllers** (what a platform team installs once per cluster):
```bash
cd ../..
VPC=$(terraform -chdir=eks/terraform output -raw vpc_id)
ZONE=$(terraform -chdir=eks/terraform output -raw app_hostname | cut -d. -f2-)

kubectl apply -f eks/k8s/storageclass-gp3.yaml

helm repo add eks https://aws.github.io/eks-charts
helm repo add external-dns https://kubernetes-sigs.github.io/external-dns/
helm repo add external-secrets https://charts.external-secrets.io
helm repo update

helm install aws-load-balancer-controller eks/aws-load-balancer-controller -n kube-system \
  --set clusterName=lakeview-eks --set region=us-east-2 --set vpcId=$VPC \
  --set serviceAccount.name=aws-load-balancer-controller --wait

helm install external-dns external-dns/external-dns -n external-dns --create-namespace \
  --set provider.name=aws --set "domainFilters={$ZONE}" --set policy=sync \
  --set txtOwnerId=lakeview-eks --set serviceAccount.name=external-dns --wait

helm install external-secrets external-secrets/external-secrets -n external-secrets --create-namespace --wait
```
| Controller | Job | IAM role (Pod Identity) |
| --- | --- | --- |
| AWS Load Balancer Controller | Turns an Ingress into a real ALB | Only load balancer and security group actions |
| ExternalDNS | Creates the DNS record for the app | Change records in **your lab zone only** |
| External Secrets | Copies a secret from Secrets Manager into Kubernetes | Read **one** secret |
| EBS CSI driver (add on) | Creates encrypted EBS disks for databases | AWS's managed EBS policy |

**26. Put the password in Secrets Manager** (Terraform made the empty secret; the value never touches Terraform state):
```bash
aws secretsmanager put-secret-value --secret-id lakeview/portal/db \
  --secret-string "{\"password\":\"$(openssl rand -hex 16)\"}"
```

**27. Push the image to ECR.** Your Mac may be Apple Silicon while the nodes are x86, so build for their platform:
```bash
ECR=$(terraform -chdir=eks/terraform output -raw ecr_repository)
aws ecr get-login-password | docker login --username AWS --password-stdin ${ECR%%/*}
docker buildx build --platform linux/amd64 --build-arg APP_VERSION=v1 -t $ECR:v1 --push app
```

**28. Deploy.**
```bash
kubectl apply -f k8s/00-namespace.yaml
kubectl apply -f eks/k8s/external-secrets.yaml
kubectl -n portal get externalsecret portal-db       # STATUS SecretSynced
kubectl apply -f k8s/10-postgres.yaml
kubectl -n portal get pvc                            # Bound to an encrypted gp3 EBS volume

cat > my-eks-values.yaml <<EOV
image:
  repository: $ECR
ingress:
  host: $(terraform -chdir=eks/terraform output -raw app_hostname)
  annotations:
    alb.ingress.kubernetes.io/scheme: internet-facing
    alb.ingress.kubernetes.io/target-type: ip
    alb.ingress.kubernetes.io/healthcheck-path: /health
    alb.ingress.kubernetes.io/certificate-arn: $(terraform -chdir=eks/terraform output -raw certificate_arn)
    alb.ingress.kubernetes.io/listen-ports: '[{"HTTP": 80}, {"HTTPS": 443}]'
    alb.ingress.kubernetes.io/ssl-redirect: "443"
    alb.ingress.kubernetes.io/ssl-policy: ELBSecurityPolicy-TLS13-1-2-2021-06
    alb.ingress.kubernetes.io/inbound-cidrs: $(curl -s https://checkip.amazonaws.com)/32
EOV
helm install portal charts/portal -n portal -f charts/portal/values-eks.yaml -f my-eks-values.yaml --wait
kubectl -n portal get ingress -w        # ADDRESS appears in about 2 to 3 minutes
```
**29. Open it.** `https://portal-k8s.<your-domain>/` and `/db`. You'll see a valid certificate (padlock), version v1 and `"database": "connected"`. 📸 the browser with the padlock, the ALB in the EC2 console, and the DNS record in Route 53.

## Lab 6: Operate and secure EKS (45 min)

**30. Okta users in the cluster.** Find the read only Identity Center role and pass it to Terraform **without its path**:
```bash
aws iam list-roles --query "Roles[?contains(RoleName,'Lakeview-Dev-ReadOnly')].Arn" --output text
# arn:aws:iam::123456789012:role/aws-reserved/sso.amazonaws.com/us-east-2/AWSReservedSSO_Lakeview-Dev-ReadOnly_abc123
#   → use: arn:aws:iam::123456789012:role/AWSReservedSSO_Lakeview-Dev-ReadOnly_abc123
```
Add `readonly_role_arn = "..."` to `terraform.tfvars` and `terraform apply`. Then sign in as **Ava**:
```bash
aws configure sso --profile lakeview-dev-readonly          # Ava, Lakeview-Dev-ReadOnly
aws eks update-kubeconfig --name lakeview-eks --profile lakeview-dev-readonly --alias ava
kubectl --context ava -n portal get pods                   # works
kubectl --context ava -n portal delete pod postgres-0      # Forbidden
kubectl --context ava -n portal get secrets                # Forbidden
kubectl --context ava -n kube-system get pods              # Forbidden: scoped to the portal namespace
kubectl config use-context $(kubectl config get-contexts -o name | grep lakeview-eks | grep -v ava)
```
📸 the Forbidden responses. *Interview line:* "Cluster access comes from Okta groups through Identity Center and EKS access entries, scoped by namespace. Nobody has a kubeconfig with static credentials."

**31. Who did what.** CloudWatch > Logs Insights > `/aws/eks/lakeview-eks/cluster`:
```
fields @timestamp, user.username, verb, objectRef.resource, objectRef.name, responseStatus.code
| filter verb = "delete" and objectRef.namespace = "portal"
| sort @timestamp desc
```
Ava's denied delete shows up with code **403**. 📸

**32. Autoscale for real.** Run the load test from step 19 against the EKS cluster and watch `kubectl -n portal get hpa -w`. 📸

**33. A zero downtime release on EKS.** Build and push `v2`, `helm upgrade ... --set image.tag=v2`, and keep refreshing the HTTPS URL: no errors during the rollout. `helm rollback` if you want to show recovery.

**34. Tear down in the right order.** If you destroy Terraform first, the load balancer and DNS record that the controllers created are orphaned and block the VPC from deleting. Real teams hit this; you won't:
```bash
helm uninstall portal -n portal                # controller deletes the ALB; ExternalDNS deletes the record
kubectl delete -f k8s/10-postgres.yaml && kubectl -n portal delete pvc --all   # deletes the EBS volume
sleep 90
cd eks/terraform && terraform destroy
```
Keep the domain; the other projects can use it.

## kind vs. EKS, side by side

| On your Mac (Labs 1 to 4) | On EKS (Labs 5 and 6) |
| --- | --- |
| `kind load docker-image` | Push to **ECR** (immutable tags, scanned on push) |
| Secret created with kubectl | **Secrets Manager** synced by **External Secrets** with Pod Identity |
| Postgres disk on the node | Encrypted **gp3 EBS** volume through the EBS CSI driver (production would usually use RDS) |
| `port-forward` | **ALB** with HTTPS from **ACM**, DNS created by **ExternalDNS** |
| `--as-group=lakeview:support` | Real **Okta / Identity Center** sign in mapped by **EKS access entries** |
| Your laptop | 3 AZs, private nodes, audit logs, KMS encrypted secrets |

## Interview talking points

- **"Docker vs. Kubernetes?"** Docker packages and runs one container. Kubernetes runs many across many machines and keeps them in the state you declared.
- **"A pod is in CrashLoopBackOff. What do you do?"** `describe` for events, `logs --previous` for the crash, check config and secrets, then roll back if a deploy caused it.
- **"How do you deploy without downtime?"** Rolling update, readiness probes, `maxUnavailable: 0`, and `rollout undo` if it goes wrong.
- **"How do pods get AWS permissions?"** EKS Pod Identity: one IAM role per service account, short lived credentials, no keys and no node wide permissions.
- **"How do people get cluster access?"** Identity Center roles mapped with EKS access entries and access policies, scoped by namespace.
- **"Deployment vs. StatefulSet?"** Deployments are for interchangeable pods. StatefulSets give each pod a stable name and its own disk, for things like databases.
