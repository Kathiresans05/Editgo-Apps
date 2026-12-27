package com.editgo.backend.controller;

import com.editgo.backend.dto.ProjectRequest;
import com.editgo.backend.dto.ProjectResponse;
import com.editgo.backend.service.ProjectService;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/projects")
@RequiredArgsConstructor
public class ProjectController {

    private final ProjectService projectService;
    
    @PostMapping
    public ResponseEntity<ProjectResponse> createProject(
            @RequestBody ProjectRequest request, 
            Authentication authentication) {
        
        // authentication.getName() returns the email from the JWT Token
        return ResponseEntity.ok(projectService.createProject(request, authentication.getName()));
    }
    
    @GetMapping
    public ResponseEntity<List<ProjectResponse>> getUserProjects(Authentication authentication) {
        return ResponseEntity.ok(projectService.getUserProjects(authentication.getName()));
    }
}
