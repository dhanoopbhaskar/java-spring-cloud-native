.PHONY: tools cluster infra build deploy pf pf-order pf-kafka all clean

CLUSTER_NAME ?= cloud-native
KAFKA_NS := kafka
MON_NS := monitoring
APPS_NS := apps

tools:
	scripts/install-tools.sh

cluster:
	kind create cluster --name $(CLUSTER_NAME)

infra:
	helm repo add prometheus-community https://prometheus-community.github.io/helm-charts || true
	helm repo add strimzi https://strimzi.io/charts/ || true
	helm repo add grafana https://grafana.github.io/helm-charts || true
	helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts || true
	helm repo update
	kubectl create ns $(KAFKA_NS) --dry-run=client -o yaml | kubectl apply -f-
	kubectl create ns $(MON_NS) --dry-run=client -o yaml | kubectl apply -f-
	kubectl create ns $(APPS_NS) --dry-run=client -o yaml | kubectl apply -f-
	helm upgrade --install strimzi strimzi/strimzi-kafka-operator -n $(KAFKA_NS)
	kubectl apply -f k8s/kafka-cr.yaml
	helm upgrade --install kube-prometheus-stack prometheus-community/kube-prometheus-stack -n $(MON_NS)
	helm upgrade --install loki grafana/loki-stack -n $(MON_NS) --set loki.storage.type=filesystem --set loki.persistence.enabled=false --set promtail.enabled=false
	kubectl patch configmap -n $(MON_NS) loki-loki-stack --type merge -p \
	  '{"data":{"loki-stack-datasource.yaml":"apiVersion: 1\ndatasources:\n- name: Loki\n  type: loki\n  access: proxy\n  url: \"http://loki:3100\"\n  version: 1\n  isDefault: false\n  jsonData: {}\n"}}'
	helm upgrade --install tempo grafana/tempo -n $(MON_NS)
	helm upgrade --install otel-collector open-telemetry/opentelemetry-collector -n $(MON_NS) -f k8s/otel-collector-values.yaml
	helm upgrade --install promtail grafana/promtail -n $(MON_NS) -f k8s/promtail-values.yaml

build:
	./gradlew bootJar
	docker build -t order-service:latest order-service/
	docker build -t notification-service:latest notification-service/
	kind load docker-image order-service:latest --name $(CLUSTER_NAME)
	kind load docker-image notification-service:latest --name $(CLUSTER_NAME)

deploy:
	kubectl kustomize k8s/overlays/dev | kubectl apply -f-

pf:
	kubectl port-forward -n $(MON_NS) svc/kube-prometheus-stack-grafana 3000:80

pf-order:
	kubectl port-forward -n $(APPS_NS) svc/order-service 8080:8080

pf-kafka:
	kubectl port-forward -n $(KAFKA_NS) svc/strimzi-kafka-bootstrap 9092:9092

all: cluster infra build deploy

clean:
	kind delete cluster --name $(CLUSTER_NAME)
