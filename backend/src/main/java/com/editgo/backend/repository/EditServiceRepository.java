package com.editgo.backend.repository;

import com.editgo.backend.model.EditService;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface EditServiceRepository extends JpaRepository<EditService, Long> {
    List<EditService> findByIsActiveTrueOrderByIdAsc();
}
