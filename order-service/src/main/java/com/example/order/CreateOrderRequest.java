package com.example.order;

public record CreateOrderRequest(String productId, Integer quantity, String customerRef) {
}
