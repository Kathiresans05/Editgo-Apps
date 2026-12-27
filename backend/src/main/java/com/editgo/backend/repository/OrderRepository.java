package com.editgo.backend.repository;

import com.editgo.backend.model.Order;
import com.editgo.backend.model.OrderStatus;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.Optional;
import java.util.List;

@Repository
public interface OrderRepository extends JpaRepository<Order, Long> {
    Optional<Order> findByOrderNumber(String orderNumber);
    List<Order> findAllByOrderByCreatedAtDesc();
    List<Order> findByAssignedEditorNameOrderByCreatedAtDesc(String assignedEditorName);
    List<Order> findByCustomerEmailIgnoreCaseOrderByCreatedAtDesc(String customerEmail);
    List<Order> findByStatus(OrderStatus status);
}
