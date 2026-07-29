# Cloud-Native Microservices Experiment

A technology demonstration project exploring event-driven microservices on local Kubernetes with the PLGT observability stack.

## Language

**Order**:
A minimal domain object used to demonstrate event-driven messaging. Contains a product ID, quantity, and customer reference with a simple CREATED state.
*Avoid:* Purchase, transaction, invoice

**OrderCreatedEvent**:
An event published to Kafka topic `orders-v1` when an order is submitted, carrying the order payload and OpenTelemetry trace context in Kafka headers.

**Notification Service**:
A downstream Kafka consumer that subscribes to `OrderCreatedEvent` to demonstrate event-driven communication. Logs the received event as a processing signal.
*Avoid:* Email service, SMS service, push service
