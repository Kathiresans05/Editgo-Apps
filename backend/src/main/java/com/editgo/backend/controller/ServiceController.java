package com.editgo.backend.controller;

import com.editgo.backend.model.EditService;
import com.editgo.backend.repository.EditServiceRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;

@RestController
@RequestMapping("/api/services")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class ServiceController {

    private final EditServiceRepository editServiceRepository;

    @GetMapping
    public ResponseEntity<List<EditService>> getActiveServices() {
        return ResponseEntity.ok(editServiceRepository.findByIsActiveTrueOrderByIdAsc());
    }
}
