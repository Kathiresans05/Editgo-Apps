package com.editgo.backend.model;

public enum OrderStatus {
    CREATED,
    PAYMENT_PENDING,
    PAID,
    MATCHING,
    ASSIGNED,
    IN_PROGRESS,
    DRAFT_SUBMITTED,
    CUSTOMER_REVIEW,
    REVISION_REQUESTED,
    COMPLETED,
    CANCELLED
}
