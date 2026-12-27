package com.editgo.backend.service;

import com.editgo.backend.dto.AuthRequest;
import com.editgo.backend.dto.AuthResponse;
import com.editgo.backend.dto.RegisterRequest;
import com.editgo.backend.model.Editor;
import com.editgo.backend.model.Role;
import com.editgo.backend.model.User;
import com.editgo.backend.repository.EditorRepository;
import com.editgo.backend.repository.UserRepository;
import com.editgo.backend.security.JwtService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import java.time.LocalDateTime;
import java.util.Map;

@Service
@RequiredArgsConstructor
public class AuthService {

    private final UserRepository repository;
    private final EditorRepository editorRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;
    private final AuthenticationManager authenticationManager;

    public AuthResponse register(RegisterRequest request) {
        if (request.getEmail() == null || request.getEmail().trim().isEmpty()
                || request.getPassword() == null || request.getPassword().isEmpty()
                || request.getName() == null || request.getName().trim().isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Name, email, and password are required");
        }

        String normalizedEmail = request.getEmail().trim().toLowerCase();
        if (repository.findByEmail(normalizedEmail).isPresent()) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "An account with this email already exists");
        }

        Role assignedRole = "ROLE_EDITOR".equalsIgnoreCase(request.getRole())
                ? Role.ROLE_EDITOR
                : Role.ROLE_USER;

        var user = User.builder()
                .name(request.getName().trim())
                .email(normalizedEmail)
                .password(passwordEncoder.encode(request.getPassword()))
                .role(assignedRole)
                .build();
        repository.save(user);

        if (assignedRole == Role.ROLE_EDITOR) {
            String editorName = user.getName();
            if (editorRepository.findByName(editorName).isEmpty()) {
                Editor editor = Editor.builder()
                        .name(editorName)
                        .specialty(request.getSpecialty() != null && !request.getSpecialty().isBlank()
                                ? request.getSpecialty().trim()
                                : "Reels, Shorts & Kinetic Edits")
                        .software(request.getSoftware() != null && !request.getSoftware().isBlank()
                                ? request.getSoftware().trim()
                                : "Premiere Pro, CapCut")
                        .languages(request.getLanguages() != null && !request.getLanguages().isBlank()
                                ? request.getLanguages().trim()
                                : "Tamil, English")
                        .experience(request.getExperience() != null && !request.getExperience().isBlank()
                                ? request.getExperience().trim()
                                : "2 yrs exp")
                        .speed(request.getSpeed() != null && !request.getSpeed().isBlank()
                                ? request.getSpeed().trim()
                                : "20-25 mins delivery")
                        .pricePerSec(request.getPricePerSec() != null ? request.getPricePerSec() : 2.0)
                        .rating(5.0)
                        .reviewCount(0)
                        .completedOrders(0)
                        .sampleVideosCount(0)
                        .badge("KYC PENDING")
                        .kycStatus("NOT_SUBMITTED")
                        .isCertified(false)
                        .isOnline(false)
                        .status("OFFLINE")
                        .busyRate("Complete KYC to go live")
                        .lastSeenAt(null)
                        .build();
                editorRepository.save(editor);
            }
        }

        var jwtToken = jwtService.generateToken(user);
        return AuthResponse.builder()
                .token(jwtToken)
                .id(user.getId())
                .name(user.getName())
                .email(user.getEmail())
                .role(user.getRole().name())
                .build();
    }

    public AuthResponse login(AuthRequest request) {
        if (request.getEmail() == null || request.getPassword() == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Email and password are required");
        }
        String normalizedEmail = request.getEmail().trim().toLowerCase();
        try {
            authenticationManager.authenticate(
                    new UsernamePasswordAuthenticationToken(normalizedEmail, request.getPassword())
            );
        } catch (Exception ex) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Invalid email or password");
        }

        var user = repository.findByEmail(normalizedEmail)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.UNAUTHORIZED, "User not found"));
        if (user.getRole() == Role.ROLE_EDITOR) {
            editorRepository.findByName(user.getName()).ifPresent(ed -> {
                ed.setIsOnline(false);
                ed.setStatus("OFFLINE");
                ed.setBusyRate("Offline • Tap Go Online");
                ed.setLastSeenAt(null);
                editorRepository.save(ed);
            });
        }
        var jwtToken = jwtService.generateToken(user);
        return AuthResponse.builder()
                .token(jwtToken)
                .id(user.getId())
                .name(user.getName())
                .email(user.getEmail())
                .role(user.getRole().name())
                .build();
    }

    public Map<String, Object> getProfile(String email) {
        User user = repository.findByEmail(email)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));
        return Map.of(
                "id", user.getId(),
                "name", user.getName(),
                "email", user.getEmail(),
                "role", user.getRole().name(),
                "walletBalance", user.getWalletBalance() != null ? user.getWalletBalance() : 0.0
        );
    }

    public Map<String, Object> updateProfile(String email, String newName) {
        if (newName == null || newName.trim().isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Name cannot be empty");
        }
        User user = repository.findByEmail(email)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));
        user.setName(newName.trim());
        repository.save(user);
        return Map.of(
                "id", user.getId(),
                "name", user.getName(),
                "email", user.getEmail(),
                "role", user.getRole().name()
        );
    }
}
