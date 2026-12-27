package com.editgo.backend.model;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
@Entity
@Table(name = "edit_services")
public class EditService {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false, unique = true)
    private String title;

    @Column(nullable = false)
    private Integer basePrice;

    private Integer minPrice;

    private Integer maxPrice;

    private Integer maxDurationSeconds;

    @Column(nullable = false)
    private Integer etaMinutes;

    private String iconName;
    private String bgColorHex;
    private String fgColorHex;
    private String imageUrl;
    private Boolean isActive;
}
