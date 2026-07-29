# ADR-0004: Pull Model for Prometheus Metrics via OTel Collector Exporter

## Status
Accepted

## Context
Exposing application metrics collected by the OpenTelemetry Collector to Prometheus for scraping and exemplar-based trace correlation.

We evaluated two approaches:
1. **Pull Model:** OTel Collector's `prometheus` exporter exposes an HTTP `/metrics` endpoint for Prometheus to scrape directly.
2. **Push Model (Remote Write):** OTel Collector uses `prometheusremotewrite` exporter to push metrics to Prometheus's remote-write API.

## Decision
Use the **Pull model** — OTel Collector exposes a `/metrics` endpoint (typically on port 8889) for Prometheus to scrape natively.

## Consequences

### Positive
* **Native Prometheus Service Discovery:** Prometheus discovers the collector endpoint via standard annotations and service scraping — no special remote-write receiver configuration required.
* **Seamless Exemplar Support:** Trace exemplars (linking metrics to traces via `trace_id`) work naturally with pull-based scraping; remote write requires additional configuration flags for exemplar storage.
* **Operator & Helm Chart Compatibility:** Both the kube-prometheus-stack and Prometheus Operator prefer the pull model.

### Negative / Trade-offs
* **Scrape Configuration Needed:** Prometheus must be configured to discover and scrape the collector's metrics endpoint — an extra config step compared to push.
* **No Built-in Reliability:** If Prometheus is down during a scrape interval, metrics in that window are lost (same with push, but push can buffer).
