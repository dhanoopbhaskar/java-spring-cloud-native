# ADR-0002: Unified OTel Collector vs. Promtail for Log Ingestion

## Status
Accepted

## Context
Shipping Spring Boot JSON logs (with MDC trace context) into Grafana Loki. The standard Loki ingestion path uses Promtail (or Alloy) as a DaemonSet to tail log files.

We evaluated two options:
1. **Promtail DaemonSet:** Tails container stdout/stderr files, scrapes and ships to Loki.
2. **OTel Collector with Loki exporter:** Receives structured JSON logs over OTLP directly from the application, exports to Loki.

## Decision
Route logs over OTLP directly to the OpenTelemetry Collector (using the `loki` exporter in the contrib distribution) instead of running a dedicated Promtail/Alloy DaemonSet.

## Consequences

### Positive
* **Unified Telemetry Transport:** Metrics, logs, and traces all flow through a single OTLP pipeline — one agent, one configuration, one set of authentication rules.
* **Reduced Cluster Footprint:** Eliminates Promtail DaemonSet, saving CPU/RAM per node in a local dev cluster.
* **Single Observability Pipeline:** Easier to extend (e.g., add log enrichment, filtering, or routing to a second backend) in one place.

### Negative / Trade-offs
* **OTel Collector Must Run Contrib Distribution:** The `loki` exporter is not in the core OTel Collector — requires the `otel/opentelemetry-collector-contrib` image.
* **Logs Must Be Structured JSON:** File-based Promtail can parse unstructured logs; OTLP requires structured input or an additional transform step.
