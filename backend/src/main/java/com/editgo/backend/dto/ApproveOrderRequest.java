package com.editgo.backend.dto;

import lombok.Data;

@Data
public class ApproveOrderRequest {
    private Integer rating;
    private String feedback;
}
