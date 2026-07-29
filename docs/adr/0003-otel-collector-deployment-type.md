# ADR-0003: Hybrid OTel Collector Deployment Type (Dev vs. Prod)

## Status
Accepted

## Context
Deploying the OpenTelemetry Collector in a local kind cluster. The collector can run as a DaemonSet (one per node) or a Deployment (a single instance).

We evaluated:
1. **DaemonSet:** One collector pod per Kubernetes node — scales horizontally, provides per-node metrics, avoids a single point of failure.
2. **Deployment:** A single collector pod with a Service — simpler, lower resource usage, sufficient for a single-node kind cluster.

## Decision
Use a single-pod **Deployment** with a ClusterIP Service in the local dev cluster. A DaemonSet would be the production choice for multi-node resilience and per-node observability.

## Consequences

### Positive
* **Minimal Resource Footprint:** One collector pod consumes ~200MB RAM total, leaving headroom for the microservices on a single-node kind cluster.
* **Identical OTLP Endpoint Interface:** Applications configure a single `OTEL_EXPORTER_OTLP_ENDPOINT` pointing to the collector Service — the same interface whether it's a Deployment or DaemonSet.
* **Simpler Debugging:** Single pod for logs; no need to find "which node's collector" processed a trace.

### Negative / Trade-offs
* **Single Point of Failure:** If the collector pod crashes, all telemetry is dropped until the pod restarts. Acceptable for local dev.
* **No Per-Node Telemetry:** Cannot distinguish telemetry by source node. Not relevant on a single-node cluster.
