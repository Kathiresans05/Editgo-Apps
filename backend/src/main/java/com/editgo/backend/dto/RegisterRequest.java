package com.editgo.backend.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@AllArgsConstructor
@NoArgsConstructor
public class RegisterRequest {
    private String name;
    private String email;
    private String password;
    private String role; // ROLE_USER or ROLE_EDITOR
    // Optional editor onboarding fields
    private String specialty;
    private String software;
    private String languages;
    private String experience;
    private String speed;
    private Double pricePerSec;
}
