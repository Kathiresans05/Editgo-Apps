package com.editgo.backend.service;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.Resource;
import org.springframework.core.io.UrlResource;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.net.MalformedURLException;
import java.nio.file.*;
import java.util.*;

@Service
public class MediaService {

    private final Path uploadDir;

    public MediaService(@Value("") String dirPath) {
        this.uploadDir = Paths.get(dirPath).toAbsolutePath().normalize();
        try {
            Files.createDirectories(this.uploadDir);
        } catch (IOException e) {
            throw new RuntimeException("Could not initialize storage directory", e);
        }
    }

    public Map<String, Object> storeFile(MultipartFile file) throws IOException {
        if (file.isEmpty()) {
            throw new IllegalArgumentException("Cannot store empty file.");
        }

        String originalFilename = file.getOriginalFilename();
        String extension = "";
        if (originalFilename != null && originalFilename.contains(".")) {
            extension = originalFilename.substring(originalFilename.lastIndexOf("."));
        }

        String storedFileName = UUID.randomUUID().toString() + extension;
        Path targetLocation = this.uploadDir.resolve(storedFileName);

        Files.copy(file.getInputStream(), targetLocation, StandardCopyOption.REPLACE_EXISTING);

        long fileSize = file.getSize();
        String contentType = file.getContentType();

        Map<String, Object> result = new HashMap<>();
        result.put("originalName", originalFilename);
        result.put("storedName", storedFileName);
        result.put("fileSize", fileSize);
        result.put("contentType", contentType);
        result.put("downloadUrl", "/api/media/download/" + storedFileName);
        result.put("streamUrl", "/api/media/stream/" + storedFileName);
        result.put("imageUrl", "/api/media/image/" + storedFileName);

        return result;
    }

    public Resource loadFileAsResource(String fileName) {
        try {
            Path filePath = this.uploadDir.resolve(fileName).normalize();
            Resource resource = new UrlResource(filePath.toUri());
            if (resource.exists()) {
                return resource;
            } else {
                throw new RuntimeException("File not found " + fileName);
            }
        } catch (MalformedURLException ex) {
            throw new RuntimeException("File not found " + fileName, ex);
        }
    }
}