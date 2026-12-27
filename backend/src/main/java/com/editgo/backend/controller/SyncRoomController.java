package com.editgo.backend.controller;

import com.editgo.backend.model.Order;
import com.editgo.backend.model.SyncVoiceNoteEntity;
import com.editgo.backend.repository.OrderRepository;
import com.editgo.backend.repository.SyncVoiceNoteRepository;
import com.editgo.backend.websocket.EditGoWebSocketHandler;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDateTime;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;

@RestController
@RequestMapping("/api/orders/{orderNumber}/sync-room")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class SyncRoomController {

    private final OrderRepository orderRepository;
    private final SyncVoiceNoteRepository syncVoiceNoteRepository;
    private final EditGoWebSocketHandler webSocketHandler;

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class TimestampVoiceNote {
        private String id;
        private int timestampSecond;
        private String timecodeFormatted;
        private String speakerName;
        private String speakerRole;
        private int durationSeconds;
        private String transcription;
        private String audioVoiceUrl;
        private boolean isResolved;
        private LocalDateTime createdAt;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class LiveReaction {
        private String id;
        private String emoji;
        private String senderName;
        private String senderRole;
        private int timestampSecond;
        private long sentAtEpoch;
    }

    @Data
    @Builder
    @NoArgsConstructor
    @AllArgsConstructor
    public static class SyncRoomState {
        private String orderNumber;
        private String videoTitle;
        private int durationSeconds;
        private long currentPlayheadMs;
        private boolean isPlaying;
        private String controllerRole;
        private String liveStreamStatus; // IDLE, REQUESTED, LIVE, DECLINED
        private String requestedByRole;
        private String requestedByName;
        private String draftVideoUrl;
        private String mainVideoFilename;
        private List<String> activeParticipants;
        private List<TimestampVoiceNote> voiceNotes;
        private List<LiveReaction> reactions;
    }

    private final Map<String, SyncRoomState> rooms = new ConcurrentHashMap<>();

    private SyncRoomState getOrCreateRoom(String orderNumber) {
        return rooms.computeIfAbsent(orderNumber, ord -> {
            Optional<Order> orderOpt = orderRepository.findByOrderNumber(ord);
            String title = orderOpt.map(o -> o.getCategoryName() + " • #" + o.getOrderNumber()).orElse("EditGo Sync Session #" + ord);
            int dur = orderOpt.map(o -> o.getVideoDurationSeconds() != null && o.getVideoDurationSeconds() > 0 ? o.getVideoDurationSeconds() : 45).orElse(45);
            String editor = orderOpt.map(o -> o.getAssignedEditorName() != null ? o.getAssignedEditorName() : "Assigned Editor").orElse("Assigned Editor");
            String customer = orderOpt.map(o -> o.getCustomerName() != null && !o.getCustomerName().isBlank() ? o.getCustomerName() : "Client").orElse("Client");

            List<TimestampVoiceNote> initialNotes = new ArrayList<>();
            List<SyncVoiceNoteEntity> persisted = syncVoiceNoteRepository.findByOrderNumberOrderByCreatedAtAsc(ord);
            for (SyncVoiceNoteEntity e : persisted) {
                if (e.getAudioVoiceUrl() == null || e.getAudioVoiceUrl().isBlank()) continue;
                initialNotes.add(TimestampVoiceNote.builder()
                        .id(e.getId())
                        .timestampSecond(e.getTimestampSecond())
                        .timecodeFormatted(e.getTimecodeFormatted())
                        .speakerName(e.getSpeakerName())
                        .speakerRole(e.getSpeakerRole())
                        .durationSeconds(e.getDurationSeconds())
                        .transcription(e.getTranscription())
                        .audioVoiceUrl(e.getAudioVoiceUrl())
                        .isResolved(e.isResolved())
                        .createdAt(e.getCreatedAt())
                        .build());
            }

            return SyncRoomState.builder()
                    .orderNumber(ord)
                    .videoTitle(title)
                    .durationSeconds(dur)
                    .currentPlayheadMs(0)
                    .isPlaying(false)
                    .controllerRole("EDITOR")
                    .liveStreamStatus("IDLE")
                    .requestedByRole("")
                    .requestedByName("")
                    .draftVideoUrl(orderOpt.map(o -> o.getDraftVideoUrl() != null ? o.getDraftVideoUrl() : "").orElse(""))
                    .mainVideoFilename(orderOpt.map(o -> o.getMainVideoFilename() != null ? o.getMainVideoFilename() : "").orElse(""))
                    .activeParticipants(new ArrayList<>(List.of(editor + " (Editor)", customer + " (Client)")))
                    .voiceNotes(initialNotes)
                    .reactions(new ArrayList<>())
                    .build();
        });
    }

    @GetMapping
    public ResponseEntity<SyncRoomState> getRoom(@PathVariable String orderNumber) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        orderRepository.findByOrderNumber(orderNumber).ifPresent(o -> {
            room.setDraftVideoUrl(o.getDraftVideoUrl() != null ? o.getDraftVideoUrl() : "");
            room.setMainVideoFilename(o.getMainVideoFilename() != null ? o.getMainVideoFilename() : "");
            if (o.getVideoDurationSeconds() != null && o.getVideoDurationSeconds() > 0) {
                room.setDurationSeconds(o.getVideoDurationSeconds());
            }
        });
        return ResponseEntity.ok(room);
    }

    @PostMapping("/playhead")
    public ResponseEntity<SyncRoomState> updatePlayhead(
            @PathVariable String orderNumber,
            @RequestBody Map<String, Object> body
    ) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        if (body.containsKey("currentPlayheadMs") && body.get("currentPlayheadMs") instanceof Number n) {
            room.setCurrentPlayheadMs(n.longValue());
        }
        if (body.containsKey("isPlaying") && body.get("isPlaying") instanceof Boolean b) {
            room.setPlaying(b);
        }
        if (body.containsKey("controllerRole") && body.get("controllerRole") != null) {
            room.setControllerRole(body.get("controllerRole").toString());
        }
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_STATE", room);
        return ResponseEntity.ok(room);
    }

    @PostMapping("/reaction")
    public ResponseEntity<LiveReaction> sendReaction(
            @PathVariable String orderNumber,
            @RequestBody Map<String, String> body
    ) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        LiveReaction rx = LiveReaction.builder()
                .id(UUID.randomUUID().toString())
                .emoji(body.getOrDefault("emoji", "🔥"))
                .senderName(body.getOrDefault("senderName", "Participant"))
                .senderRole(body.getOrDefault("senderRole", "EDITOR"))
                .timestampSecond((int) (room.getCurrentPlayheadMs() / 1000))
                .sentAtEpoch(System.currentTimeMillis())
                .build();
        room.getReactions().add(rx);
        if (room.getReactions().size() > 20) {
            room.getReactions().remove(0);
        }
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_REACTION", rx);
        return ResponseEntity.ok(rx);
    }

    @PostMapping("/voice-notes")
    public ResponseEntity<TimestampVoiceNote> addVoiceNote(
            @PathVariable String orderNumber,
            @RequestBody Map<String, Object> body
    ) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        int sec = body.get("timestampSecond") instanceof Number n ? n.intValue() : (int) (room.getCurrentPlayheadMs() / 1000);
        String formatted = String.format("00:%02d", sec);

        TimestampVoiceNote vn = TimestampVoiceNote.builder()
                .id(UUID.randomUUID().toString())
                .timestampSecond(sec)
                .timecodeFormatted((String) body.getOrDefault("timecodeFormatted", formatted))
                .speakerName((String) body.getOrDefault("speakerName", "Participant"))
                .speakerRole((String) body.getOrDefault("senderRole", (String) body.getOrDefault("speakerRole", "CLIENT")))
                .durationSeconds(body.get("durationSeconds") instanceof Number n ? n.intValue() : 4)
                .transcription((String) body.getOrDefault("transcription", "Voice note annotation at " + formatted))
                .audioVoiceUrl((String) body.getOrDefault("audioVoiceUrl", ""))
                .isResolved(false)
                .createdAt(LocalDateTime.now())
                .build();

        syncVoiceNoteRepository.save(SyncVoiceNoteEntity.builder()
                .id(vn.getId())
                .orderNumber(orderNumber)
                .timestampSecond(vn.getTimestampSecond())
                .timecodeFormatted(vn.getTimecodeFormatted())
                .speakerName(vn.getSpeakerName())
                .speakerRole(vn.getSpeakerRole())
                .durationSeconds(vn.getDurationSeconds())
                .transcription(vn.getTranscription())
                .audioVoiceUrl(vn.getAudioVoiceUrl())
                .isResolved(false)
                .createdAt(vn.getCreatedAt())
                .build());

        room.getVoiceNotes().add(vn);
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_VOICE_NOTE", vn);
        return ResponseEntity.ok(vn);
    }

    @PutMapping("/voice-notes/{id}/resolve")
    public ResponseEntity<Map<String, Object>> resolveVoiceNote(
            @PathVariable String orderNumber,
            @PathVariable String id
    ) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        boolean found = false;
        boolean newStatus = false;
        for (TimestampVoiceNote vn : room.getVoiceNotes()) {
            if (vn.getId().equals(id)) {
                vn.setResolved(!vn.isResolved());
                found = true;
                newStatus = vn.isResolved();
                break;
            }
        }
        final boolean resolvedState = newStatus;
        syncVoiceNoteRepository.findById(id).ifPresent(entity -> {
            entity.setResolved(resolvedState);
            syncVoiceNoteRepository.save(entity);
        });
        Map<String, Object> result = Map.of("success", found, "isResolved", newStatus, "id", id);
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_VOICE_RESOLVED", result);
        return ResponseEntity.ok(result);
    }

    @PostMapping("/request-live")
    public ResponseEntity<SyncRoomState> requestLive(
            @PathVariable String orderNumber,
            @RequestBody(required = false) Map<String, String> body
    ) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        String role = body != null ? body.getOrDefault("role", "EDITOR") : "EDITOR";
        String name = body != null ? body.getOrDefault("name", role.equals("EDITOR") ? "Editor" : "Client") : "Participant";
        room.setLiveStreamStatus("REQUESTED");
        room.setRequestedByRole(role);
        room.setRequestedByName(name);
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_STATE", room);
        return ResponseEntity.ok(room);
    }

    @PostMapping("/accept-live")
    public ResponseEntity<SyncRoomState> acceptLive(
            @PathVariable String orderNumber,
            @RequestBody(required = false) Map<String, String> body
    ) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        room.setLiveStreamStatus("LIVE");
        if (body != null && body.get("controllerRole") != null) {
            room.setControllerRole(body.get("controllerRole"));
        }
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_STATE", room);
        return ResponseEntity.ok(room);
    }

    @PostMapping("/decline-live")
    public ResponseEntity<SyncRoomState> declineLive(@PathVariable String orderNumber) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        room.setLiveStreamStatus("DECLINED");
        room.setPlaying(false);
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_STATE", room);
        return ResponseEntity.ok(room);
    }

    @PostMapping("/end-live")
    public ResponseEntity<SyncRoomState> endLive(@PathVariable String orderNumber) {
        SyncRoomState room = getOrCreateRoom(orderNumber);
        room.setLiveStreamStatus("IDLE");
        room.setRequestedByRole("");
        room.setRequestedByName("");
        room.setPlaying(false);
        webSocketHandler.broadcastSyncEvent(orderNumber, "SYNC_STATE", room);
        return ResponseEntity.ok(room);
    }
}
