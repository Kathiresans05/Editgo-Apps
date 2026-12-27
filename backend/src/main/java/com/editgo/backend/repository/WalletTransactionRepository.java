package com.editgo.backend.repository;

import com.editgo.backend.model.WalletTransaction;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface WalletTransactionRepository extends JpaRepository<WalletTransaction, Long> {
    List<WalletTransaction> findByUserEmailIgnoreCaseOrderByCreatedAtDesc(String userEmail);
    List<WalletTransaction> findByEditorNameIgnoreCaseOrderByCreatedAtDesc(String editorName);
    List<WalletTransaction> findAllByOrderByCreatedAtDesc();
}
