package com.editgo.backend.controller;

import com.editgo.backend.model.*;
import com.editgo.backend.repository.*;
import com.editgo.backend.service.OrderService;
import com.editgo.backend.service.WalletService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.*;

@RestController
@RequestMapping("/api/admin")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class AdminController {

    private final OrderRepository orderRepository;
    private final EditorRepository editorRepository;
    private final UserRepository userRepository;
    private final PayoutRepository payoutRepository;
    private final PromoCodeRepository promoCodeRepository;
    private final ProductRepository productRepository;
    private final EditServiceRepository editServiceRepository;
    private final WalletTransactionRepository walletTransactionRepository;
    private final OrderService orderService;

    @GetMapping("/overview")
    public ResponseEntity<Map<String, Object>> getOverview() {
        List<Order> orders = orderRepository.findAllByOrderByCreatedAtDesc();
        List<Editor> editors = editorRepository.findAll();
        List<User> users = userRepository.findAll();
        List<Payout> payouts = payoutRepository.findAll();
        List<PromoCode> promos = promoCodeRepository.findAll();

        double totalOrderValue = orders.stream()
                .mapToDouble(o -> o.getTotalPrice() != null ? o.getTotalPrice() : 0.0)
                .sum();
        double completedRevenue = orders.stream()
                .filter(o -> o.getStatus() == OrderStatus.COMPLETED)
                .mapToDouble(o -> o.getTotalPrice() != null ? o.getTotalPrice() : 0.0)
                .sum();
        long activeOrders = orders.stream()
                .filter(o -> o.getStatus() != OrderStatus.COMPLETED && o.getStatus() != OrderStatus.CANCELLED)
                .count();
        long onlineEditors = editors.stream()
                .filter(e -> "APPROVED".equalsIgnoreCase(e.getKycStatus()))
                .filter(e -> Boolean.TRUE.equals(e.getIsOnline()) && !"OFFLINE".equalsIgnoreCase(e.getStatus()))
                .count();
        long busyEditors = editors.stream()
                .filter(e -> "APPROVED".equalsIgnoreCase(e.getKycStatus()))
                .filter(e -> "BUSY".equalsIgnoreCase(e.getStatus()))
                .count();
        long approvedEditors = editors.stream()
                .filter(e -> "APPROVED".equalsIgnoreCase(e.getKycStatus()))
                .count();
        long pendingKycEditors = editors.stream()
                .filter(e -> "PENDING".equalsIgnoreCase(e.getKycStatus()))
                .count();
        double totalPayouts = payouts.stream()
                .mapToDouble(p -> p.getAmount() != null ? p.getAmount() : 0.0)
                .sum();
        long activePromos = promos.stream()
                .filter(p -> Boolean.TRUE.equals(p.getIsActive()))
                .count();

        double escrowHeldTotal = orders.stream()
                .filter(o -> o.getStatus() != OrderStatus.COMPLETED && o.getStatus() != OrderStatus.CANCELLED)
                .filter(o -> !"REFUNDED".equalsIgnoreCase(o.getPaymentStatus()))
                .mapToDouble(o -> o.getTotalPrice() != null ? o.getTotalPrice() : 0.0)
                .sum();
        double platformCommissionEarned = orders.stream()
                .filter(o -> o.getStatus() == OrderStatus.COMPLETED || "RELEASED".equalsIgnoreCase(o.getPaymentStatus()))
                .mapToDouble(o -> o.getPlatformFee() != null ? o.getPlatformFee() : 0.0)
                .sum();
        double refundedTotal = orders.stream()
                .filter(o -> "REFUNDED".equalsIgnoreCase(o.getPaymentStatus()))
                .mapToDouble(o -> o.getTotalPrice() != null ? o.getTotalPrice() : 0.0)
                .sum();
        long disputedCount = orders.stream()
                .filter(o -> "DISPUTED".equalsIgnoreCase(o.getPaymentStatus()))
                .count();

        Map<String, Object> summary = new LinkedHashMap<>();
        summary.put("totalOrders", orders.size());
        summary.put("activeOrders", activeOrders);
        summary.put("completedOrders", orders.stream().filter(o -> o.getStatus() == OrderStatus.COMPLETED).count());
        summary.put("totalOrderValue", totalOrderValue);
        summary.put("completedRevenue", completedRevenue);
        summary.put("escrowHeldTotal", WalletService.round2(escrowHeldTotal));
        summary.put("platformCommissionEarned", WalletService.round2(platformCommissionEarned));
        summary.put("refundedTotal", WalletService.round2(refundedTotal));
        summary.put("disputedCount", disputedCount);
        summary.put("totalEditors", approvedEditors);
        summary.put("allRegisteredEditors", editors.size());
        summary.put("pendingKycEditors", pendingKycEditors);
        summary.put("onlineEditors", onlineEditors);
        summary.put("busyEditors", busyEditors);
        summary.put("totalUsers", users.size());
        summary.put("totalPayouts", totalPayouts);
        summary.put("payoutCount", payouts.size());
        summary.put("activePromos", activePromos);
        return ResponseEntity.ok(summary);
    }

    @GetMapping("/editors")
    public ResponseEntity<List<Editor>> getAllEditorsForAdmin() {
        List<Editor> all = new ArrayList<>(editorRepository.findAll());
        all.sort((a, b) -> {
            int rankA = "PENDING".equalsIgnoreCase(a.getKycStatus()) ? 0 : ("REJECTED".equalsIgnoreCase(a.getKycStatus()) ? 1 : ("NOT_SUBMITTED".equalsIgnoreCase(a.getKycStatus()) ? 2 : 3));
            int rankB = "PENDING".equalsIgnoreCase(b.getKycStatus()) ? 0 : ("REJECTED".equalsIgnoreCase(b.getKycStatus()) ? 1 : ("NOT_SUBMITTED".equalsIgnoreCase(b.getKycStatus()) ? 2 : 3));
            if (rankA != rankB) return Integer.compare(rankA, rankB);
            if (a.getCreatedAt() == null && b.getCreatedAt() == null) return 0;
            if (a.getCreatedAt() == null) return 1;
            if (b.getCreatedAt() == null) return -1;
            return b.getCreatedAt().compareTo(a.getCreatedAt());
        });
        return ResponseEntity.ok(all);
    }

    @PutMapping("/editors/{id}/kyc-verify")
    public ResponseEntity<?> verifyEditorKyc(
            @PathVariable Long id,
            @RequestBody Map<String, Object> body
    ) {
        Editor editor = editorRepository.findById(id).orElse(null);
        if (editor == null) {
            return ResponseEntity.notFound().build();
        }
        String decision = body.get("decision") != null ? body.get("decision").toString().trim().toUpperCase() : "";
        if ("APPROVE".equals(decision)) {
            boolean hasPhoto = editor.getProfilePhotoUrl() != null && !editor.getProfilePhotoUrl().isBlank();
            boolean hasAadhaar = editor.getAadhaarDocUrl() != null && !editor.getAadhaarDocUrl().isBlank();
            int vids = editor.getPortfolioVideoUrls() != null ? editor.getPortfolioVideoUrls().size() : 0;
            if (!hasPhoto || !hasAadhaar || vids < 5) {
                return ResponseEntity.badRequest().body(Map.of(
                        "message", "Editor must upload Photo, Aadhaar Card, and 5 sample videos before approval."
                ));
            }
            boolean hasCert = editor.getCertificateDocUrl() != null && !editor.getCertificateDocUrl().isBlank();
            boolean grantCert = hasCert && (!(body.get("grantCertifiedBadge") instanceof Boolean b) || b);
            editor.setKycStatus("APPROVED");
            editor.setKycRejectionReason(null);
            editor.setKycVerifiedAt(java.time.LocalDateTime.now());
            editor.setIsCertified(grantCert);
            editor.setBadge(grantCert ? "CERTIFIED EDITOR" : "VERIFIED PRO");
            editor.setBusyRate("Offline • Tap Go Online");
            return ResponseEntity.ok(editorRepository.save(editor));
        } else if ("REJECT".equals(decision)) {
            String reason = body.get("rejectionReason") != null ? body.get("rejectionReason").toString().trim() : "";
            if (reason.isEmpty()) {
                reason = "KYC documents or 5 sample videos need clearer proof. Please re-upload.";
            }
            editor.setKycStatus("REJECTED");
            editor.setKycRejectionReason(reason);
            editor.setIsCertified(false);
            editor.setIsOnline(false);
            editor.setStatus("OFFLINE");
            editor.setBusyRate("KYC Rejected • Resubmit");
            editor.setBadge("KYC REJECTED");
            return ResponseEntity.ok(editorRepository.save(editor));
        }
        return ResponseEntity.badRequest().body(Map.of("message", "decision must be APPROVE or REJECT"));
    }

    @GetMapping("/users")
    public ResponseEntity<List<Map<String, Object>>> getAllUsers() {
        List<Map<String, Object>> result = userRepository.findAll().stream()
                .map(u -> {
                    Map<String, Object> m = new LinkedHashMap<>();
                    m.put("id", u.getId());
                    m.put("name", u.getName());
                    m.put("email", u.getEmail());
                    m.put("role", u.getRole() != null ? u.getRole().name() : "ROLE_USER");
                    m.put("walletBalance", u.getWalletBalance() != null ? u.getWalletBalance() : 0.0);
                    return m;
                })
                .toList();
        return ResponseEntity.ok(result);
    }

    @PostMapping("/orders/{orderNumber}/resolve-dispute")
    public ResponseEntity<Order> resolveDispute(
            @PathVariable String orderNumber,
            @RequestBody Map<String, String> body
    ) {
        String decision = body.getOrDefault("decision", "RELEASE_EDITOR");
        String note = body.getOrDefault("note", "");
        return ResponseEntity.ok(orderService.resolveDispute(orderNumber, decision, note));
    }

    @GetMapping("/wallet-ledger")
    public ResponseEntity<List<WalletTransaction>> getWalletLedger() {
        return ResponseEntity.ok(walletTransactionRepository.findAllByOrderByCreatedAtDesc());
    }

    @PatchMapping("/orders/{orderNumber}/assign")
    public ResponseEntity<?> reassignOrder(
            @PathVariable String orderNumber,
            @RequestBody Map<String, String> body
    ) {
        String editorName = body.get("editorName");
        if (editorName == null || editorName.trim().isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("message", "editorName is required"));
        }
        return orderRepository.findByOrderNumber(orderNumber)
                .map(order -> {
                    order.setAssignedEditorName(editorName.trim());
                    order.setAssignmentType("ADMIN_ASSIGNED");
                    if (order.getStatus() == OrderStatus.MATCHING || order.getStatus() == OrderStatus.CREATED) {
                        order.setStatus(OrderStatus.ASSIGNED);
                    }
                    editorRepository.findByName(editorName.trim()).ifPresent(ed -> {
                        if (ed.getAvatar() != null) {
                            order.setAssignedEditorAvatar(ed.getAvatar());
                        }
                    });
                    return ResponseEntity.ok(orderRepository.save(order));
                })
                .orElse(ResponseEntity.notFound().build());
    }

    @GetMapping("/payouts")
    public ResponseEntity<List<Payout>> getAllPayouts() {
        List<Payout> all = new ArrayList<>(payoutRepository.findAll());
        all.sort((a, b) -> {
            if (a.getCreatedAt() == null && b.getCreatedAt() == null) return 0;
            if (a.getCreatedAt() == null) return 1;
            if (b.getCreatedAt() == null) return -1;
            return b.getCreatedAt().compareTo(a.getCreatedAt());
        });
        return ResponseEntity.ok(all);
    }

    @GetMapping("/promos")
    public ResponseEntity<List<PromoCode>> getAllPromos() {
        return ResponseEntity.ok(promoCodeRepository.findAll());
    }

    @PostMapping("/promos")
    public ResponseEntity<?> createPromo(@RequestBody Map<String, Object> body) {
        String code = body.get("code") != null ? body.get("code").toString().trim().toUpperCase() : "";
        double discount = body.get("discountAmount") instanceof Number n ? n.doubleValue() : 50.0;
        double minOrder = body.get("minOrderAmount") instanceof Number n ? n.doubleValue() : 150.0;
        if (code.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("message", "Promo code is required"));
        }
        PromoCode promo = PromoCode.builder()
                .code(code)
                .discountAmount(discount)
                .minOrderAmount(minOrder)
                .isActive(true)
                .build();
        return ResponseEntity.ok(promoCodeRepository.save(promo));
    }

    @PatchMapping("/promos/{id}/toggle")
    public ResponseEntity<?> togglePromo(@PathVariable Long id) {
        return promoCodeRepository.findById(id)
                .map(promo -> {
                    promo.setIsActive(!Boolean.TRUE.equals(promo.getIsActive()));
                    return ResponseEntity.ok(promoCodeRepository.save(promo));
                })
                .orElse(ResponseEntity.notFound().build());
    }

    @GetMapping("/products")
    public ResponseEntity<List<Product>> getAllProducts() {
        return ResponseEntity.ok(productRepository.findAll());
    }

    @PostMapping("/products")
    public ResponseEntity<Product> createProduct(@RequestBody Product product) {
        return ResponseEntity.ok(productRepository.save(product));
    }

    @GetMapping("/services")
    public ResponseEntity<List<EditService>> getAllServices() {
        List<EditService> list = new ArrayList<>(editServiceRepository.findAll());
        list.sort(Comparator.comparing(EditService::getId));
        return ResponseEntity.ok(list);
    }

    @PostMapping("/services")
    public ResponseEntity<?> createService(@RequestBody Map<String, Object> body) {
        String title = body.get("title") != null ? body.get("title").toString().trim() : "";
        if (title.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("error", "Category title is required"));
        }
        boolean exists = editServiceRepository.findAll().stream()
                .anyMatch(s -> s.getTitle() != null && s.getTitle().trim().equalsIgnoreCase(title));
        if (exists) {
            return ResponseEntity.badRequest().body(Map.of("error", "Category already exists"));
        }
        int minP = body.get("minPrice") instanceof Number n ? Math.max(1, n.intValue()) : 49;
        int maxP = body.get("maxPrice") instanceof Number n ? Math.max(minP, n.intValue()) : Math.max(minP + 50, minP * 3);
        int maxDur = body.get("maxDurationSeconds") instanceof Number n ? Math.max(15, n.intValue()) : 180;
        int eta = body.get("etaMinutes") instanceof Number n ? Math.max(5, n.intValue()) : 20;
        String bg = body.get("bgColorHex") != null ? body.get("bgColorHex").toString().trim() : "0xFFF9C80E";
        String fg = body.get("fgColorHex") != null ? body.get("fgColorHex").toString().trim() : "0xFF5D1049";
        String icon = body.get("iconName") != null ? body.get("iconName").toString().trim() : "movie_filter";
        String imageUrl = body.get("imageUrl") != null ? body.get("imageUrl").toString().trim() : null;
        boolean active = !(body.get("isActive") instanceof Boolean b) || b;

        EditService created = editServiceRepository.save(EditService.builder()
                .title(title)
                .basePrice(minP)
                .minPrice(minP)
                .maxPrice(maxP)
                .maxDurationSeconds(maxDur)
                .etaMinutes(eta)
                .bgColorHex(bg)
                .fgColorHex(fg)
                .iconName(icon)
                .imageUrl(imageUrl != null && !imageUrl.isEmpty() ? imageUrl : null)
                .isActive(active)
                .build());
        return ResponseEntity.ok(created);
    }

    @PutMapping("/services/{id}")
    public ResponseEntity<?> updateServicePricing(
            @PathVariable Long id,
            @RequestBody Map<String, Object> body
    ) {
        return editServiceRepository.findById(id)
                .map(svc -> {
                    if (body.get("title") != null) {
                        String t = body.get("title").toString().trim();
                        if (!t.isEmpty()) svc.setTitle(t);
                    }
                    if (body.get("minPrice") instanceof Number n) {
                        int minP = Math.max(1, n.intValue());
                        svc.setMinPrice(minP);
                        svc.setBasePrice(minP);
                    }
                    if (body.get("maxPrice") instanceof Number n) {
                        int minRef = svc.getMinPrice() != null ? svc.getMinPrice() : 1;
                        svc.setMaxPrice(Math.max(minRef, n.intValue()));
                    }
                    if (body.get("maxDurationSeconds") instanceof Number n) {
                        svc.setMaxDurationSeconds(Math.max(15, n.intValue()));
                    }
                    if (body.get("etaMinutes") instanceof Number n) {
                        svc.setEtaMinutes(Math.max(5, n.intValue()));
                    }
                    if (body.get("bgColorHex") != null) {
                        String bg = body.get("bgColorHex").toString().trim();
                        if (!bg.isEmpty()) svc.setBgColorHex(bg);
                    }
                    if (body.get("fgColorHex") != null) {
                        String fg = body.get("fgColorHex").toString().trim();
                        if (!fg.isEmpty()) svc.setFgColorHex(fg);
                    }
                    if (body.get("iconName") != null) {
                        String icon = body.get("iconName").toString().trim();
                        if (!icon.isEmpty()) svc.setIconName(icon);
                    }
                    if (body.containsKey("imageUrl")) {
                        Object rawUrl = body.get("imageUrl");
                        String img = rawUrl != null ? rawUrl.toString().trim() : "";
                        svc.setImageUrl(img.isEmpty() ? null : img);
                    }
                    if (body.get("isActive") instanceof Boolean b) {
                        svc.setIsActive(b);
                    }
                    return ResponseEntity.ok(editServiceRepository.save(svc));
                })
                .orElse(ResponseEntity.notFound().build());
    }

    @DeleteMapping("/services/{id}")
    public ResponseEntity<?> deleteService(@PathVariable Long id) {
        if (!editServiceRepository.existsById(id)) {
            return ResponseEntity.notFound().build();
        }
        editServiceRepository.deleteById(id);
        return ResponseEntity.ok(Map.of("deleted", id));
    }
}
