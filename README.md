# Cloud-Native Microservices Experiment

An event-driven microservice architecture on local Kubernetes (`kind`) demonstrating the **PLGT observability stack** (Prometheus, Loki, Grafana, Tempo) integrated with **Apache Kafka** and **Spring Boot 3**.

## Architecture

```
+-----------------------------------------------------------------------------------+
|                               LOCAL KUBERNETES (kind)                             |
|                                                                                   |
|  +--------------------+   Kafka Header    +----------------------+                |
|  |   Order Service    | ----------------> | Notification Service |                |
|  |  (Spring Boot 3)   |  (Trace Context)  |   (Spring Boot 3)    |                |
|  +--------------------+                   +----------------------+                |
|            |                                         |                            |
|            +-------------------+---------------------+                            |
|                                | OTLP (Traces, Metrics, Logs)                     |
|                                v                                                  |
|                   +-------------------------+                                     |
|                   |  OTel Collector Agent   |                                     |
|                   +-------------------------+                                     |
|                        /           |        \                                     |
|               Metrics /      Logs /          \ Traces                             |
|                      v           v            v                                   |
|                +------------+  +-------+  +------------+                          |
|                | Prometheus |  | Loki  |  |   Tempo    |                          |
|                +------------+  +-------+  +------------+                          |
|                      \           |           /                                    |
|                       v          v          v                                     |
|                     +--------------------------+                                  |
|                     |         Grafana          |                                  |
|                     +--------------------------+                                  |
+-----------------------------------------------------------------------------------+
```

### Core Flow

1. Client submits `POST /api/v1/orders` to `order-service`
2. `order-service` persists the order in H2 and produces an `OrderCreatedEvent` to Kafka topic `orders-v1`
3. `notification-service` consumes `OrderCreatedEvent` and logs receipt
4. OpenTelemetry traces propagate through HTTP headers into Kafka record headers, maintaining end-to-end distributed context
5. All telemetry (traces, metrics, logs) flows via OTLP to the OpenTelemetry Collector, which fans out to Tempo, Prometheus, and Loki
6. Grafana provides unified visualization with exemplar and derived-field linking for trace correlation

## Tech Stack

| Component | Choice | Purpose |
| --- | --- | --- |
| **Runtime** | Java 21, Spring Boot 3.3 | Virtual threads enabled, raw `spring-kafka` |
| **Messaging** | Apache Kafka (Strimzi Operator) | KRaft mode, managed via K8s CRDs |
| **Persistence** | H2 (in-memory) | Demo-only storage for order state |
| **Telemetry Transport** | OpenTelemetry Java Agent | Auto-instrumentation for HTTP, JDBC, Kafka |
| **Telemetry Gateway** | OpenTelemetry Collector (contrib) | Single Deployment ingesting OTLP |
| **Metrics Storage** | Prometheus | Pull model via OTel Collector `/metrics` endpoint |
| **Log Management** | Grafana Loki | OTLP ingestion via OTel Collector `loki` exporter |
| **Distributed Tracing** | Grafana Tempo | OTLP ingestion directly from OTel Collector |
| **Visualization** | Grafana | Unified dashboard with exemplar/derived-field linking |
| **Container Platform** | Kubernetes (`kind`) | Single-node local cluster via Docker-in-Docker |
| **Build Tool** | Gradle 8.10 | Kotlin DSL, multi-module monorepo |

## Prerequisites

- Docker (user must be in the `docker` group, or use `sg docker -c "<command>"`)
- `kind` (Kubernetes in Docker)
- `kubectl`
- `helm`
- Java 21 (for local development)
- `make`

## Quick Start

```bash
# 1. Create the kind cluster
make cluster

# 2. Deploy all infrastructure (Kafka, Prometheus, Loki, Tempo, Grafana, OTel Collector)
make infra

# 3. Build services and load Docker images into kind
make build

# 4. Deploy microservices to the apps namespace
make deploy

# 5. Verify everything is running
kubectl get pods -A

# 6. Port-forward services (run each in a separate terminal)
make pf           # Grafana   → http://localhost:3000
make pf-order     # Order API → http://localhost:8080
make pf-kafka     # Kafka     → localhost:9092 (debug)

# Full pipeline (steps 1-4):
make all
```

## Project Structure

```
├── order-service/               # REST controller, JPA entity, H2, Kafka producer
│   ├── src/main/java/com/example/order/
│   │   ├── OrderApplication.java
│   │   ├── Order.java                 # JPA entity
│   │   ├── OrderRepository.java
│   │   ├── OrderService.java          # Business logic + Kafka producer
│   │   ├── OrderController.java       # POST /api/v1/orders
│   │   ├── OrderCreatedEvent.java     # Kafka event record
│   │   └── CreateOrderRequest.java    # Request DTO
│   ├── src/main/resources/
│   │   ├── application.yml
│   │   └── logback-spring.xml
│   ├── Dockerfile
│   └── build.gradle.kts
├── notification-service/        # Kafka consumer, logging
│   ├── src/main/java/com/example/notification/
│   │   ├── NotificationApplication.java
│   │   └── NotificationConsumer.java  # Kafka @KafkaListener
│   ├── src/main/resources/
│   │   ├── application.yml
│   │   └── logback-spring.xml
│   ├── Dockerfile
│   └── build.gradle.kts
├── k8s/
│   ├── base/                     # Kustomize base resources
│   │   ├── kustomization.yaml
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   └── overlays/dev/             # Dev overlay
│       └── kustomization.yaml
├── docs/adr/                     # Architecture Decision Records
├── Makefile
├── build.gradle.kts
├── settings.gradle.kts
└── CONTEXT.md
```

## Detailed Setup

### 1. Cluster & Infrastructure

```bash
# Create kind cluster
kind create cluster --name cloud-native

# Create namespaces
kubectl create ns kafka
kubectl create ns monitoring
kubectl create ns apps

# Deploy Strimzi Kafka Operator
helm repo add strimzi https://strimzi.io/charts/
helm upgrade --install strimzi strimzi/strimzi-kafka-operator -n kafka

# Deploy Kafka instance (KRaft mode)
# (Create a Kafka CR: kubectl apply -f kafka-cr.yaml)

# Deploy PLGT stack + OTel Collector
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update
helm upgrade --install kube-prometheus-stack prometheus-community/kube-prometheus-stack -n monitoring
helm upgrade --install loki grafana/loki-stack -n monitoring \
  --set loki.storage.type=filesystem \
  --set loki.persistence.enabled=false \
  --set promtail.enabled=false
helm upgrade --install tempo grafana/tempo -n monitoring
helm upgrade --install otel-collector open-telemetry/opentelemetry-collector -n monitoring \
  -f k8s/otel-collector-values.yaml
```

### 2. Build & Deploy Microservices

```bash
# Build JARs
./gradlew bootJar

# Build Docker images
docker build -t order-service:latest order-service/
docker build -t notification-service:latest notification-service/

# Load images into kind
kind load docker-image order-service:latest --name cloud-native
kind load docker-image notification-service:latest --name cloud-native

# Deploy to apps namespace
kubectl kustomize k8s/overlays/dev | kubectl apply -f-
```

### 3. Verify the Deployment

```bash
# Check all pods are running across all namespaces
kubectl get pods -A

# Check services in the apps namespace
kubectl get pods -n apps
kubectl get svc -n apps

# Check Kafka cluster status
kubectl get kafka -n kafka

# Get Grafana admin password
kubectl get secret -n monitoring kube-prometheus-stack-grafana \
  -o jsonpath="{.data.admin-password}" | base64 -d ; echo

# View service logs
kubectl logs -n apps -l app=order-service --tail=20
kubectl logs -n apps -l app=notification-service --tail=20
```

Expected output — all pods show `1/1` (or `2/2`, `3/3`) with `Running` status. Service logs should show the application starting up successfully.

### 4. Port-Forwarding

```bash
# Grafana dashboard
kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3000:80

# Order service API (separate terminal)
kubectl port-forward -n apps svc/order-service 8080:8080

# Kafka bootstrap (debugging)
kubectl port-forward -n kafka svc/strimzi-kafka-bootstrap 9092:9092
```

## Troubleshooting

### Grafana CrashLoopBackOff — "Only one datasource per organization can be marked as default"

The `kube-prometheus-stack` and `loki-stack` charts both provision a Grafana datasource marked as the default, which conflicts. Fix by removing the `isDefault: true` flag from the Loki datasource:

```bash
kubectl patch configmap -n monitoring loki-loki-stack -p \
  '{"data":{"loki-stack-datasource.yaml":"apiVersion: 1\ndatasources:\n- name: Loki\n  type: loki\n  access: proxy\n  url: \"http://loki:3100\"\n  version: 1\n  isDefault: false\n  jsonData: {}\n"}}'

# Restart Grafana to pick up the change
kubectl delete pod -n monitoring -l app.kubernetes.io/name=grafana
```

### Pods stuck in `Pending` or `CrashLoopBackOff`

```bash
# Describe the pod for detailed error messages
kubectl describe pod -n apps <pod-name>

# Check container logs
kubectl logs -n apps -l app=order-service

# Verify resource limits aren't being exceeded
kubectl top pods -A
```

### Kafka not available

```bash
# Check Strimzi operator is running
kubectl get pods -n kafka

# Check the Kafka CR status
kubectl get kafka -n kafka -o yaml

# View operator logs
kubectl logs -n kafka -l app.kubernetes.io/name=strimzi-cluster-operator --tail=50
```

## API Usage

```bash
# Submit an order
curl -X POST http://localhost:8080/api/v1/orders \
  -H "Content-Type: application/json" \
  -d '{"productId":"PROD-001","quantity":2,"customerRef":"CUST-001"}'

# Response (201 Created)
{
  "id": 1,
  "productId": "PROD-001",
  "quantity": 2,
  "customerRef": "CUST-001",
  "state": "CREATED",
  "createdAt": "2024-01-01T00:00:00Z"
}
```

## Observability

### Grafana Correlation Setup

1. **Metrics → Traces (Exemplars):** In the Prometheus data source, configure Exemplars linked to Tempo using `trace_id`
2. **Logs → Traces (Derived Fields):** Configure the Loki data source with a derived field:
   - **Name:** `trace_id`
   - **Regex:** `"trace_id":"(\w+)"`
   - **Internal Link:** Target = Tempo data source, Query = `${__value.raw}``

### Manual Instrumentation

The only manual instrumentation point is in `order-service/src/main/java/com/example/order/OrderService.java`:

```java
Span.current().setAttribute("order.id", saved.getId().toString());
```

Everything else (Kafka producer/consumer, JDBC, HTTP client/server) is auto-instrumented by the OpenTelemetry Java Agent.

## Configuration Reference

### Key Make Targets

| Target | Description |
| --- | --- |
| `make cluster` | Create kind cluster |
| `make infra` | Helm install Strimzi, kube-prometheus-stack, Loki, Tempo, OTel Collector |
| `make build` | Build JARs, Docker images, load into kind |
| `make deploy` | `kustomize build k8s/overlays/dev \| kubectl apply -f-` |
| `make pf` | Port-forward Grafana (localhost:3000) |
| `make pf-order` | Port-forward order-service API (localhost:8080) |
| `make pf-kafka` | Port-forward Kafka bootstrap (localhost:9092) |
| `make all` | Full pipeline: cluster → infra → build → deploy |
| `make clean` | Delete kind cluster |

### OTel Agent Configuration

Configured via environment variables in Dockerfiles:

| Variable | Value |
| --- | --- |
| `OTEL_SERVICE_NAME` | `order-service` / `notification-service` |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | `http://otel-collector.monitoring.svc.cluster.local:4317` |
| `OTEL_EXPORTER_OTLP_PROTOCOL` | `grpc` |

## Architecture Decision Records

| ADR | Title |
| --- | --- |
| [ADR-0001](docs/adr/0001-strimzi-operator.md) | Use Strimzi Operator for Kafka Management on Kubernetes |
| [ADR-0002](docs/adr/0002-otel-log-ingestion.md) | Unified OTel Collector vs. Promtail for Log Ingestion |
| [ADR-0003](docs/adr/0003-otel-collector-deployment-type.md) | Hybrid OTel Collector Deployment Type (Dev vs. Prod) |
| [ADR-0004](docs/adr/0004-prometheus-pull-model.md) | Pull Model for Prometheus Metrics via OTel Collector Exporter |

## Manual Testing

### 1. Create an order

```bash
# Port-forward the order-service (or: make pf-order)
kubectl port-forward -n apps svc/order-service 8080:8080

# In another terminal, submit an order
curl -X POST http://localhost:8080/api/v1/orders \
  -H "Content-Type: application/json" \
  -d '{"productId":"prod-1","quantity":2,"customerRef":"cust-001"}'
```

Expected response (201 Created):
```json
{"id":1,"productId":"prod-1","quantity":2,"customerRef":"cust-001","state":"CREATED"}
```

### 2. Verify Kafka event delivery

```bash
# Check notification-service consumer picked up the event
kubectl logs -n apps -l app=notification-service --tail=20 | grep Received
```

Expected output:
```
Received OrderCreatedEvent: {"id":1,"productId":"prod-1","quantity":2,"customerRef":"cust-001","state":"CREATED"}
```

### 3. Check service health

```bash
curl http://localhost:8080/actuator/health
```

Expected: `{"status":"UP","groups":["liveness","readiness"]}`

### 4. View all running pods

```bash
kubectl get pods -n apps
kubectl get pods -n kafka
kubectl get pods -n monitoring
```

### 5. Grafana dashboard

```bash
kubectl port-forward -n monitoring svc/kube-prometheus-stack-grafana 3000:80
```

Open http://localhost:3000 (admin password from `kubectl get secret -n monitoring kube-prometheus-stack-grafana -o jsonpath="{.data.admin-password}" | base64 -d`)

## Verification

1. **Kafka Integration:** Post an order via HTTP and verify `notification-service` logs show `Received OrderCreatedEvent`
2. **Distributed Trace:** In Grafana Tempo, find the trace for the order POST and verify spans for `order-service` → `Kafka` → `notification-service` with `order.id` attribute
3. **Log–Trace Linking:** Find a Loki log entry containing `trace_id`, click the derived field link, and confirm it opens the Tempo waterfall view
