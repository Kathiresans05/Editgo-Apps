package com.editgo.backend.model;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
@Entity
@Table(name = "orders")
public class Order {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, unique = true)
    private String orderNumber;

    @Column(nullable = false)
    private String categoryName;

    private Integer videoDurationSeconds;

    @Column(nullable = false)
    private Double totalPrice;

    private Integer estimatedDeliveryMinutes;

    @Column(columnDefinition = "TEXT")
    private String instructions;

    private String referenceUrl;

    private String mainVideoFilename;

    private String voiceInstructionUrl;
    private Integer voiceInstructionDurationSeconds;

    @Enumerated(EnumType.STRING)
    @Column(nullable = false)
    private OrderStatus status;

    private String customerName;
    private String customerEmail;

    private String assignedEditorName;
    private String assignedEditorAvatar;
    private String assignmentType;
    private String expiredEditorName;
    private String assignmentEndReason; // REJECTED, EXPIRED, or BROADCAST_EXPIRED
    @Column(columnDefinition = "TEXT")
    private String declinedEditors;
    private LocalDateTime assignedAt;
    private LocalDateTime assignmentExpiresAt;

    private String draftVideoUrl;
    private String finalVideoUrl;
    private Integer revisionCount;
    @Column(columnDefinition = "TEXT")
    private String revisionNotes;
    @Column(columnDefinition = "TEXT")
    private String deliveryNotes;
    private Integer rating;
    @Column(columnDefinition = "TEXT")
    private String reviewFeedback;

    private Integer editProgressPercent;

    private LocalDateTime acceptedAt;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;

    // Escrow & Wallet Protection fields
    private String paymentStatus; // PAID_HELD, RELEASED, REFUNDED, DISPUTED
    private Double platformFee;
    private Double editorNetAmount;
    private LocalDateTime draftSubmittedAt;
    private LocalDateTime autoApproveAt;
    private LocalDateTime escrowReleasedAt;
    @Column(columnDefinition = "TEXT")
    private String disputeReason;
    private LocalDateTime disputedAt;
    private String disputeResolution; // REFUNDED_TO_CLIENT or RELEASED_TO_EDITOR

    @PrePersist
    protected void onCreate() {
        createdAt = LocalDateTime.now();
        updatedAt = LocalDateTime.now();
        if (status == null) {
            status = OrderStatus.CREATED;
        }
        if (paymentStatus == null) {
            paymentStatus = "PAID_HELD";
        }
        if (editProgressPercent == null) {
            editProgressPercent = 0;
        }
    }

    @PreUpdate
    protected void onUpdate() {
        updatedAt = LocalDateTime.now();
    }
}
