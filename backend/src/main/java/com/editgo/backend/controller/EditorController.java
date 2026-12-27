package com.editgo.backend.controller;

import com.editgo.backend.model.Editor;
import com.editgo.backend.model.Order;
import com.editgo.backend.model.OrderStatus;
import com.editgo.backend.repository.EditorRepository;
import com.editgo.backend.repository.OrderRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/editors")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class EditorController {

    private final EditorRepository editorRepository;
    private final OrderRepository orderRepository;

    @Scheduled(fixedRate = 10000)
    public void expireOfflineEditorsJob() {
        expireStaleEditors();
    }

    private void expireStaleEditors() {
        LocalDateTime cutoff = LocalDateTime.now().minusSeconds(15);
        List<Editor> all = editorRepository.findAll();
        for (Editor ed : all) {
            if (Boolean.TRUE.equals(ed.getIsOnline())) {
                if (ed.getLastSeenAt() == null || ed.getLastSeenAt().isBefore(cutoff)) {
                    ed.setIsOnline(false);
                    ed.setStatus("OFFLINE");
                    ed.setBusyRate("Offline • Not connected");
                    editorRepository.save(ed);
                }
            }
        }
    }

    private void applyLiveOrderStatus(Editor editor) {
        List<Order> activeOrders = orderRepository.findByAssignedEditorNameOrderByCreatedAtDesc(editor.getName()).stream()
                .filter(o -> o.getStatus() == OrderStatus.IN_PROGRESS || o.getStatus() == OrderStatus.REVISION_REQUESTED)
                .toList();
        if (!activeOrders.isEmpty()) {
            int estMins = activeOrders.get(0).getEstimatedDeliveryMinutes() != null
                    ? Math.max(5, activeOrders.get(0).getEstimatedDeliveryMinutes())
                    : 15;
            editor.setStatus("BUSY");
            editor.setBusyRate("Live Editing • ~" + estMins + "m");
        } else {
            editor.setStatus("ONLINE");
            editor.setBusyRate("Live & Ready");
        }
    }

    @GetMapping("/online")
    public ResponseEntity<List<Editor>> getOnlineEditors() {
        expireStaleEditors();
        return ResponseEntity.ok(editorRepository.findByIsOnlineTrueAndKycStatus("APPROVED"));
    }

    @GetMapping
    public ResponseEntity<List<Editor>> getAllEditors() {
        expireStaleEditors();
        return ResponseEntity.ok(editorRepository.findByKycStatus("APPROVED"));
    }

    @GetMapping("/{id}")
    public ResponseEntity<Editor> getEditor(@PathVariable Long id) {
        expireStaleEditors();
        return editorRepository.findById(id)
                .map(ResponseEntity::ok)
                .orElse(ResponseEntity.notFound().build());
    }

    @GetMapping("/name/{name}")
    public ResponseEntity<Editor> getEditorByName(@PathVariable String name) {
        return editorRepository.findByName(name)
                .map(ResponseEntity::ok)
                .orElse(ResponseEntity.notFound().build());
    }

    @PutMapping("/name/{name}")
    public ResponseEntity<Editor> updateEditorProfile(@PathVariable String name, @RequestBody Map<String, Object> body) {
        Editor editor = editorRepository.findByName(name).orElse(null);
        if (editor == null) {
            return ResponseEntity.notFound().build();
        }
        if (body.get("specialty") != null) editor.setSpecialty(body.get("specialty").toString().trim());
        if (body.get("software") != null) editor.setSoftware(body.get("software").toString().trim());
        if (body.get("languages") != null) editor.setLanguages(body.get("languages").toString().trim());
        if (body.get("experience") != null) editor.setExperience(body.get("experience").toString().trim());
        if (body.get("speed") != null) editor.setSpeed(body.get("speed").toString().trim());
        if (body.get("pricePerSec") instanceof Number num) {
            editor.setPricePerSec(num.doubleValue());
        }
        return ResponseEntity.ok(editorRepository.save(editor));
    }

    @PostMapping("/name/{name}/kyc")
    public ResponseEntity<?> submitKyc(
            @PathVariable String name,
            @RequestBody Map<String, Object> body
    ) {
        Editor editor = editorRepository.findByName(name).orElse(null);
        if (editor == null) {
            return ResponseEntity.status(HttpStatus.NOT_FOUND).body(Map.of("message", "Editor account not found"));
        }

        String photoUrl = body.get("profilePhotoUrl") != null ? body.get("profilePhotoUrl").toString().trim() : "";
        String aadhaarUrl = body.get("aadhaarDocUrl") != null ? body.get("aadhaarDocUrl").toString().trim() : "";
        String certUrl = body.get("certificateDocUrl") != null ? body.get("certificateDocUrl").toString().trim() : "";

        List<String> videos = new ArrayList<>();
        Object rawVideos = body.get("portfolioVideoUrls");
        if (rawVideos instanceof List<?> list) {
            for (Object item : list) {
                if (item != null && !item.toString().trim().isEmpty()) {
                    videos.add(item.toString().trim());
                }
            }
        }

        if (photoUrl.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("message", "Profile photo upload is required for KYC."));
        }
        if (aadhaarUrl.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("message", "Aadhaar card document upload is required for KYC."));
        }
        if (videos.size() < 5) {
            return ResponseEntity.badRequest().body(Map.of("message", "Upload at least 5 sample edited videos (" + videos.size() + "/5 uploaded)."));
        }

        editor.setProfilePhotoUrl(photoUrl);
        editor.setAvatar(photoUrl);
        editor.setAadhaarDocUrl(aadhaarUrl);
        editor.setCertificateDocUrl(certUrl.isEmpty() ? null : certUrl);
        editor.setIsCertified(false);
        editor.setPortfolioVideoUrls(new ArrayList<>(videos));
        editor.setSampleVideosCount(videos.size());
        editor.setKycStatus("PENDING");
        editor.setKycRejectionReason(null);
        editor.setKycSubmittedAt(LocalDateTime.now());
        editor.setIsOnline(false);
        editor.setStatus("OFFLINE");
        editor.setBusyRate("KYC Under Admin Review");
        editor.setBadge("KYC PENDING");

        return ResponseEntity.ok(editorRepository.save(editor));
    }

    @PutMapping("/name/{name}/heartbeat")
    public ResponseEntity<Editor> heartbeat(@PathVariable String name) {
        Editor editor = editorRepository.findByName(name).orElse(null);
        if (editor == null) {
            return ResponseEntity.notFound().build();
        }
        if (!"APPROVED".equalsIgnoreCase(editor.getKycStatus()) || !Boolean.TRUE.equals(editor.getIsOnline())) {
            return ResponseEntity.ok(editor);
        }
        editor.setIsOnline(true);
        editor.setLastSeenAt(LocalDateTime.now());
        applyLiveOrderStatus(editor);
        return ResponseEntity.ok(editorRepository.save(editor));
    }

    @PutMapping("/name/{name}/duty")
    public ResponseEntity<?> toggleDuty(@PathVariable String name, @RequestBody Map<String, Boolean> body) {
        Boolean isOnDuty = body.getOrDefault("isOnDuty", true);
        Editor editor = editorRepository.findByName(name).orElse(null);
        if (editor == null) {
            return ResponseEntity.notFound().build();
        }

        if (Boolean.TRUE.equals(isOnDuty) && !"APPROVED".equalsIgnoreCase(editor.getKycStatus())) {
            return ResponseEntity.status(HttpStatus.FORBIDDEN).body(Map.of(
                    "message", "Complete KYC & Admin Verification before going online.",
                    "kycStatus", editor.getKycStatus() != null ? editor.getKycStatus() : "NOT_SUBMITTED"
            ));
        }

        editor.setIsOnline(isOnDuty);

        if (!isOnDuty) {
            editor.setStatus("OFFLINE");
            editor.setBusyRate("Currently offline");
        } else {
            editor.setLastSeenAt(LocalDateTime.now());
            applyLiveOrderStatus(editor);
        }
        return ResponseEntity.ok(editorRepository.save(editor));
    }
}
