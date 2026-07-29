package com.example.order;

public record OrderCreatedEvent(Long id, String productId, Integer quantity, String customerRef, String state) {

    public static OrderCreatedEvent from(Order order) {
        return new OrderCreatedEvent(order.getId(), order.getProductId(),
                order.getQuantity(), order.getCustomerRef(), order.getState());
    }
}
