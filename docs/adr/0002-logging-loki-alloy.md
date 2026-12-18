# 0002. Central logging: Grafana Loki + Grafana Alloy

- Status: accepted (variant `logging_stack = loki-alloy`)
- Date: 2026-12

## Context

The app already writes one JSON line per request with a `request_id`. We need all
pod logs in one place, a way to follow one `request_id`, and a retention period.

## Decision

- **Loki** in single-binary mode with filesystem storage on the server
  (`k8s/platform/30-loki.yaml`). **Retention: 7 days (168 h)**, enforced by the
  compactor. This covers last week's incidents and fits the 30 GB root disk next
  to Prometheus (7 d / 4 GB).
- **Alloy** (`31-alloy.yaml`) discovers pods via the Kubernetes API and ships
  their stdout to Loki. It adds labels `namespace, pod, container, node, app, level`.
- `request_id` is **not** a label (high cardinality). It is parsed at query time:

  ```logql
  {namespace="dv-aidarkhan-doyanbay-1102", container="app"} | json | request_id="<id>"
  ```

  The app returns the id in the `x-request-id` response header, and a client may
  send its own. The Grafana dashboard has a `request_id` text box for this query.

## Alternatives

- Fluent Bit → CloudWatch Logs (the other variant). It is also implemented
  (`deploy/templates/platform/fluentbit/`) but costs money per GB and is outside Grafana.
- Elasticsearch/OpenSearch: too heavy for a 4 GB node.

## Consequences

Logs live on the server's disk. If the server is replaced, its log history is lost.
That is acceptable with 7-day retention. An S3 backend for Loki would be the next step.
