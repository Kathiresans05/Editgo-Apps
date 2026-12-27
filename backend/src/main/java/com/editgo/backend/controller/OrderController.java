package com.editgo.backend.controller;

import com.editgo.backend.dto.CreateOrderRequest;
import com.editgo.backend.dto.DeliverDraftRequest;
import com.editgo.backend.dto.RevisionRequest;
import com.editgo.backend.dto.ApproveOrderRequest;
import com.editgo.backend.model.Order;
import com.editgo.backend.model.OrderStatus;
import com.editgo.backend.service.OrderService;
import com.editgo.backend.service.WalletService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/orders")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class OrderController {

    private final OrderService orderService;

    @PostMapping
    public ResponseEntity<?> createOrder(@RequestBody CreateOrderRequest request) {
        try {
            return ResponseEntity.ok(orderService.createOrder(request));
        } catch (WalletService.InsufficientWalletBalanceException ex) {
            double shortfall = WalletService.round2(Math.max(0.0, ex.getRequiredAmount() - ex.getWalletBalance()));
            return ResponseEntity.status(402).body(Map.of(
                    "error", ex.getMessage(),
                    "code", "INSUFFICIENT_WALLET_BALANCE",
                    "requiredAmount", ex.getRequiredAmount(),
                    "walletBalance", ex.getWalletBalance(),
                    "shortfall", shortfall));
        }
    }

    @GetMapping
    public ResponseEntity<List<Order>> getAllOrders() {
        return ResponseEntity.ok(orderService.getAllOrders());
    }

    @GetMapping("/{orderNumber}")
    public ResponseEntity<Order> getOrder(@PathVariable String orderNumber) {
        return ResponseEntity.ok(orderService.getOrderByNumber(orderNumber));
    }

    @PostMapping("/{orderNumber}/deliver")
    public ResponseEntity<Order> deliverDraft(
            @PathVariable String orderNumber,
            @RequestBody(required = false) DeliverDraftRequest request) {
        String draftUrl = request != null ? request.getDraftVideoUrl() : null;
        String notes = request != null ? request.getDeliveryNotes() : null;
        return ResponseEntity.ok(orderService.submitDraft(orderNumber, draftUrl, notes));
    }

    @RequestMapping(value = "/{orderNumber}/progress", method = {RequestMethod.PATCH, RequestMethod.POST})
    public ResponseEntity<?> updateProgress(
            @PathVariable String orderNumber,
            @RequestBody(required = false) Map<String, Object> body) {
        try {
            Integer pct = (body != null && body.get("progressPercent") instanceof Number n) ? n.intValue() : null;
            String previewUrl = (body != null && body.get("draftVideoUrl") != null) ? body.get("draftVideoUrl").toString() : null;
            return ResponseEntity.ok(orderService.updateProgress(orderNumber, pct, previewUrl));
        } catch (IllegalStateException ex) {
            return ResponseEntity.status(409).body(Map.of("error", ex.getMessage()));
        }
    }

    @PostMapping("/{orderNumber}/revisions")
    public ResponseEntity<Order> requestRevision(
            @PathVariable String orderNumber,
            @RequestBody RevisionRequest request) {
        return ResponseEntity.ok(orderService.requestRevision(
                orderNumber,
                request != null ? request.getTimestampMarker() : null,
                request != null ? request.getRevisionNotes() : ""));
    }

    @GetMapping("/customer/{email}")
    public ResponseEntity<List<Order>> getCustomerOrders(@PathVariable String email) {
        return ResponseEntity.ok(orderService.getOrdersByCustomer(email));
    }

    @GetMapping("/editor/{editorName}")
    public ResponseEntity<List<Order>> getEditorOrders(@PathVariable String editorName) {
        return ResponseEntity.ok(orderService.getOrdersByEditor(editorName));
    }

    @PostMapping("/{orderNumber}/accept")
    public ResponseEntity<?> acceptOrder(
            @PathVariable String orderNumber,
            @RequestParam(required = false) String editorName) {
        try {
            return ResponseEntity.ok(orderService.acceptOrder(orderNumber, editorName));
        } catch (IllegalStateException ex) {
            return ResponseEntity.status(409).body(java.util.Map.of("error", ex.getMessage()));
        }
    }

    @PostMapping("/{orderNumber}/reject")
    public ResponseEntity<Order> rejectOrder(
            @PathVariable String orderNumber,
            @RequestParam(required = false) String editorName) {
        return ResponseEntity.ok(orderService.rejectOrder(orderNumber, editorName));
    }

    @PostMapping("/{orderNumber}/reassign")
    public ResponseEntity<?> reassignOrder(
            @PathVariable String orderNumber,
            @RequestBody(required = false) java.util.Map<String, String> body) {
        try {
            String editorName = body != null ? body.get("editorName") : null;
            String mode = body != null ? body.get("mode") : "CHOOSE";
            return ResponseEntity.ok(orderService.reassignOrder(orderNumber, editorName, mode));
        } catch (IllegalStateException ex) {
            return ResponseEntity.status(409).body(java.util.Map.of("error", ex.getMessage()));
        }
    }

    @PostMapping("/{orderNumber}/approve")
    public ResponseEntity<Order> approveOrder(
            @PathVariable String orderNumber,
            @RequestBody(required = false) ApproveOrderRequest request) {
        Integer rating = request != null ? request.getRating() : 5;
        String feedback = request != null ? request.getFeedback() : "Great work!";
        return ResponseEntity.ok(orderService.approveOrder(orderNumber, rating, feedback));
    }

    @PostMapping("/{orderNumber}/cancel")
    public ResponseEntity<?> cancelOrder(@PathVariable String orderNumber) {
        try {
            return ResponseEntity.ok(orderService.cancelAndRefundByClient(orderNumber));
        } catch (IllegalStateException ex) {
            return ResponseEntity.status(409).body(Map.of("error", ex.getMessage()));
        }
    }

    @PostMapping("/{orderNumber}/dispute")
    public ResponseEntity<?> disputeOrder(
            @PathVariable String orderNumber,
            @RequestBody(required = false) Map<String, String> body) {
        try {
            String reason = body != null ? body.get("reason") : "";
            return ResponseEntity.ok(orderService.disputeOrder(orderNumber, reason));
        } catch (IllegalStateException ex) {
            return ResponseEntity.status(409).body(Map.of("error", ex.getMessage()));
        }
    }

    @PatchMapping("/{orderNumber}/status")
    public ResponseEntity<Order> updateStatus(
            @PathVariable String orderNumber,
            @RequestParam OrderStatus status) {
        return ResponseEntity.ok(orderService.updateOrderStatus(orderNumber, status));
    }
}
