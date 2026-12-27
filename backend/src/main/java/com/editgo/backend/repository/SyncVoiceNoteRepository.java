package com.editgo.backend.repository;

import com.editgo.backend.model.SyncVoiceNoteEntity;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface SyncVoiceNoteRepository extends JpaRepository<SyncVoiceNoteEntity, String> {
    List<SyncVoiceNoteEntity> findByOrderNumberOrderByCreatedAtAsc(String orderNumber);
}
