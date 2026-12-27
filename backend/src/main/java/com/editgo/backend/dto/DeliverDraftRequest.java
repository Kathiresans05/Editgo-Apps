package com.editgo.backend.dto;

import lombok.Data;

@Data
public class DeliverDraftRequest {
    private String draftVideoUrl;
    private String deliveryNotes;
}
