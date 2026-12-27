package com.editgo.backend.model;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
@Entity
@Table(name = "editors")
public class Editor {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String name;

    private String avatar;

    @Column(nullable = false)
    private String specialty;

    private Double rating;

    private Integer reviewCount;

    private Integer completedOrders;

    private String experience;

    private String badge;

    private String speed;

    private String software;

    private String languages;

    private Integer sampleVideosCount;

    private Double pricePerSec;

    private Boolean isOnline;

    private String status; // ONLINE, BUSY, OFFLINE

    private String busyRate;

    private String kycStatus; // NOT_SUBMITTED, PENDING, APPROVED, REJECTED

    @Column(length = 500)
    private String kycRejectionReason;

    @Column(length = 500)
    private String aadhaarDocUrl;

    @Column(length = 500)
    private String profilePhotoUrl;

    @Column(length = 500)
    private String certificateDocUrl;

    private Boolean isCertified;

    @ElementCollection(fetch = FetchType.EAGER)
    @CollectionTable(name = "editor_portfolio_videos", joinColumns = @JoinColumn(name = "editor_id"))
    @Column(name = "video_url", length = 500)
    @Builder.Default
    private List<String> portfolioVideoUrls = new ArrayList<>();

    private LocalDateTime kycSubmittedAt;
    private LocalDateTime kycVerifiedAt;

    private LocalDateTime lastSeenAt;

    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;

    @PrePersist
    protected void onCreate() {
        createdAt = LocalDateTime.now();
        updatedAt = LocalDateTime.now();
        if (isOnline == null) isOnline = false;
        if (status == null) status = "OFFLINE";
        if (rating == null) rating = 5.0;
        if (kycStatus == null || kycStatus.isBlank()) kycStatus = "NOT_SUBMITTED";
        if (isCertified == null) isCertified = false;
        if (portfolioVideoUrls == null) portfolioVideoUrls = new ArrayList<>();
    }

    @PreUpdate
    protected void onUpdate() {
        updatedAt = LocalDateTime.now();
    }
}
