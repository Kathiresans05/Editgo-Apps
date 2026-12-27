package com.editgo.backend.repository;

import com.editgo.backend.model.Payout;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface PayoutRepository extends JpaRepository<Payout, Long> {
    List<Payout> findByEditorNameOrderByCreatedAtDesc(String editorName);
}
