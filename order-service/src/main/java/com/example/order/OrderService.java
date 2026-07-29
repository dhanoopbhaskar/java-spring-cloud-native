package com.example.order;

import com.fasterxml.jackson.databind.ObjectMapper;
import io.opentelemetry.api.trace.Span;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.kafka.core.KafkaTemplate;
import org.springframework.stereotype.Service;

@Service
public class OrderService {

    private static final Logger log = LoggerFactory.getLogger(OrderService.class);
    private static final String TOPIC = "orders-v1";

    private final OrderRepository repository;
    private final KafkaTemplate<String, String> kafkaTemplate;
    private final ObjectMapper objectMapper;

    public OrderService(OrderRepository repository, KafkaTemplate<String, String> kafkaTemplate, ObjectMapper objectMapper) {
        this.repository = repository;
        this.kafkaTemplate = kafkaTemplate;
        this.objectMapper = objectMapper;
    }

    public Order create(Order order) {
        Order saved = repository.save(order);

        Span.current().setAttribute("order.id", saved.getId().toString());

        OrderCreatedEvent event = OrderCreatedEvent.from(saved);
        try {
            String payload = objectMapper.writeValueAsString(event);
            kafkaTemplate.send(TOPIC, saved.getId().toString(), payload);
            log.info("OrderCreatedEvent published for orderId={}", saved.getId());
        } catch (Exception e) {
            log.error("Failed to publish OrderCreatedEvent for orderId={}", saved.getId(), e);
        }

        return saved;
    }
}
