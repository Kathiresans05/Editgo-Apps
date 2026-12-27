package com.editgo.backend.controller;

import com.editgo.backend.model.Payout;
import com.editgo.backend.model.Role;
import com.editgo.backend.model.User;
import com.editgo.backend.repository.PayoutRepository;
import com.editgo.backend.repository.UserRepository;
import com.editgo.backend.service.WalletService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDateTime;
import java.util.Map;

@RestController
@RequestMapping("/api/payouts")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class PayoutController {

    private final PayoutRepository payoutRepository;
    private final UserRepository userRepository;
    private final WalletService walletService;

    private boolean canAccessEditor(Authentication auth, String editorName) {
        if (auth == null || !auth.isAuthenticated()) return false;
        boolean isAdmin = auth.getAuthorities().stream()
                .anyMatch(a -> "ROLE_ADMIN".equals(a.getAuthority()));
        if (isAdmin) return true;
        User caller = userRepository.findByEmail(auth.getName().toLowerCase()).orElse(null);
        return caller != null
                && caller.getRole() == Role.ROLE_EDITOR
                && caller.getName() != null
                && caller.getName().trim().equalsIgnoreCase(editorName.trim());
    }

    @PostMapping("/withdraw")
    public ResponseEntity<?> withdraw(@RequestBody Map<String, Object> request, Authentication auth) {
        String editorName = (String) request.getOrDefault("editorName", "");
        if (auth == null || !auth.isAuthenticated()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "Authentication required"));
        }
        if (editorName.isBlank() || !canAccessEditor(auth, editorName)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "You can only withdraw from your own editor wallet."));
        }

        Double amount = request.get("amount") instanceof Number ? ((Number) request.get("amount")).doubleValue() : 0.0;
        String upiId = (String) request.getOrDefault("upiId", "editor@upi");

        if (amount <= 0) {
            return ResponseEntity.badRequest().body(Map.of("error", "Withdrawal amount must be greater than ₹0."));
        }

        Map<String, Object> walletSummary = walletService.getEditorWalletSummary(editorName);
        double available = walletSummary.get("availableBalance") instanceof Number n ? n.doubleValue() : 0.0;
        if (amount > available + 0.01) {
            return ResponseEntity.status(409).body(Map.of(
                    "error", String.format("Withdrawal exceeds available released balance (₹%.0f).", available),
                    "availableBalance", available
            ));
        }

        Payout payout = Payout.builder()
                .editorName(editorName)
                .amount(amount)
                .upiId(upiId)
                .status("SETTLED")
                .transactionRef("TXN-" + System.currentTimeMillis())
                .bankReference("IMPS-HDFC-" + (100000 + (int)(Math.random() * 900000)))
                .settledAt(LocalDateTime.now())
                .build();

        Payout saved = payoutRepository.save(payout);
        walletService.recordWithdrawalTransaction(editorName, amount, upiId, saved.getTransactionRef());
        return ResponseEntity.ok(saved);
    }

    @GetMapping("/editor/{editorName}")
    public ResponseEntity<?> getEditorPayouts(@PathVariable String editorName, Authentication auth) {
        if (auth == null || !auth.isAuthenticated()) {
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(Map.of("error", "Authentication required"));
        }
        if (!canAccessEditor(auth, editorName)) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of("error", "Access denied for this editor's payouts."));
        }
        return ResponseEntity.ok(payoutRepository.findByEditorNameOrderByCreatedAtDesc(editorName));
    }
}
