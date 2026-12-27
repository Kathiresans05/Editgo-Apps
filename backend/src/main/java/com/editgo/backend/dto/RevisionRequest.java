package com.editgo.backend.dto;

import lombok.Data;

@Data
public class RevisionRequest {
    private String timestampMarker;
    private String revisionNotes;
}
