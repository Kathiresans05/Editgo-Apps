package com.editgo.backend.controller;

import com.editgo.backend.service.MediaService;
import lombok.RequiredArgsConstructor;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.core.io.Resource;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/media")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class MediaController {

    private final MediaService mediaService;
    private static final long STREAM_CHUNK_SIZE = 2 * 1024 * 1024;

    @GetMapping("/storage-info")
    public ResponseEntity<Map<String, Object>> storageInfo() {
        return ResponseEntity.ok(mediaService.getStorageInfo());
    }

    @PostMapping(value = "/upload", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<Map<String, Object>> uploadFile(@RequestParam("file") MultipartFile file) {
        try {
            Map<String, Object> result = mediaService.storeFile(file);
            return ResponseEntity.ok(result);
        } catch (IOException e) {
            return ResponseEntity.internalServerError().body(Map.of("error", "Failed to upload file: " + e.getMessage()));
        }
    }

    @GetMapping("/download/{fileName:.+}")
    public ResponseEntity<Resource> downloadFile(@PathVariable String fileName) {
        Resource resource = mediaService.loadFileAsResource(fileName);
        ResponseEntity.BodyBuilder builder = ResponseEntity.ok()
                .contentType(MediaType.APPLICATION_OCTET_STREAM)
                .header(HttpHeaders.ACCEPT_RANGES, "bytes")
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + resource.getFilename() + "\"");
        try {
            long len = resource.contentLength();
            if (len >= 0) {
                builder.contentLength(len);
            }
        } catch (IOException ignored) {}
        return builder.body(resource);
    }

    @GetMapping("/image/{fileName:.+}")
    public ResponseEntity<Resource> serveImage(@PathVariable String fileName) {
        Resource resource = mediaService.loadFileAsResource(fileName);
        MediaType mediaType = MediaTypeFactory.getMediaType(fileName)
                .orElse(MediaType.IMAGE_JPEG);
        return ResponseEntity.ok()
                .contentType(mediaType)
                .cacheControl(CacheControl.noCache())
                .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + resource.getFilename() + "\"")
                .body(resource);
    }

    @GetMapping("/stream/{fileName:.+}")
    public ResponseEntity<Resource> streamVideo(
            @PathVariable String fileName,
            @RequestHeader HttpHeaders headers) throws IOException {
        MediaType mediaType = MediaTypeFactory.getMediaType(fileName)
                .orElse(MediaType.parseMediaType("video/mp4"));

        var s3InfoOpt = mediaService.headS3Object(fileName);
        if (s3InfoOpt.isPresent()) {
            long contentLength = s3InfoOpt.get().contentLength();
            if (s3InfoOpt.get().contentType() != null && !s3InfoOpt.get().contentType().isBlank()) {
                try {
                    mediaType = MediaType.parseMediaType(s3InfoOpt.get().contentType());
                } catch (Exception ignored) {}
            }
            List<HttpRange> ranges = headers.getRange();
            if (ranges.isEmpty()) {
                Resource full = mediaService.loadFileAsResource(fileName);
                return ResponseEntity.ok()
                        .contentType(mediaType)
                        .contentLength(contentLength)
                        .header(HttpHeaders.ACCEPT_RANGES, "bytes")
                        .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + fileName + "\"")
                        .body(full);
            }
            HttpRange range = ranges.get(0);
            long start = range.getRangeStart(contentLength);
            long requestedEnd = range.getRangeEnd(contentLength);
            long end = Math.min(requestedEnd, Math.min(contentLength - 1, start + STREAM_CHUNK_SIZE - 1));
            byte[] chunk = mediaService.readS3Range(fileName, start, end);
            return ResponseEntity.status(HttpStatus.PARTIAL_CONTENT)
                    .contentType(mediaType)
                    .contentLength(chunk.length)
                    .header(HttpHeaders.ACCEPT_RANGES, "bytes")
                    .header(HttpHeaders.CONTENT_RANGE, "bytes " + start + "-" + end + "/" + contentLength)
                    .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + fileName + "\"")
                    .body(new ByteArrayResource(chunk));
        }

        Resource resource = mediaService.loadFileAsResource(fileName);
        long contentLength = resource.contentLength();
        List<HttpRange> ranges = headers.getRange();

        if (ranges.isEmpty()) {
            return ResponseEntity.ok()
                    .contentType(mediaType)
                    .contentLength(contentLength)
                    .header(HttpHeaders.ACCEPT_RANGES, "bytes")
                    .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + resource.getFilename() + "\"")
                    .body(resource);
        }

        HttpRange range = ranges.get(0);
        long start = range.getRangeStart(contentLength);
        long requestedEnd = range.getRangeEnd(contentLength);
        long end = Math.min(requestedEnd, Math.min(contentLength - 1, start + STREAM_CHUNK_SIZE - 1));
        int rangeLength = (int) (end - start + 1);

        byte[] data = new byte[rangeLength];
        try (RandomAccessFile raf = new RandomAccessFile(resource.getFile(), "r")) {
            raf.seek(start);
            raf.readFully(data);
        }

        return ResponseEntity.status(HttpStatus.PARTIAL_CONTENT)
                .contentType(mediaType)
                .contentLength(rangeLength)
                .header(HttpHeaders.ACCEPT_RANGES, "bytes")
                .header(HttpHeaders.CONTENT_RANGE, "bytes " + start + "-" + end + "/" + contentLength)
                .header(HttpHeaders.CONTENT_DISPOSITION, "inline; filename=\"" + resource.getFilename() + "\"")
                .body(new ByteArrayResource(data));
    }
}
