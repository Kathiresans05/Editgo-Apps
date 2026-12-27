package com.editgo.backend.service;

import com.editgo.backend.model.Order;
import com.editgo.backend.model.OrderStatus;
import com.editgo.backend.model.Payout;
import com.editgo.backend.model.User;
import com.editgo.backend.model.WalletTransaction;
import com.editgo.backend.repository.OrderRepository;
import com.editgo.backend.repository.PayoutRepository;
import com.editgo.backend.repository.UserRepository;
import com.editgo.backend.repository.WalletTransactionRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.LocalDateTime;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@Service
@RequiredArgsConstructor
public class WalletService {

    public static final double PLATFORM_FEE_RATE = 0.10;

    private final UserRepository userRepository;
    private final OrderRepository orderRepository;
    private final PayoutRepository payoutRepository;
    private final WalletTransactionRepository walletTransactionRepository;

    public static class InsufficientWalletBalanceException extends RuntimeException {
        private final double requiredAmount;
        private final double walletBalance;

        public InsufficientWalletBalanceException(double requiredAmount, double walletBalance) {
            super(String.format("Insufficient EditGo Wallet balance. Required ₹%.0f, available ₹%.0f.", requiredAmount, walletBalance));
            this.requiredAmount = requiredAmount;
            this.walletBalance = walletBalance;
        }

        public double getRequiredAmount() {
            return requiredAmount;
        }

        public double getWalletBalance() {
            return walletBalance;
        }
    }

    public static double round2(double value) {
        return Math.round(value * 100.0) / 100.0;
    }

    public Map<String, Object> getUserWalletSummary(String rawEmail) {
        String email = rawEmail != null ? rawEmail.trim().toLowerCase() : "";
        User user = userRepository.findByEmailIgnoreCase(email)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        double balance = round2(user.getWalletBalance() != null ? user.getWalletBalance() : 0.0);
        List<Order> userOrders = orderRepository.findByCustomerEmailIgnoreCaseOrderByCreatedAtDesc(email);

        double escrowHeld = userOrders.stream()
                .filter(o -> o.getStatus() != OrderStatus.COMPLETED && o.getStatus() != OrderStatus.CANCELLED)
                .filter(o -> !"REFUNDED".equalsIgnoreCase(o.getPaymentStatus()))
                .mapToDouble(o -> o.getTotalPrice() != null ? o.getTotalPrice() : 0.0)
                .sum();

        double refundedTotal = userOrders.stream()
                .filter(o -> "REFUNDED".equalsIgnoreCase(o.getPaymentStatus()))
                .mapToDouble(o -> o.getTotalPrice() != null ? o.getTotalPrice() : 0.0)
                .sum();

        List<WalletTransaction> txns = walletTransactionRepository.findByUserEmailIgnoreCaseOrderByCreatedAtDesc(email);

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("email", user.getEmail());
        res.put("name", user.getName());
        res.put("balance", balance);
        res.put("escrowHeldTotal", round2(escrowHeld));
        res.put("refundedTotal", round2(refundedTotal));
        res.put("platformFeePercent", (int) Math.round(PLATFORM_FEE_RATE * 100));
        res.put("transactions", txns);
        return res;
    }

    @Transactional
    public Map<String, Object> topUpUserWallet(String rawEmail, double amount, String method) {
        if (amount <= 0 || amount > 100000) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Top-up amount must be between ₹1 and ₹1,00,000.");
        }
        String email = rawEmail != null ? rawEmail.trim().toLowerCase() : "";
        User user = userRepository.findByEmailIgnoreCase(email)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.NOT_FOUND, "User not found"));

        double current = round2(user.getWalletBalance() != null ? user.getWalletBalance() : 0.0);
        double next = round2(current + amount);
        user.setWalletBalance(next);
        userRepository.save(user);

        String payMethod = (method != null && !method.isBlank()) ? method.trim() : "UPI Instant";
        WalletTransaction txn = walletTransactionRepository.save(WalletTransaction.builder()
                .userEmail(user.getEmail())
                .type("TOPUP")
                .amount(round2(amount))
                .balanceAfter(next)
                .description("Added ₹" + Math.round(amount) + " to EditGo Wallet (" + payMethod + ")")
                .build());

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("email", user.getEmail());
        res.put("balance", next);
        res.put("transaction", txn);
        return res;
    }

    @Transactional
    public void holdEscrowForOrder(Order order) {
        String email = order.getCustomerEmail() != null ? order.getCustomerEmail().trim().toLowerCase() : "";
        if (email.isEmpty()) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Customer email is required for wallet escrow checkout.");
        }
        User user = userRepository.findByEmailIgnoreCase(email)
                .orElseThrow(() -> new ResponseStatusException(HttpStatus.BAD_REQUEST, "Customer account not found for wallet checkout."));

        double price = round2(order.getTotalPrice() != null ? order.getTotalPrice() : 0.0);
        double current = round2(user.getWalletBalance() != null ? user.getWalletBalance() : 0.0);
        if (current < price) {
            throw new InsufficientWalletBalanceException(price, current);
        }

        double next = round2(current - price);
        user.setWalletBalance(next);
        userRepository.save(user);

        double fee = round2(price * PLATFORM_FEE_RATE);
        double net = round2(price - fee);
        order.setPaymentStatus("PAID_HELD");
        order.setPlatformFee(fee);
        order.setEditorNetAmount(net);

        walletTransactionRepository.save(WalletTransaction.builder()
                .userEmail(user.getEmail())
                .orderNumber(order.getOrderNumber())
                .type("ESCROW_HOLD")
                .amount(-price)
                .balanceAfter(next)
                .description("Held ₹" + Math.round(price) + " in EditGo Escrow for #" + order.getOrderNumber() + " (" + order.getCategoryName() + ")")
                .build());
    }

    @Transactional
    public void releaseEscrowToEditor(Order order, String reason) {
        if ("RELEASED".equalsIgnoreCase(order.getPaymentStatus())
                || "REFUNDED".equalsIgnoreCase(order.getPaymentStatus())) {
            return;
        }
        double gross = round2(order.getTotalPrice() != null ? order.getTotalPrice() : 0.0);
        double fee = order.getPlatformFee() != null ? round2(order.getPlatformFee()) : round2(gross * PLATFORM_FEE_RATE);
        double net = order.getEditorNetAmount() != null ? round2(order.getEditorNetAmount()) : round2(gross - fee);

        order.setPaymentStatus("RELEASED");
        order.setPlatformFee(fee);
        order.setEditorNetAmount(net);
        order.setEscrowReleasedAt(LocalDateTime.now());
        order.setAutoApproveAt(null);

        String edName = order.getAssignedEditorName();
        walletTransactionRepository.save(WalletTransaction.builder()
                .userEmail(order.getCustomerEmail())
                .editorName(edName)
                .orderNumber(order.getOrderNumber())
                .type("ESCROW_RELEASE")
                .amount(net)
                .description(reason + " • Released ₹" + Math.round(net) + " to " + (edName != null ? edName : "Editor")
                        + " (Gross ₹" + Math.round(gross) + " - Fee ₹" + Math.round(fee) + ")")
                .build());

        if (fee > 0) {
            walletTransactionRepository.save(WalletTransaction.builder()
                    .editorName(edName)
                    .orderNumber(order.getOrderNumber())
                    .type("COMMISSION")
                    .amount(fee)
                    .description("EditGo 10% platform commission from #" + order.getOrderNumber())
                    .build());
        }
    }

    @Transactional
    public void refundEscrowToClient(Order order, String reason) {
        if ("REFUNDED".equalsIgnoreCase(order.getPaymentStatus())
                || "RELEASED".equalsIgnoreCase(order.getPaymentStatus())) {
            return;
        }
        String email = order.getCustomerEmail() != null ? order.getCustomerEmail().trim().toLowerCase() : "";
        double amount = round2(order.getTotalPrice() != null ? order.getTotalPrice() : 0.0);

        Double balanceAfter = null;
        if (!email.isEmpty()) {
            User user = userRepository.findByEmailIgnoreCase(email).orElse(null);
            if (user != null) {
                double current = round2(user.getWalletBalance() != null ? user.getWalletBalance() : 0.0);
                double next = round2(current + amount);
                user.setWalletBalance(next);
                userRepository.save(user);
                balanceAfter = next;
            }
        }

        order.setPaymentStatus("REFUNDED");
        order.setAutoApproveAt(null);

        walletTransactionRepository.save(WalletTransaction.builder()
                .userEmail(email)
                .editorName(order.getAssignedEditorName())
                .orderNumber(order.getOrderNumber())
                .type("REFUND")
                .amount(amount)
                .balanceAfter(balanceAfter)
                .description(reason + " • Refunded ₹" + Math.round(amount) + " for #" + order.getOrderNumber())
                .build());
    }

    public Map<String, Object> getEditorWalletSummary(String editorName) {
        String cleanName = editorName != null ? editorName.trim() : "";
        List<Order> orders = orderRepository.findByAssignedEditorNameOrderByCreatedAtDesc(cleanName);
        List<Payout> payouts = payoutRepository.findByEditorNameOrderByCreatedAtDesc(cleanName);

        double releasedGross = 0.0;
        double releasedNet = 0.0;
        double releasedFees = 0.0;
        double escrowHeldGross = 0.0;
        double escrowHeldNet = 0.0;
        double disputedAmount = 0.0;

        for (Order o : orders) {
            double price = o.getTotalPrice() != null ? o.getTotalPrice() : 0.0;
            String paySt = o.getPaymentStatus() != null ? o.getPaymentStatus().toUpperCase() : "";

            if (o.getStatus() == OrderStatus.COMPLETED || "RELEASED".equals(paySt)) {
                double net = o.getEditorNetAmount() != null ? o.getEditorNetAmount() : price;
                double fee = o.getPlatformFee() != null ? o.getPlatformFee() : 0.0;
                releasedGross += price;
                releasedNet += net;
                releasedFees += fee;
            } else if ("DISPUTED".equals(paySt)) {
                disputedAmount += price;
            } else if (o.getStatus() != OrderStatus.CANCELLED && !"REFUNDED".equals(paySt)) {
                double fee = o.getPlatformFee() != null ? o.getPlatformFee() : round2(price * PLATFORM_FEE_RATE);
                double net = o.getEditorNetAmount() != null ? o.getEditorNetAmount() : round2(price - fee);
                escrowHeldGross += price;
                escrowHeldNet += net;
            }
        }

        double totalWithdrawn = payouts.stream()
                .mapToDouble(p -> p.getAmount() != null ? p.getAmount() : 0.0)
                .sum();
        double availableBalance = round2(Math.max(0.0, releasedNet - totalWithdrawn));

        List<WalletTransaction> txns = walletTransactionRepository.findByEditorNameIgnoreCaseOrderByCreatedAtDesc(cleanName);

        Map<String, Object> res = new LinkedHashMap<>();
        res.put("editorName", cleanName);
        res.put("availableBalance", availableBalance);
        res.put("releasedGross", round2(releasedGross));
        res.put("releasedNet", round2(releasedNet));
        res.put("totalPlatformFee", round2(releasedFees));
        res.put("totalWithdrawn", round2(totalWithdrawn));
        res.put("escrowHeldGross", round2(escrowHeldGross));
        res.put("escrowHeldNet", round2(escrowHeldNet));
        res.put("disputedAmount", round2(disputedAmount));
        res.put("platformFeePercent", (int) Math.round(PLATFORM_FEE_RATE * 100));
        res.put("transactions", txns);
        return res;
    }

    @Transactional
    public void recordWithdrawalTransaction(String editorName, double amount, String upiId, String txnRef) {
        walletTransactionRepository.save(WalletTransaction.builder()
                .editorName(editorName)
                .type("PAYOUT_WITHDRAWAL")
                .amount(-round2(amount))
                .description("UPI withdrawal ₹" + Math.round(amount) + " to " + upiId + " (" + txnRef + ")")
                .build());
    }
}
