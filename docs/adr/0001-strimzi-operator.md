# ADR-0001: Use Strimzi Operator for Kafka Management on Kubernetes

## Status
Accepted

## Context
We need an event streaming message broker (Apache Kafka) to handle asynchronous communication between microservices (`order-service` and `notification-service`) in a local Kubernetes environment (`kind`). 

We evaluated two main options:
1. **Standalone Helm Chart (e.g., Bitnami):** Runs Kafka as a static `StatefulSet` managed via Helm values.
2. **Kubernetes Operator (Strimzi):** Runs a dedicated controller that manages Kafka instances and topics declaratively via Custom Resource Definitions (CRDs).

## Decision
We will use the **Strimzi Kafka Operator** running in KRaft mode with a single-replica `Kafka` Custom Resource.

## Consequences

### Positive
* **Declarative Topic Management:** Topics can be created, updated, and managed as version-controlled K8s manifests (`kind: KafkaTopic`).
* **Cloud-Native Realism:** Mirrors enterprise production K8s architectures where operators handle messaging lifecycles.
* **OpenTelemetry Ready:** Native support for exporting Kafka broker metrics and trace context headers.

### Negative / Trade-offs
* **Initial Complexity:** Requires deploying the `strimzi-cluster-operator` pod first before Kafka brokers can start.
* **Resource Overhead:** The operator pod consumes additional RAM/CPU alongside the broker itself.

## Compliance / Verification
Verify that `kubectl get kafka -n kafka` returns `Ready` status and `kubectl apply -f topic.yaml` successfully provisions a Kafka topic without accessing the pod shell.
