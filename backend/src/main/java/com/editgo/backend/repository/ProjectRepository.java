package com.editgo.backend.repository;

import com.editgo.backend.model.Project;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public interface ProjectRepository extends JpaRepository<Project, Long> {
    
    // Find all projects belonging to a specific user
    List<Project> findAllByUserId(Long userId);
}
