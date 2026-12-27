package com.editgo.backend.controller;

import com.editgo.backend.model.Payout;
import com.editgo.backend.repository.PayoutRepository;
import com.editgo.backend.service.WalletService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/payouts")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class PayoutController {

    private final PayoutRepository payoutRepository;
    private final WalletService walletService;

    @PostMapping("/withdraw")
    public ResponseEntity<?> withdraw(@RequestBody Map<String, Object> request) {
        String editorName = (String) request.getOrDefault("editorName", "Editor");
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
    public ResponseEntity<List<Payout>> getEditorPayouts(@PathVariable String editorName) {
        return ResponseEntity.ok(payoutRepository.findByEditorNameOrderByCreatedAtDesc(editorName));
    }
}
