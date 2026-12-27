package com.editgo.backend.controller;

import com.editgo.backend.model.Role;
import com.editgo.backend.model.User;
import com.editgo.backend.repository.UserRepository;
import com.editgo.backend.service.WalletService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

@RestController
@RequestMapping("/api/wallet")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class WalletController {

    private final WalletService walletService;
    private final UserRepository userRepository;

    private boolean isAdmin(Authentication auth) {
        return auth != null && auth.getAuthorities().stream()
                .anyMatch(a -> "ROLE_ADMIN".equals(a.getAuthority()));
    }

    @GetMapping("/user/{email}")
    public ResponseEntity<?> getUserWallet(@PathVariable String email, Authentication auth) {
        if (auth == null || !auth.isAuthenticated()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "Authentication required"));
        }
        if (!isAdmin(auth) && !auth.getName().equalsIgnoreCase(email.trim())) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Access denied for this wallet"));
        }
        return ResponseEntity.ok(walletService.getUserWalletSummary(email));
    }

    @PostMapping("/topup")
    public ResponseEntity<?> topUp(@RequestBody Map<String, Object> body, Authentication auth) {
        if (auth == null || !auth.isAuthenticated()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "Authentication required"));
        }
        String email = body.get("email") != null ? body.get("email").toString().trim() : auth.getName();
        if (!isAdmin(auth) && !auth.getName().equalsIgnoreCase(email)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Cannot top up another user's wallet"));
        }
        double amount = body.get("amount") instanceof Number n ? n.doubleValue() : 0.0;
        String method = body.get("method") != null ? body.get("method").toString() : "UPI Instant";
        return ResponseEntity.ok(walletService.topUpUserWallet(email, amount, method));
    }

    @GetMapping("/editor/{editorName}")
    public ResponseEntity<?> getEditorWallet(@PathVariable String editorName, Authentication auth) {
        if (auth == null || !auth.isAuthenticated()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "Authentication required"));
        }
        if (!isAdmin(auth)) {
            User caller = userRepository.findByEmail(auth.getName().toLowerCase()).orElse(null);
            boolean isSelfEditor = caller != null
                    && caller.getRole() == Role.ROLE_EDITOR
                    && caller.getName() != null
                    && caller.getName().trim().equalsIgnoreCase(editorName.trim());
            if (!isSelfEditor) {
                return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Access denied for this editor wallet"));
            }
        }
        return ResponseEntity.ok(walletService.getEditorWalletSummary(editorName));
    }
}
