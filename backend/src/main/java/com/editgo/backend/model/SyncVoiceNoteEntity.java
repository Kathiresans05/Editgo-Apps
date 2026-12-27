package com.editgo.backend.model;

import jakarta.persistence.*;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;
import java.time.LocalDateTime;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
@Entity
@Table(name = "sync_voice_notes")
public class SyncVoiceNoteEntity {

    @Id
    private String id;

    @Column(nullable = false)
    private String orderNumber;

    private int timestampSecond;
    private String timecodeFormatted;
    private String speakerName;
    private String speakerRole;
    private int durationSeconds;

    @Column(columnDefinition = "TEXT")
    private String transcription;

    private String audioVoiceUrl;
    private boolean isResolved;
    private LocalDateTime createdAt;
}
