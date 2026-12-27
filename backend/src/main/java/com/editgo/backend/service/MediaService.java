package com.editgo.backend.service;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.core.io.Resource;
import org.springframework.core.io.UrlResource;
import org.springframework.stereotype.Service;
import org.springframework.web.multipart.MultipartFile;
import software.amazon.awssdk.auth.credentials.AwsBasicCredentials;
import software.amazon.awssdk.auth.credentials.StaticCredentialsProvider;
import software.amazon.awssdk.core.ResponseBytes;
import software.amazon.awssdk.core.sync.RequestBody;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.s3.S3Client;
import software.amazon.awssdk.services.s3.S3Configuration;
import software.amazon.awssdk.services.s3.model.*;

import java.io.IOException;
import java.net.MalformedURLException;
import java.net.URI;
import java.nio.file.*;
import java.util.*;

@Service
public class MediaService {

    private final Path uploadDir;
    private final String storageMode;
    private final String s3Bucket;
    private final String s3Region;
    private final String s3Endpoint;
    private final String s3PublicBaseUrl;
    private final S3Client s3Client;

    public MediaService(
            @Value("${storage.local-dir:}") String dirPath,
            @Value("${storage.mode:local}") String storageMode,
            @Value("${storage.s3.bucket:}") String s3Bucket,
            @Value("${storage.s3.region:ap-south-1}") String s3Region,
            @Value("${storage.s3.endpoint:}") String s3Endpoint,
            @Value("${storage.s3.access-key:}") String s3AccessKey,
            @Value("${storage.s3.secret-key:}") String s3SecretKey,
            @Value("${storage.s3.public-base-url:}") String s3PublicBaseUrl
    ) {
        this.uploadDir = Paths.get(dirPath).toAbsolutePath().normalize();
        this.s3Bucket = s3Bucket != null ? s3Bucket.trim() : "";
        this.s3Region = (s3Region != null && !s3Region.isBlank()) ? s3Region.trim() : "ap-south-1";
        this.s3Endpoint = s3Endpoint != null ? s3Endpoint.trim() : "";
        this.s3PublicBaseUrl = s3PublicBaseUrl != null ? s3PublicBaseUrl.trim() : "";

        boolean wantsS3 = "s3".equalsIgnoreCase(storageMode)
                && !this.s3Bucket.isEmpty()
                && s3AccessKey != null && !s3AccessKey.isBlank()
                && s3SecretKey != null && !s3SecretKey.isBlank();

        if (wantsS3) {
            var builder = S3Client.builder()
                    .region(Region.of(this.s3Region))
                    .credentialsProvider(StaticCredentialsProvider.create(
                            AwsBasicCredentials.create(s3AccessKey.trim(), s3SecretKey.trim())
                    ));
            if (!this.s3Endpoint.isEmpty()) {
                builder.endpointOverride(URI.create(this.s3Endpoint))
                        .serviceConfiguration(S3Configuration.builder().pathStyleAccessEnabled(true).build());
            }
            this.s3Client = builder.build();
            this.storageMode = "s3";
        } else {
            this.s3Client = null;
            this.storageMode = "local";
        }

        try {
            Files.createDirectories(this.uploadDir);
        } catch (IOException e) {
            throw new RuntimeException("Could not initialize storage directory", e);
        }
    }

    public boolean isS3Enabled() {
        return "s3".equals(storageMode) && s3Client != null;
    }

    public Map<String, Object> getStorageInfo() {
        Map<String, Object> info = new LinkedHashMap<>();
        info.put("mode", storageMode);
        info.put("bucket", s3Bucket);
        info.put("region", s3Region);
        info.put("customEndpointConfigured", !s3Endpoint.isEmpty());
        return info;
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
        long fileSize = file.getSize();
        String contentType = file.getContentType() != null ? file.getContentType() : "application/octet-stream";

        if (isS3Enabled()) {
            PutObjectRequest putReq = PutObjectRequest.builder()
                    .bucket(s3Bucket)
                    .key(storedFileName)
                    .contentType(contentType)
                    .build();
            s3Client.putObject(putReq, RequestBody.fromInputStream(file.getInputStream(), fileSize));
        } else {
            Path targetLocation = this.uploadDir.resolve(storedFileName);
            Files.copy(file.getInputStream(), targetLocation, StandardCopyOption.REPLACE_EXISTING);
        }

        Map<String, Object> result = new HashMap<>();
        result.put("originalName", originalFilename);
        result.put("storedName", storedFileName);
        result.put("fileSize", fileSize);
        result.put("contentType", contentType);
        result.put("storageMode", storageMode);
        result.put("downloadUrl", "/api/media/download/" + storedFileName);
        result.put("streamUrl", "/api/media/stream/" + storedFileName);
        result.put("imageUrl", "/api/media/image/" + storedFileName);
        if (isS3Enabled() && !s3PublicBaseUrl.isEmpty()) {
            String base = s3PublicBaseUrl.endsWith("/")
                    ? s3PublicBaseUrl.substring(0, s3PublicBaseUrl.length() - 1)
                    : s3PublicBaseUrl;
            result.put("cloudUrl", base + "/" + storedFileName);
        }
        return result;
    }

    public Resource loadFileAsResource(String fileName) {
        if (isS3Enabled()) {
            try {
                ResponseBytes<GetObjectResponse> obj = s3Client.getObjectAsBytes(
                        GetObjectRequest.builder().bucket(s3Bucket).key(fileName).build()
                );
                return new ByteArrayResource(obj.asByteArray()) {
                    @Override
                    public String getFilename() {
                        return fileName;
                    }
                };
            } catch (Exception ignored) {
                // Fall back to local bundled assets if object is a legacy local file
            }
        }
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

    public Optional<S3ObjectInfo> headS3Object(String fileName) {
        if (!isS3Enabled()) return Optional.empty();
        try {
            HeadObjectResponse head = s3Client.headObject(
                    HeadObjectRequest.builder().bucket(s3Bucket).key(fileName).build()
            );
            return Optional.of(new S3ObjectInfo(head.contentLength(), head.contentType()));
        } catch (Exception e) {
            return Optional.empty();
        }
    }

    public byte[] readS3Range(String fileName, long start, long end) {
        ResponseBytes<GetObjectResponse> obj = s3Client.getObjectAsBytes(
                GetObjectRequest.builder()
                        .bucket(s3Bucket)
                        .key(fileName)
                        .range("bytes=" + start + "-" + end)
                        .build()
        );
        return obj.asByteArray();
    }

    public record S3ObjectInfo(long contentLength, String contentType) {}
}
