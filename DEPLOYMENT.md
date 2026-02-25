# YellowPad On-Premises Deployment Guide

This guide is written for your IT team. It assumes familiarity with Kubernetes but no prior knowledge of YellowPad's internals.

---

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [Quick-Start Steps](#2-quick-start-steps)
3. [Verification](#3-verification)
4. [Architecture Overview](#4-architecture-overview)
5. [Common Issues](#5-common-issues)

---

## 1. Prerequisites

### Hardware

| Resource | Minimum | Recommended |
|----------|---------|-------------|
| CPU      | 2 cores | 4 cores     |
| RAM      | 4 GB    | 8 GB        |
| Disk     | 10 GB   | 20 GB       |

### Software

Install the following tools before beginning:

| Tool       | Required Version | Install                                  |
|------------|-----------------|------------------------------------------|
| Docker     | 20.10+          | https://docs.docker.com/get-docker/      |
| kind       | 0.14+           | `brew install kind` / https://kind.sigs.k8s.io |
| kubectl    | 1.27+           | `brew install kubectl`                   |
| make       | any             | pre-installed on macOS/Linux             |

> **Note:** `helm` and `kustomize` are not required — the Makefile handles everything with `kubectl apply -k`.

### Access Requirements

- Docker daemon running on the deployment host
- No existing `kind` cluster named `yellowpad` (run `kind get clusters` to check)
- Host ports **3000** free (web UI access)

---

## 2. Quick-Start Steps

### Step 1 — Clone the repository

```bash
git clone <repo-url> yellowpad
cd yellowpad
```

### Step 2 — Deploy everything in one command

```bash
make all
```

This single command:
1. Creates a local `kind` cluster named `yellowpad`
2. Builds the three application Docker images
3. Loads the images into the cluster (no registry needed)
4. Applies all Kubernetes manifests to the `yellowpad` namespace
5. Waits for each deployment to roll out

Expected duration: **3–8 minutes** depending on download speed (first run pulls PostgreSQL, Redis, and MinIO images).

### Step 3 — Open the web UI

Once `make all` completes successfully, open your browser at:

```
http://localhost:3000
```

The UI displays real-time service health status and a document upload form.

---

## 3. Verification

### Check pod status

All pods should show `Running` with containers ready:

```bash
kubectl get pods -n yellowpad
```

Expected output (all `1/1 Running`):

```
NAME                                  READY   STATUS    RESTARTS   AGE
api-gateway-xxxxxxxxx-xxxxx           1/1     Running   0          2m
document-processor-xxxxxxxxx-xxxxx    1/1     Running   0          2m
minio-xxxxxxxxx-xxxxx                 1/1     Running   0          3m
postgres-xxxxxxxxx-xxxxx              1/1     Running   0          3m
redis-xxxxxxxxx-xxxxx                 1/1     Running   0          3m
web-ui-xxxxxxxxx-xxxxx                1/1     Running   0          2m
```

### API health check

```bash
# Port-forward the API gateway
make port-forward-api &

# Check health (should return all-green within ~30s)
curl http://localhost:8000/healthz
```

Expected response:

```json
{"api":"ok","database":"ok","redis":"ok","minio":"ok"}
```

### End-to-end document upload

```bash
# Upload a document
curl -X POST http://localhost:8000/documents \
  -H "Content-Type: application/json" \
  -d '{"filename":"test.pdf","content":"hello world"}'
# Expected: {"id":1,"filename":"test.pdf","status":"pending"}

# Process the document
make port-forward-processor &
curl -X POST http://localhost:8001/process/1
# Expected: {"id":1,"status":"processed","content_hash":"..."}
```

### Teardown

To remove the cluster and all data:

```bash
make teardown
```

---

## 4. Architecture Overview

```
                        ┌─────────────────────────────────────────┐
                        │         yellowpad  namespace             │
                        │                                          │
  Browser               │  ┌──────────────────────────────────┐   │
  localhost:3000 ───────┼─►│  web-ui  (Nginx, NodePort 30080) │   │
                        │  └─────────────┬────────────────────┘   │
                        │                │  /api/* proxy           │
                        │  ┌─────────────▼────────────────────┐   │
                        │  │  api-gateway  (FastAPI :8000)     │   │
                        │  └──┬──────────┬──────────┬─────────┘   │
                        │     │          │          │              │
                        │  ┌──▼──┐  ┌───▼───┐  ┌──▼──────────┐  │
                        │  │  DB │  │ Redis │  │    MinIO    │  │
                        │  │ pg  │  │ :6379 │  │   :9000     │  │
                        │  └──▲──┘  └───────┘  └──────▲──────┘  │
                        │     │                        │          │
                        │  ┌──┴────────────────────────┴──────┐  │
                        │  │  document-processor (FastAPI:8001)│  │
                        │  └───────────────────────────────────┘  │
                        │                                          │
                        └─────────────────────────────────────────┘
```

### Component Summary

| Component          | Image                   | Role                                              |
|--------------------|-------------------------|---------------------------------------------------|
| web-ui             | yellowpad/web-ui:local  | Nginx — serves the UI, proxies `/api/*` calls     |
| api-gateway        | yellowpad/api-gateway:local | FastAPI — accepts uploads, stores metadata   |
| document-processor | yellowpad/document-processor:local | FastAPI — hashes content, updates DB |
| postgres           | pgvector/pgvector:pg16  | Document metadata and vector embeddings (1 Gi PVC)|
| redis              | redis:7-alpine          | Caching and session data                          |
| minio              | minio/minio:latest      | Object storage for document files (1 Gi PVC)      |

### Secrets and Config

- Credentials (DB password, MinIO keys) are stored in a Kubernetes `Secret` named `yellowpad-secrets`.
- Non-sensitive config (hostnames, ports, bucket name) is in a `ConfigMap` named `yellowpad-config`.
- Both are mounted as environment variables in the application pods.

### Persistent Storage

PostgreSQL and MinIO each have a `PersistentVolumeClaim` (1 Gi each). On `kind`, these are backed by the node's local filesystem. Data persists across pod restarts but is lost when the cluster is deleted with `make teardown`.

---

## 5. Common Issues

### Issue 1: Pods stuck in `Pending` or `CrashLoopBackOff` right after deploy

**Symptom:** `kubectl get pods -n yellowpad` shows application pods with `0/1 Running` or `CrashLoopBackOff`.

**Cause:** PostgreSQL or MinIO takes longer to initialise than the application expects. The apps retry on startup, but if the readiness probe fails too quickly they get restarted.

**Fix:**

```bash
# Check which pod is unhealthy
kubectl get pods -n yellowpad

# Inspect its logs
kubectl logs -n yellowpad deployment/api-gateway

# Wait ~60s and check again — it will self-heal once Postgres is ready
kubectl get pods -n yellowpad -w
```

---

### Issue 2: Images not found (`ErrImageNeverPull` or `ImagePullBackOff`)

**Symptom:** Application pods show `ErrImageNeverPull`.

**Cause:** The `imagePullPolicy: Never` setting means Kubernetes will only use pre-loaded images. If `make load` was skipped or failed, the images are not present in the cluster.

**Fix:**

```bash
# Re-build and re-load images into the cluster
make build
make load

# Restart the affected deployments
kubectl rollout restart deployment/api-gateway -n yellowpad
kubectl rollout restart deployment/document-processor -n yellowpad
kubectl rollout restart deployment/web-ui -n yellowpad
```

---

### Issue 3: `http://localhost:3000` is unreachable

**Symptom:** Browser returns a connection refused error after `make all` completes.

**Cause:** Either the kind cluster's port mapping was not created correctly, or port 3000 was already in use on your machine when the cluster was created.

**Fix — Option A:** Check if another process is using port 3000:

```bash
lsof -i :3000
# Kill the conflicting process, then recreate the cluster
make teardown
make all
```

**Fix — Option B:** Use port-forward as an alternative (works regardless of NodePort):

```bash
make port-forward
# Then open http://localhost:3000
```

---

### Issue 4: `make build` fails with `permission denied` on Docker buildx activity file

**Symptom:**

```
ERROR: open /Users/<you>/.docker/buildx/activity/desktop-linux: permission denied
make: *** [build] Error 1
```

**Cause:** Docker Desktop was launched with `sudo` at some point, causing it to create the `desktop-linux` activity file owned by `root` instead of your user.

**Fix:**

```bash
sudo chown $USER ~/.docker/buildx/activity/desktop-linux
```

Then re-run `make build`.
