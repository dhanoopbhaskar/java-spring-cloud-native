# Architecture & Implementation Plan: Cloud-Native Microservices with Event-Driven Observability

## 1. System Overview

This project implements an event-driven microservice architecture on local Kubernetes (`kind`) to demonstrate modern observability standards (**PLGT Stack**: Prometheus, Loki, Grafana, Tempo) integrated with **Apache Kafka** and **Spring Boot 3**.

### Core User Flow

1. Client submits POST `/api/v1/orders` to `Order Service`.
2. `Order Service` persists the order in H2 and produces an `OrderCreatedEvent` to Kafka topic `orders-v1`.
3. `Notification Service` consumes `OrderCreatedEvent` and logs receipt.
4. OpenTelemetry traces travel through HTTP headers into Kafka record headers, maintaining end-to-end distributed context.

---

## 2. Architecture Diagram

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

---

## 3. Tech Stack Matrix

| Component | Choice | Purpose / Detail |
| --- | --- | --- |
| **Runtime / Framework** | Java 21, Spring Boot 3.3+ | Virtual threads enabled, raw `spring-kafka` (no Cloud Stream). |
| **Messaging** | Apache Kafka (Strimzi Operator) | Cloud-native Kafka broker managed via K8s CRDs (KRaft mode). |
| **Persistence** | H2 (in-memory) | Demo-only storage for order state; no Postgres/external DB. |
| **Telemetry Transport** | OpenTelemetry Java Agent | Auto-instrumentation for HTTP, JDBC, Kafka messaging + manual `orderId` span attribute. |
| **Telemetry Gateway** | OpenTelemetry Collector (contrib) | Single Deployment ingesting OTLP; routes metrics/logs/traces. |
| **Metrics Storage** | Prometheus | Pull model via OTel Collector's `/metrics` endpoint (Prometheus exporter). |
| **Log Management** | Grafana Loki | OTLP ingestion via OTel Collector `loki` exporter (no Promtail). |
| **Distributed Tracing** | Grafana Tempo | OTLP ingestion directly from OTel Collector. |
| **Visualization** | Grafana | Unified portal with exemplar and derived-field linking. |
| **Container Platform** | Kubernetes (`kind`) | Single-node local cluster via Docker-in-Docker. |

---

## 4. Step-by-Step Implementation Strategy

### Step 1: Infrastructure Deployment (Helm)

Deploy core infrastructure components to Kubernetes namespaces using `helm repo add`:

| Namespace | Components | Method |
| --- | --- | --- |
| `kafka` | Strimzi Operator + single-replica Kafka CR | Helm (`strimzi/strimzi-kafka-operator`) |
| `monitoring` | Prometheus, Loki, Tempo, Grafana | Helm (`grafana/kube-prometheus-stack`, `grafana/loki`, `grafana/tempo`) |
| `monitoring` | OTel Collector (contrib) | Helm (`open-telemetry/opentelemetry-collector`) with `otlp` receivers and `prometheus`/`loki`/`otlp/tempo` exporters |

### Step 2: Spring Boot Microservices Setup

#### Project Structure (Monorepo)

```
java-spring-cloud-native/
├── order-service/             # REST controller, JPA entity, H2, Kafka producer
│   └── src/main/java/.../order/
│       ├── Order.java
│       ├── OrderController.java
│       └── OrderService.java
├── notification-service/      # Kafka consumer, logging
│   └── src/main/java/.../notification/
│       └── NotificationConsumer.java
├── k8s/
│   ├── base/                  # Kustomize base resources
│   │   ├── kustomization.yaml
│   │   ├── deployment.yaml
│   │   └── service.yaml
│   └── overlays/
│       └── dev/               # Dev overlay
│           └── kustomization.yaml
├── CONTEXT.md
├── Makefile                   # Single Makefile for cluster/create, infra/deploy, deploy, pf
└── docs/adr/                  # Architecture Decision Records
```

#### Key Maven Dependencies

* `org.springframework.boot:spring-boot-starter-web`
* `org.springframework.kafka:spring-kafka` (raw, not Cloud Stream)
* `org.springframework.boot:spring-boot-starter-actuator`
* `io.micrometer:micrometer-registry-prometheus`
* `net.logstash.logback:logstash-logback-encoder:7.4`
* `org.springframework.boot:spring-boot-starter-data-jpa` (H2)
* `com.h2database:h2` (runtime scope)

#### Logback Configuration (`src/main/resources/logback-spring.xml`)

```xml
<configuration>
    <appender name="CONSOLE" class="ch.qos.logback.core.ConsoleAppender">
        <encoder class="net.logstash.logback.encoder.LogstashEncoder">
            <fieldNames>
                <trace>[infra][trace_id]</trace>
                <span>[infra][span_id]</span>
            </fieldNames>
        </encoder>
    </appender>
    <root level="INFO">
        <appender-ref ref="CONSOLE" />
    </root>
</configuration>

```

#### Application Properties (`order-service/src/main/resources/application.yml`)

```yaml
spring:
  application:
    name: order-service
  kafka:
    bootstrap-servers: strimzi-kafka-bootstrap.kafka.svc.cluster.local:9092
  datasource:
    url: jdbc:h2:mem:orderdb
    driver-class-name: org.h2.Driver
  h2:
    console:
      enabled: true
management:
  endpoints:
    web:
      exposure:
        include: health,prometheus,info
  tracing:
    sampling:
      probability: 1.0

```

### Step 3: OpenTelemetry Auto-Instrumentation + Manual Span Enrichment

#### Dockerfile (Spring Boot Layered JAR)

```dockerfile
FROM eclipse-temurin:21-jre-alpine AS builder
WORKDIR /app
COPY target/*.jar app.jar
RUN java -Djarmode=layertools -jar app.jar extract

FROM eclipse-temurin:21-jre-alpine
WORKDIR /app
ADD https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/latest/download/opentelemetry-javaagent.jar opentelemetry-javaagent.jar
COPY --from=builder /app/dependencies/ ./
COPY --from=builder /app/spring-boot-loader/ ./
COPY --from=builder /app/snapshot-dependencies/ ./
COPY --from=builder /app/application/ ./

ENV OTEL_SERVICE_NAME=order-service
ENV OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector.monitoring.svc.cluster.local:4317
ENV OTEL_EXPORTER_OTLP_PROTOCOL=grpc

ENTRYPOINT ["java", "-javaagent:opentelemetry-javaagent.jar", "-jar", "app.jar"]

```

#### Manual Instrumentation

In `order-service`, enrich the incoming HTTP span with `orderId` after persisting the order:

```java
import io.opentelemetry.api.trace.Span;

Span.current().setAttribute("order.id", order.getId().toString());
```

This is the only manual instrumentation point. Everything else (Kafka producer/consumer, JDBC, HTTP client/server) is handled by the OTel Java Agent automatically.

### Step 4: Deployment Automation

#### Makefile

| Target | Description |
| --- | --- |
| `make cluster` | Create kind cluster |
| `make infra` | Helm install Strimzi, Prometheus, Loki, Tempo, Grafana, OTel Collector |
| `make build` | Build and load Docker images into kind (`docker build` + `kind load docker-image`) |
| `make deploy` | `kustomize build k8s/overlays/dev \| kubectl apply -f-` into `apps` namespace |
| `make pf` | Port-forwards for Grafana (3000), Kafka (optional) |
| `make all` | Full pipeline: cluster → infra → build → deploy |

### Step 5: Observability Correlation in Grafana

1. **Metrics → Traces:** In Grafana's Prometheus data source setup, configure Exemplars linked to Tempo using `trace_id`.
2. **Logs → Traces:** Configure Loki data source in Grafana with a **Derived Field**:
   * **Name:** `trace_id`
   * **Regex:** `"trace_id":"(\w+)"`
   * **Internal Link:** Target = Tempo data source, Query = `${__value.raw}`.

---

## 5. Verification Checkpoints

1. **Kafka Integration:** Post an order payload via HTTP. Confirm `OrderCreatedEvent` is consumed by `notification-service`.
2. **Distributed Trace Propagation:** Open Tempo in Grafana. Query the `trace_id` for an order POST request and verify a continuous trace spanning `order-service` -> `Kafka` -> `notification-service` with `order.id` attribute present on the HTTP span.
3. **Log & Metric Linking:** Navigate to a Loki log entry in Grafana containing `trace_id`, click the derived field link, and confirm it redirects straight to the Tempo waterfall view.
