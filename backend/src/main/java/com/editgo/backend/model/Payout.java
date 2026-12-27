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
@Table(name = "payouts")
public class Payout {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String editorName;

    @Column(nullable = false)
    private Double amount;

    @Column(nullable = false)
    private String upiId;

    @Column(nullable = false)
    private String status; // PROCESSING, SETTLED, FAILED

    private String transactionRef;

    private String bankReference;

    private LocalDateTime settledAt;
    private LocalDateTime createdAt;

    @PrePersist
    protected void onCreate() {
        createdAt = LocalDateTime.now();
        if (status == null) status = "SETTLED";
        if (transactionRef == null) {
            transactionRef = "TXN-" + System.currentTimeMillis();
        }
        if (bankReference == null) {
            bankReference = "HDFC-" + (100000 + (int)(Math.random() * 900000));
        }
        if (settledAt == null) {
            settledAt = LocalDateTime.now();
        }
    }
}
