# AccuKnox QA Trainee Practical Assessment

This repository contains the implementation for both parts of the AccuKnox QA Trainee Practical Assessment:

1. **Problem Statement 1:** Containerizing the [Wisecow](https://github.com/nyrahul/wisecow) application, deploying it to Kubernetes with TLS via Ingress, and automating image builds + deployment with GitHub Actions.
2. **Problem Statement 2:** Two automation scripts written in Bash and Python:
   - System Health Monitoring Script (`scripts/system_health_monitor.sh`)
   - Application Health Checker (`scripts/app_health_checker.py`)

---

## Repository Layout

```text
.
├── .github/workflows/ci-cd.yml       # Build, push to GHCR, and optional K8s deploy
├── k8s/
│   ├── deployment.yaml               # Wisecow Deployment (2 replicas, TCP probes)
│   ├── service.yaml                  # ClusterIP Service exposing port 4499
│   ├── ingress.yaml                  # NGINX Ingress enforcing HTTPS/TLS
│   └── generate-tls-secret.sh        # Helper to generate self-signed TLS secret
├── scripts/
│   ├── system_health_monitor.sh      # Linux CPU/Memory/Disk/Process monitor (Bash)
│   ├── app_health_checker.py         # HTTP status uptime checker (Python)
│   └── test_app_health_checker.py    # Unit tests for app_health_checker.py
├── Dockerfile                        # Container image definition for Wisecow
├── .dockerignore
├── .gitattributes
├── .gitignore
└── wisecow.sh                        # Wisecow application entrypoint
```

---

## Problem Statement 1: Wisecow Containerization, Kubernetes, TLS & CI/CD

### 1. Dockerization
`Dockerfile` builds on `ubuntu:22.04` with `cowsay`, `fortune-mod`, and `netcat-openbsd`.

A few practical adjustments made so it runs cleanly in containers and behind Kubernetes Ingress:
- Added `/usr/games` to `PATH` because Ubuntu installs `cowsay` and `fortune` there.
- Created a non-root `wisecow` user owning `/app`, since `wisecow.sh` creates a named pipe (`response`) in its working directory.
- Updated `wisecow.sh` to include `Content-Type: text/html; charset=utf-8` and the blank separator line before the body so reverse proxies like NGINX Ingress do not reject the response.

Build and run locally:
```bash
docker build -t wisecow:local .
docker run --rm -p 4499:4499 wisecow:local
```

Verify locally:
```bash
curl -i http://localhost:4499
```

### 2. Kubernetes Deployment & Service
Manifests in `k8s/`:
- `k8s/deployment.yaml`: Runs 2 replicas of Wisecow on port `4499` with CPU/memory limits and `tcpSocket` readiness/liveness probes.
- `k8s/service.yaml`: Exposes the pods internally as `wisecow-service` on port `4499`.

### 3. TLS Communication (Ingress)
`k8s/ingress.yaml` terminates TLS at the NGINX Ingress controller (`secretName: wisecow-tls`) and redirects plain HTTP requests to HTTPS.

To generate a self-signed TLS secret for local clusters (Minikube, kind, or Docker Desktop):
```bash
chmod +x k8s/generate-tls-secret.sh
./k8s/generate-tls-secret.sh wisecow.local wisecow-tls default

kubectl apply -f k8s/deployment.yaml
kubectl apply -f k8s/service.yaml
kubectl apply -f k8s/ingress.yaml
```

Test TLS once Ingress is ready (replace `127.0.0.1` with `minikube ip` if using Minikube):
```bash
curl -k --resolve wisecow.local:443:127.0.0.1 https://wisecow.local
```

### 4. CI/CD Pipeline (GitHub Actions)
`.github/workflows/ci-cd.yml` runs on every push or pull request to `main`:
- **Build & Push (`build-and-push`):** Uses Docker Buildx and logs into `ghcr.io` with `GITHUB_TOKEN` (no extra Docker Hub credentials needed) to publish `:sha-<commit>` and `:latest`.
- **Continuous Deployment (`deploy`):** Runs after `build-and-push` on `main`. If a base64-encoded kubeconfig is stored in the `KUBE_CONFIG` repository secret, it applies `k8s/*.yaml`, updates the deployment image tag, and waits for `kubectl rollout status`. If `KUBE_CONFIG` is not set yet, it logs a notice and exits cleanly without failing the workflow.

---

## Problem Statement 2: Monitoring Scripts

### Objective 1: System Health Monitoring (`scripts/system_health_monitor.sh`)
Monitors Linux CPU usage (from `/proc/stat`), memory usage (`/proc/meminfo`), disk usage (`df -P`), and total running processes (`ps`). When any metric exceeds its threshold (default `80%` for CPU/memory/disk, `300` for processes), it logs an `ALERT` to `stderr` and `./logs/system_health.log`, prints the top 5 CPU-consuming processes, and exits with status `1`.

```bash
chmod +x scripts/system_health_monitor.sh
./scripts/system_health_monitor.sh --cpu 80 --mem 80 --disk 80 --procs 300
```

### Objective 4: Application Health Checker (`scripts/app_health_checker.py`)
Checks one or more HTTP/HTTPS endpoints and reports whether each application is `UP` (`200–399`) or `DOWN` (`400+`, timeout, or connection failure), along with response latency in milliseconds. Writes logs to `./logs/app_health.log` and supports `--json` and `--insecure` (for self-signed TLS endpoints).

```bash
# Check local or Ingress TLS endpoint
python3 scripts/app_health_checker.py --url http://localhost:4499
python3 scripts/app_health_checker.py --url https://wisecow.local --insecure --json
```

Run unit tests:
```bash
python3 -m unittest discover -s scripts -p "test_*.py" -v
```
