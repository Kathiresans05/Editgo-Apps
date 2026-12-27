package com.editgo.backend.controller;

import com.editgo.backend.model.ChatMessage;
import com.editgo.backend.repository.ChatMessageRepository;
import com.editgo.backend.repository.OrderRepository;
import com.editgo.backend.websocket.EditGoWebSocketHandler;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/orders/{orderNumber}/messages")
@RequiredArgsConstructor
@CrossOrigin(origins = "*")
public class ChatController {

    private final ChatMessageRepository chatMessageRepository;
    private final OrderRepository orderRepository;
    private final EditGoWebSocketHandler webSocketHandler;

    @GetMapping
    public ResponseEntity<List<ChatMessage>> getMessages(@PathVariable String orderNumber) {
        List<ChatMessage> list = chatMessageRepository.findByOrderNumberOrderByCreatedAtAsc(orderNumber);
        if (list.isEmpty()) {
            String editorName = orderRepository.findByOrderNumber(orderNumber)
                    .map(o -> o.getAssignedEditorName() != null && !o.getAssignedEditorName().isBlank()
                            ? o.getAssignedEditorName()
                            : "EditGo Studio")
                    .orElse("EditGo Studio");
            ChatMessage welcome = ChatMessage.builder()
                    .orderNumber(orderNumber)
                    .senderType("EDITOR")
                    .senderName(editorName)
                    .messageText("Vanakkam! Video file received. Let me know if you have specific font or music preferences!")
                    .build();
            chatMessageRepository.save(welcome);
            list = List.of(welcome);
        }
        return ResponseEntity.ok(list);
    }

    @PostMapping
    public ResponseEntity<ChatMessage> sendMessage(
            @PathVariable String orderNumber,
            @RequestBody Map<String, String> body
    ) {
        ChatMessage message = ChatMessage.builder()
                .orderNumber(orderNumber)
                .senderType(body.getOrDefault("senderType", "CUSTOMER"))
                .senderName(body.getOrDefault("senderName", "Customer"))
                .messageText(body.get("messageText"))
                .audioUrl(body.get("audioUrl"))
                .mediaUrl(body.get("mediaUrl"))
                .build();
        ChatMessage saved = chatMessageRepository.save(message);
        webSocketHandler.broadcastChatMessage(orderNumber, saved);
        return ResponseEntity.ok(saved);
    }
}