package com.editgo.backend.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@AllArgsConstructor
@NoArgsConstructor
public class CreateOrderRequest {
    private String categoryName;
    private Integer videoDurationSeconds;
    private Double totalPrice;
    private Integer estimatedDeliveryMinutes;
    private String instructions;
    private String referenceUrl;
    private String mainVideoFilename;
    private String voiceInstructionUrl;
    private Integer voiceInstructionDurationSeconds;
    private String customerName;
    private String customerEmail;
    private String assignedEditorName;
    private String assignedEditorAvatar;
    private String assignmentType; // AUTO or CUSTOMER_CHOSEN
}
