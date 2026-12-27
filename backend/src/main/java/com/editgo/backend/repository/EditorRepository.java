package com.editgo.backend.repository;

import com.editgo.backend.model.Editor;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface EditorRepository extends JpaRepository<Editor, Long> {
    List<Editor> findByIsOnlineTrue();
    List<Editor> findByIsOnlineTrueAndKycStatus(String kycStatus);
    List<Editor> findByKycStatus(String kycStatus);
    Optional<Editor> findByName(String name);
}
