CLUSTER_NAME := yellowpad
NAMESPACE    := yellowpad

.PHONY: all cluster-create build load deploy verify port-forward port-forward-api teardown help

## Stand up the full stack from scratch
all: cluster-create build load deploy
	@echo ""
	@echo "YellowPad is deployed. Run 'make verify' to check pod status."
	@echo "Access the web UI at http://localhost:3000"

## Create a local kind cluster with host port 3000 mapped to NodePort 30080
cluster-create:
	kind create cluster --config kind-config.yaml --name $(CLUSTER_NAME)

## Build all three application Docker images
build:
	docker build -t yellowpad/api-gateway:local       ./src/api-gateway
	docker build -t yellowpad/document-processor:local ./src/document-processor
	docker build -t yellowpad/web-ui:local             ./src/web-ui

## Load built images into the kind cluster (avoids hitting a registry)
load:
	kind load docker-image yellowpad/api-gateway:local       --name $(CLUSTER_NAME)
	kind load docker-image yellowpad/document-processor:local --name $(CLUSTER_NAME)
	kind load docker-image yellowpad/web-ui:local             --name $(CLUSTER_NAME)

## Apply all Kustomize manifests to the cluster
deploy:
	kubectl apply -k k8s/
	@echo ""
	@echo "Waiting for infrastructure pods to become ready (up to 120s)..."
	kubectl rollout status statefulset/postgres          -n $(NAMESPACE) --timeout=120s
	kubectl rollout status deployment/redis             -n $(NAMESPACE) --timeout=60s
	kubectl rollout status deployment/minio             -n $(NAMESPACE) --timeout=60s
	@echo ""
	@echo "Waiting for application pods to become ready (up to 120s)..."
	kubectl rollout status deployment/api-gateway       -n $(NAMESPACE) --timeout=120s
	kubectl rollout status deployment/document-processor -n $(NAMESPACE) --timeout=120s
	kubectl rollout status deployment/web-ui            -n $(NAMESPACE) --timeout=60s

## Show pod status in the yellowpad namespace
verify:
	kubectl get pods -n $(NAMESPACE)

## Port-forward the web-ui to localhost:3000 (alternative to NodePort)
port-forward:
	kubectl port-forward -n $(NAMESPACE) svc/web-ui 3000:80

## Port-forward the api-gateway to localhost:8000 (for direct API testing)
port-forward-api:
	kubectl port-forward -n $(NAMESPACE) svc/api-gateway 8000:8000

## Port-forward the document-processor to localhost:8001 (for direct testing)
port-forward-processor:
	kubectl port-forward -n $(NAMESPACE) svc/document-processor 8001:8001

## Delete the kind cluster and all its data
teardown:
	kind delete cluster --name $(CLUSTER_NAME)

help:
	@echo "Targets:"
	@echo "  all                  Create cluster, build images, load, deploy"
	@echo "  cluster-create       Create the kind cluster"
	@echo "  build                Build all Docker images"
	@echo "  load                 Load images into kind"
	@echo "  deploy               Apply Kustomize manifests"
	@echo "  verify               Show pod status"
	@echo "  port-forward         Forward web-ui to localhost:3000"
	@echo "  port-forward-api     Forward api-gateway to localhost:8000"
	@echo "  port-forward-processor  Forward document-processor to localhost:8001"
	@echo "  teardown             Delete the kind cluster"
