package com.editgo.backend.service;

import com.editgo.backend.dto.CreateOrderRequest;
import com.editgo.backend.model.Editor;
import com.editgo.backend.model.Order;
import com.editgo.backend.model.OrderStatus;
import com.editgo.backend.repository.ChatMessageRepository;
import com.editgo.backend.repository.EditorRepository;
import com.editgo.backend.repository.OrderRepository;
import com.editgo.backend.websocket.EditGoWebSocketHandler;
import lombok.RequiredArgsConstructor;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Random;

@Service
@RequiredArgsConstructor
public class OrderService {

    private final OrderRepository orderRepository;
    private final EditorRepository editorRepository;
    private final ChatMessageRepository chatMessageRepository;
    private final EditGoWebSocketHandler webSocketHandler;
    private final WalletService walletService;
    private static final int ACCEPTANCE_TIMEOUT_SECONDS = 180;
    private static final int AUTO_APPROVE_HOURS = 24;

    private boolean expireAssignmentIfTimedOut(Order order) {
        if (order.getStatus() != OrderStatus.ASSIGNED && order.getStatus() != OrderStatus.MATCHING) {
            return false;
        }
        LocalDateTime now = LocalDateTime.now();
        if (order.getStatus() == OrderStatus.MATCHING) {
            LocalDateTime expiresAt = order.getAssignmentExpiresAt();
            if (expiresAt != null && now.isAfter(expiresAt)) {
                order.setAssignmentExpiresAt(null);
                order.setAssignmentEndReason("BROADCAST_EXPIRED");
                orderRepository.save(order);
                webSocketHandler.broadcastOrderUpdate(order);
                return true;
            }
            return false;
        }
        LocalDateTime expiresAt = order.getAssignmentExpiresAt();
        if (expiresAt == null) {
            LocalDateTime base = order.getAssignedAt() != null
                    ? order.getAssignedAt()
                    : (order.getCreatedAt() != null ? order.getCreatedAt() : now);
            expiresAt = base.plusSeconds(ACCEPTANCE_TIMEOUT_SECONDS);
            order.setAssignedAt(base);
            order.setAssignmentExpiresAt(expiresAt);
            orderRepository.save(order);
        }
        if (now.isAfter(expiresAt)) {
            String previousEditor = order.getAssignedEditorName();
            order.setExpiredEditorName(previousEditor);
            order.setAssignmentEndReason("EXPIRED");
            order.setAssignedEditorName(null);
            order.setAssignedEditorAvatar(null);
            order.setAssignmentExpiresAt(null);
            order.setStatus(OrderStatus.MATCHING);
            orderRepository.save(order);
            syncEditorAvailability(previousEditor);
            webSocketHandler.broadcastOrderUpdate(order);
            return true;
        }
        return false;
    }

    private void expireAllTimedOutAssignments() {
        List<Order> assignedOrders = orderRepository.findByStatus(OrderStatus.ASSIGNED);
        for (Order o : assignedOrders) {
            expireAssignmentIfTimedOut(o);
        }
        List<Order> matchingOrders = orderRepository.findByStatus(OrderStatus.MATCHING);
        for (Order o : matchingOrders) {
            expireAssignmentIfTimedOut(o);
        }
        List<Order> submittedDrafts = orderRepository.findByStatus(OrderStatus.DRAFT_SUBMITTED);
        for (Order o : submittedDrafts) {
            autoApproveDraftIfTimedOut(o);
        }
    }

    @Scheduled(fixedRate = 60000)
    @Transactional
    public void processScheduledEscrowAndTimeouts() {
        expireAllTimedOutAssignments();
    }

    private boolean autoApproveDraftIfTimedOut(Order order) {
        if (order.getStatus() != OrderStatus.DRAFT_SUBMITTED) {
            return false;
        }
        if ("DISPUTED".equalsIgnoreCase(order.getPaymentStatus())) {
            return false;
        }
        LocalDateTime now = LocalDateTime.now();
        LocalDateTime autoAt = order.getAutoApproveAt();
        if (autoAt == null) {
            LocalDateTime base = order.getDraftSubmittedAt() != null
                    ? order.getDraftSubmittedAt()
                    : (order.getUpdatedAt() != null ? order.getUpdatedAt() : now);
            autoAt = base.plusHours(AUTO_APPROVE_HOURS);
            order.setDraftSubmittedAt(base);
            order.setAutoApproveAt(autoAt);
            orderRepository.save(order);
        }
        if (now.isAfter(autoAt)) {
            order.setStatus(OrderStatus.COMPLETED);
        order.setEditProgressPercent(100);
            if (order.getFinalVideoUrl() == null || order.getFinalVideoUrl().isBlank()) {
                order.setFinalVideoUrl(order.getDraftVideoUrl());
            }
            if (order.getRating() == null) {
                order.setRating(5);
            }
            if (order.getReviewFeedback() == null || order.getReviewFeedback().isBlank()) {
                order.setReviewFeedback("Auto-approved after 24h client review window.");
            }
            walletService.releaseEscrowToEditor(order, "Auto-Approved (24h Window)");
            Order saved = orderRepository.save(order);
            updateEditorStatsOnCompletion(saved.getAssignedEditorName(), saved.getRating());
            syncEditorAvailability(saved.getAssignedEditorName());
            webSocketHandler.broadcastOrderUpdate(saved);
            return true;
        }
        return false;
    }

    @Transactional
    public Order createOrder(CreateOrderRequest request) {
        String randomSuffix = String.format("%04d", new Random().nextInt(10000));
        String orderNumber = "EDG-" + randomSuffix;

        String chosenEditor = request.getAssignedEditorName();
        String chosenAvatar = request.getAssignedEditorAvatar();
        String assignmentType = request.getAssignmentType() != null ? request.getAssignmentType() : "AUTO";

        boolean isDirectChosen = "CUSTOMER_CHOSEN".equalsIgnoreCase(assignmentType)
                && chosenEditor != null && !chosenEditor.trim().isEmpty();

        OrderStatus initialStatus = isDirectChosen ? OrderStatus.ASSIGNED : OrderStatus.MATCHING;
        if (!isDirectChosen) {
            assignmentType = "AUTO";
            chosenEditor = null;
            chosenAvatar = null;
        }

        LocalDateTime now = LocalDateTime.now();
        Order order = Order.builder()
                .orderNumber(orderNumber)
                .categoryName(request.getCategoryName())
                .videoDurationSeconds(request.getVideoDurationSeconds())
                .totalPrice(request.getTotalPrice())
                .estimatedDeliveryMinutes(request.getEstimatedDeliveryMinutes())
                .instructions(request.getInstructions())
                .referenceUrl(request.getReferenceUrl())
                .customerName(request.getCustomerName() != null ? request.getCustomerName() : "Client")
                .customerEmail(request.getCustomerEmail())
                .mainVideoFilename(request.getMainVideoFilename() != null ? request.getMainVideoFilename() : "source_video.mp4")
                .voiceInstructionUrl(request.getVoiceInstructionUrl())
                .voiceInstructionDurationSeconds(request.getVoiceInstructionDurationSeconds())
                .status(initialStatus)
                .assignmentType(assignmentType)
                .assignedEditorName(chosenEditor)
                .assignedEditorAvatar(chosenAvatar)
                .assignedAt(now)
                .assignmentExpiresAt(now.plusSeconds(ACCEPTANCE_TIMEOUT_SECONDS))
                .paymentStatus("PAID_HELD")
                .build();

        walletService.holdEscrowForOrder(order);

        Order saved = orderRepository.save(order);
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    public List<Order> getAllOrders() {
        expireAllTimedOutAssignments();
        return orderRepository.findAllByOrderByCreatedAtDesc();
    }

    public Order getOrderByNumber(String orderNumber) {
        Order order = orderRepository.findByOrderNumber(orderNumber)
                .orElseThrow(() -> new RuntimeException("Order not found: " + orderNumber));
        expireAssignmentIfTimedOut(order);
        autoApproveDraftIfTimedOut(order);
        return order;
    }

    public Order submitDraft(String orderNumber, String draftVideoUrl, String deliveryNotes) {
        Order order = getOrderByNumber(orderNumber);
        LocalDateTime now = LocalDateTime.now();
        order.setDraftVideoUrl(draftVideoUrl != null ? draftVideoUrl : "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4");
        order.setDeliveryNotes(deliveryNotes != null ? deliveryNotes : "V1 draft ready with color grading, transitions, and audio sync.");
        order.setStatus(OrderStatus.DRAFT_SUBMITTED);
        order.setEditProgressPercent(90);
        order.setDraftSubmittedAt(now);
        if (!"DISPUTED".equalsIgnoreCase(order.getPaymentStatus())) {
            order.setAutoApproveAt(now.plusHours(AUTO_APPROVE_HOURS));
        }
        Order saved = orderRepository.save(order);
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    @Transactional
    public Order updateProgress(String orderNumber, Integer progressPercent, String previewVideoUrl) {
        Order order = getOrderByNumber(orderNumber);
        if (order.getStatus() == OrderStatus.COMPLETED || order.getStatus() == OrderStatus.CANCELLED) {
            throw new IllegalStateException("Cannot update progress for a closed order.");
        }
        int currentPct = order.getEditProgressPercent() != null ? order.getEditProgressPercent() : 0;
        int nextPct = progressPercent != null ? Math.max(0, Math.min(100, progressPercent)) : currentPct;
        if (nextPct <= currentPct) {
            throw new IllegalStateException("Step locked: progress cannot go backwards from " + currentPct + "%.");
        }

        int currentEta = order.getEstimatedDeliveryMinutes() != null ? Math.max(1, order.getEstimatedDeliveryMinutes()) : 18;
        double remainingRatio = (100.0 - nextPct) / Math.max(1.0, 100.0 - currentPct);
        int reducedEta = Math.max(1, (int) Math.ceil(currentEta * remainingRatio));

        order.setEditProgressPercent(nextPct);
        order.setEstimatedDeliveryMinutes(reducedEta);
        if (previewVideoUrl != null && !previewVideoUrl.trim().isEmpty()) {
            order.setDraftVideoUrl(previewVideoUrl.trim());
        }
        Order saved = orderRepository.save(order);

        String edName = saved.getAssignedEditorName() != null ? saved.getAssignedEditorName() : "Editor";
        String label = nextPct >= 75
                ? "reached " + nextPct + "% & unlocked Watch Party Preview"
                : "completed " + nextPct + "% milestone";
        chatMessageRepository.save(com.editgo.backend.model.ChatMessage.builder()
                .orderNumber(saved.getOrderNumber())
                .senderType("EDITOR")
                .senderName(edName)
                .messageText("Progress Update: " + edName + " " + label + " • Remaining ETA ~" + reducedEta + "m")
                .build());

        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    public Order requestRevision(String orderNumber, String timestampMarker, String revisionNotes) {
        Order order = getOrderByNumber(orderNumber);
        order.setRevisionCount((order.getRevisionCount() == null ? 0 : order.getRevisionCount()) + 1);
        String fullNotes = (timestampMarker != null && !timestampMarker.trim().isEmpty() ? "[" + timestampMarker + "] " : "") + revisionNotes;
        order.setRevisionNotes(fullNotes);
        order.setStatus(OrderStatus.REVISION_REQUESTED);
        order.setAutoApproveAt(null);
        Order saved = orderRepository.save(order);
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    public List<Order> getOrdersByCustomer(String customerEmail) {
        expireAllTimedOutAssignments();
        return orderRepository.findByCustomerEmailIgnoreCaseOrderByCreatedAtDesc(customerEmail);
    }

    public List<Order> getOrdersByEditor(String editorName) {
        expireAllTimedOutAssignments();
        return orderRepository.findByAssignedEditorNameOrderByCreatedAtDesc(editorName);
    }

    public Order acceptOrder(String orderNumber, String editorName) {
        Order order = getOrderByNumber(orderNumber);
        String actingEditor = editorName != null ? editorName.trim() : "";

        if (order.getStatus() == OrderStatus.IN_PROGRESS
                || order.getStatus() == OrderStatus.DRAFT_SUBMITTED
                || order.getStatus() == OrderStatus.COMPLETED) {
            throw new IllegalStateException("Order #" + orderNumber + " has already been claimed by " +
                    (order.getAssignedEditorName() != null ? order.getAssignedEditorName() : "another editor") + ".");
        }

        if (order.getStatus() == OrderStatus.MATCHING
                && !actingEditor.isEmpty()
                && order.getExpiredEditorName() != null
                && order.getExpiredEditorName().equalsIgnoreCase(actingEditor)) {
            throw new IllegalStateException("Order #" + orderNumber + " request expired after 3 minutes.");
        }

        if (order.getStatus() == OrderStatus.ASSIGNED
                && order.getAssignedEditorName() != null
                && !actingEditor.isEmpty()
                && !order.getAssignedEditorName().equalsIgnoreCase(actingEditor)) {
            throw new IllegalStateException("Order #" + orderNumber + " is currently assigned to " + order.getAssignedEditorName() + ".");
        }

        if (!actingEditor.isEmpty()) {
            order.setAssignedEditorName(actingEditor);
            editorRepository.findByName(actingEditor).ifPresent(ed -> {
                if (ed.getAvatar() != null) order.setAssignedEditorAvatar(ed.getAvatar());
            });
        }
        order.setStatus(OrderStatus.IN_PROGRESS);
        if (order.getEditProgressPercent() == null) {
            order.setEditProgressPercent(0);
        }
        order.setExpiredEditorName(null);
        order.setDeclinedEditors(null);
        order.setAssignmentEndReason(null);
        order.setAssignmentExpiresAt(null);
        if (order.getAcceptedAt() == null) {
            order.setAcceptedAt(LocalDateTime.now());
        }
        Order saved = orderRepository.save(order);
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    private String appendDeclinedEditor(String existing, String editorName) {
        if (editorName == null || editorName.trim().isEmpty()) return existing;
        String target = editorName.trim();
        java.util.LinkedHashSet<String> set = new java.util.LinkedHashSet<>();
        if (existing != null && !existing.isBlank()) {
            for (String s : existing.split(",")) {
                if (!s.trim().isEmpty()) set.add(s.trim());
            }
        }
        boolean already = set.stream().anyMatch(s -> s.equalsIgnoreCase(target));
        if (!already) set.add(target);
        return String.join(",", set);
    }

    public Order rejectOrder(String orderNumber, String editorName) {
        Order order = getOrderByNumber(orderNumber);
        String actingEditor = editorName != null && !editorName.trim().isEmpty()
                ? editorName.trim()
                : order.getAssignedEditorName();

        if (order.getStatus() == OrderStatus.MATCHING) {
            order.setDeclinedEditors(appendDeclinedEditor(order.getDeclinedEditors(), actingEditor));
            Order saved = orderRepository.save(order);
            webSocketHandler.broadcastOrderUpdate(saved);
            return saved;
        }

        String previousEditor = order.getAssignedEditorName();
        order.setExpiredEditorName(previousEditor);
        order.setDeclinedEditors(appendDeclinedEditor(order.getDeclinedEditors(), actingEditor));
        order.setAssignmentEndReason("REJECTED");
        order.setAssignedEditorName(null);
        order.setAssignedEditorAvatar(null);
        order.setAssignmentExpiresAt(null);
        order.setStatus(OrderStatus.MATCHING);
        order.setAcceptedAt(null);
        Order saved = orderRepository.save(order);
        syncEditorAvailability(previousEditor);
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    public Order reassignOrder(String orderNumber, String editorName, String mode) {
        Order order = getOrderByNumber(orderNumber);
        if (order.getStatus() == OrderStatus.IN_PROGRESS
                || order.getStatus() == OrderStatus.DRAFT_SUBMITTED
                || order.getStatus() == OrderStatus.COMPLETED) {
            throw new IllegalStateException("Cannot reassign an order that is already in progress or delivered.");
        }

        String previousEditor = order.getAssignedEditorName();

        if ("AUTO".equalsIgnoreCase(mode) || editorName == null || editorName.trim().isEmpty()) {
            LocalDateTime now = LocalDateTime.now();
            order.setAssignmentType("AUTO");
            order.setAssignedEditorName(null);
            order.setAssignedEditorAvatar(null);
            order.setStatus(OrderStatus.MATCHING);
            order.setExpiredEditorName(null);
            order.setDeclinedEditors(null);
            order.setAssignmentEndReason(null);
            order.setAssignedAt(now);
            order.setAssignmentExpiresAt(now.plusSeconds(ACCEPTANCE_TIMEOUT_SECONDS));
        } else {
            String targetName = editorName.trim();
            Editor targetEditor = editorRepository.findByName(targetName).orElse(null);
            LocalDateTime now = LocalDateTime.now();
            order.setAssignmentType("CUSTOMER_CHOSEN");
            order.setAssignedEditorName(targetEditor != null ? targetEditor.getName() : targetName);
            order.setAssignedEditorAvatar(targetEditor != null ? targetEditor.getAvatar() : "");
            order.setStatus(OrderStatus.ASSIGNED);
            order.setExpiredEditorName(null);
            order.setDeclinedEditors(null);
            order.setAssignmentEndReason(null);
            order.setAssignedAt(now);
            order.setAssignmentExpiresAt(now.plusSeconds(ACCEPTANCE_TIMEOUT_SECONDS));
        }

        order.setAcceptedAt(null);
        Order saved = orderRepository.save(order);
        syncEditorAvailability(previousEditor);
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    @Transactional
    public Order approveOrder(String orderNumber, Integer rating, String feedback) {
        Order order = getOrderByNumber(orderNumber);
        if (order.getStatus() == OrderStatus.COMPLETED && "RELEASED".equalsIgnoreCase(order.getPaymentStatus())) {
            return order;
        }
        order.setStatus(OrderStatus.COMPLETED);
        order.setEditProgressPercent(100);
        order.setFinalVideoUrl(order.getDraftVideoUrl() != null ? order.getDraftVideoUrl() : "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4");
        order.setRating(rating != null ? rating : 5);
        order.setReviewFeedback(feedback != null ? feedback : "Great work!");
        walletService.releaseEscrowToEditor(order, "Client Approved Final Master");
        Order saved = orderRepository.save(order);
        updateEditorStatsOnCompletion(saved.getAssignedEditorName(), saved.getRating());
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    @Transactional
    public Order cancelAndRefundByClient(String orderNumber) {
        Order order = getOrderByNumber(orderNumber);
        if (order.getStatus() == OrderStatus.IN_PROGRESS
                || order.getStatus() == OrderStatus.DRAFT_SUBMITTED
                || order.getStatus() == OrderStatus.REVISION_REQUESTED
                || order.getStatus() == OrderStatus.CUSTOMER_REVIEW
                || order.getStatus() == OrderStatus.COMPLETED) {
            throw new IllegalStateException("Editing has already started. Use Revision or Raise Dispute instead.");
        }
        String prevEditor = order.getAssignedEditorName();
        order.setStatus(OrderStatus.CANCELLED);
        order.setAssignmentExpiresAt(null);
        walletService.refundEscrowToClient(order, "Cancelled by client before editing");
        Order saved = orderRepository.save(order);
        syncEditorAvailability(prevEditor);
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    @Transactional
    public Order disputeOrder(String orderNumber, String reason) {
        Order order = getOrderByNumber(orderNumber);
        if (order.getStatus() == OrderStatus.COMPLETED || order.getStatus() == OrderStatus.CANCELLED) {
            throw new IllegalStateException("Cannot dispute an order that is already completed or cancelled.");
        }
        String cleanReason = (reason != null && !reason.trim().isEmpty())
                ? reason.trim()
                : "Client reported an issue with the edit delivery.";
        order.setPaymentStatus("DISPUTED");
        order.setDisputeReason(cleanReason);
        order.setDisputedAt(LocalDateTime.now());
        order.setAutoApproveAt(null);
        Order saved = orderRepository.save(order);
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    @Transactional
    public Order resolveDispute(String orderNumber, String decision, String note) {
        Order order = getOrderByNumber(orderNumber);
        String prevEditor = order.getAssignedEditorName();
        if ("REFUND_CLIENT".equalsIgnoreCase(decision)) {
            walletService.refundEscrowToClient(order, "Admin Dispute Refund" + (note != null && !note.isBlank() ? " (" + note + ")" : ""));
            order.setStatus(OrderStatus.CANCELLED);
            order.setDisputeResolution("REFUNDED_TO_CLIENT");
            order.setAssignmentExpiresAt(null);
        } else {
            order.setStatus(OrderStatus.COMPLETED);
        order.setEditProgressPercent(100);
            if (order.getFinalVideoUrl() == null || order.getFinalVideoUrl().isBlank()) {
                order.setFinalVideoUrl(order.getDraftVideoUrl());
            }
            if (order.getRating() == null) order.setRating(5);
            if (order.getReviewFeedback() == null || order.getReviewFeedback().isBlank()) {
                order.setReviewFeedback(note != null && !note.isBlank() ? note : "Resolved by EditGo Admin.");
            }
            walletService.releaseEscrowToEditor(order, "Admin Dispute Release");
            order.setDisputeResolution("RELEASED_TO_EDITOR");
            updateEditorStatsOnCompletion(prevEditor, order.getRating());
        }
        Order saved = orderRepository.save(order);
        syncEditorAvailability(prevEditor);
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    @Transactional
    public Order updateOrderStatus(String orderNumber, OrderStatus status) {
        Order order = getOrderByNumber(orderNumber);
        String prevEditor = order.getAssignedEditorName();
        order.setStatus(status);
        if (status == OrderStatus.CANCELLED) {
            order.setAssignmentExpiresAt(null);
            if ("PAID_HELD".equalsIgnoreCase(order.getPaymentStatus()) || "DISPUTED".equalsIgnoreCase(order.getPaymentStatus())) {
                walletService.refundEscrowToClient(order, "Order Cancelled");
            }
        }
        Order saved = orderRepository.save(order);
        syncEditorAvailability(prevEditor);
        syncEditorAvailability(saved.getAssignedEditorName());
        webSocketHandler.broadcastOrderUpdate(saved);
        return saved;
    }

    private void updateEditorStatsOnCompletion(String editorName, Integer newRating) {
        if (editorName == null || editorName.trim().isEmpty()) return;
        editorRepository.findByName(editorName).ifPresent(editor -> {
            int currentCompleted = editor.getCompletedOrders() == null ? 0 : editor.getCompletedOrders();
            int currentReviews = editor.getReviewCount() == null ? 0 : editor.getReviewCount();
            double currentAvg = editor.getRating() == null ? 5.0 : editor.getRating();
            int incomingRating = newRating != null ? newRating : 5;
            double nextAvg = ((currentAvg * currentReviews) + incomingRating) / (currentReviews + 1);
            editor.setCompletedOrders(currentCompleted + 1);
            editor.setReviewCount(currentReviews + 1);
            editor.setRating(Math.round(nextAvg * 100.0) / 100.0);
            editorRepository.save(editor);
        });
    }

    private void syncEditorAvailability(String editorName) {
        if (editorName == null || editorName.trim().isEmpty()) return;
        editorRepository.findByName(editorName).ifPresent(editor -> {
            if (Boolean.FALSE.equals(editor.getIsOnline()) || "OFFLINE".equalsIgnoreCase(editor.getStatus())) {
                editor.setStatus("OFFLINE");
                editor.setBusyRate("Currently offline");
                editorRepository.save(editor);
                return;
            }

            List<Order> editorOrders = orderRepository.findByAssignedEditorNameOrderByCreatedAtDesc(editorName);
            List<Order> activeOrders = editorOrders.stream()
                    .filter(o -> o.getStatus() == OrderStatus.IN_PROGRESS || o.getStatus() == OrderStatus.REVISION_REQUESTED)
                    .toList();
            long waitingCount = editorOrders.stream()
                    .filter(o -> o.getStatus() == OrderStatus.ASSIGNED || o.getStatus() == OrderStatus.MATCHING)
                    .count();

            if (!activeOrders.isEmpty()) {
                int estMins = activeOrders.get(0).getEstimatedDeliveryMinutes() != null
                        ? Math.max(5, activeOrders.get(0).getEstimatedDeliveryMinutes())
                        : 15;
                editor.setStatus("BUSY");
                if (activeOrders.size() == 1 && waitingCount == 0) {
                    editor.setBusyRate("Live Editing • ~" + estMins + "m");
                } else {
                    long totalQueue = activeOrders.size() + waitingCount;
                    editor.setBusyRate("Live Editing (" + totalQueue + " in queue)");
                }
            } else {
                editor.setStatus("ONLINE");
                if (waitingCount > 0) {
                    editor.setBusyRate(waitingCount + " order waiting • ~5m start");
                } else {
                    editor.setBusyRate("Live & Ready");
                }
            }
            editorRepository.save(editor);
        });
    }
}
