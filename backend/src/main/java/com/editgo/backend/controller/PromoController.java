package com.editgo.backend.controller;

import com.editgo.backend.model.PromoCode;
import com.editgo.backend.repository.PromoCodeRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/promos")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class PromoController {

    private final PromoCodeRepository promoCodeRepository;

    @GetMapping
    public ResponseEntity<List<PromoCode>> getActivePromos() {
        return ResponseEntity.ok(promoCodeRepository.findAll().stream()
                .filter(p -> Boolean.TRUE.equals(p.getIsActive()))
                .toList());
    }

    @PostMapping("/validate")
    public ResponseEntity<?> validatePromo(@RequestBody Map<String, Object> body) {
        String code = (String) body.get("code");
        if (code == null) {
            return ResponseEntity.badRequest().body(Map.of("valid", false, "message", "Promo code required"));
        }

        return promoCodeRepository.findByCodeIgnoreCaseAndIsActiveTrue(code)
                .map(promo -> ResponseEntity.ok(Map.of(
                        "valid", true,
                        "code", promo.getCode(),
                        "discountAmount", promo.getDiscountAmount(),
                        "message", "Promo applied successfully! Flat ₹" + promo.getDiscountAmount().intValue() + " OFF"
                )))
                .orElse(ResponseEntity.ok(Map.of(
                        "valid", false,
                        "message", "Invalid or expired promo code"
                )));
    }
}
