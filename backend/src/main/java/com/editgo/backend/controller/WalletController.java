package com.editgo.backend.controller;

import com.editgo.backend.service.WalletService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

@RestController
@RequestMapping("/api/wallet")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class WalletController {

    private final WalletService walletService;

    @GetMapping("/user/{email}")
    public ResponseEntity<Map<String, Object>> getUserWallet(@PathVariable String email) {
        return ResponseEntity.ok(walletService.getUserWalletSummary(email));
    }

    @PostMapping("/topup")
    public ResponseEntity<?> topUp(@RequestBody Map<String, Object> body) {
        String email = body.get("email") != null ? body.get("email").toString() : "";
        double amount = body.get("amount") instanceof Number n ? n.doubleValue() : 0.0;
        String method = body.get("method") != null ? body.get("method").toString() : "UPI Instant";
        return ResponseEntity.ok(walletService.topUpUserWallet(email, amount, method));
    }

    @GetMapping("/editor/{editorName}")
    public ResponseEntity<Map<String, Object>> getEditorWallet(@PathVariable String editorName) {
        return ResponseEntity.ok(walletService.getEditorWalletSummary(editorName));
    }
}
