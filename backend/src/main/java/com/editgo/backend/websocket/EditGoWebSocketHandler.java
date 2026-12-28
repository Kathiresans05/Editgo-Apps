package com.editgo.backend.websocket;

import com.editgo.backend.model.ChatMessage;
import com.editgo.backend.model.Order;
import com.editgo.backend.repository.EditorRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import tools.jackson.core.type.TypeReference;
import tools.jackson.databind.ObjectMapper;

import java.net.URI;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArraySet;

@Component
@RequiredArgsConstructor
public class EditGoWebSocketHandler extends TextWebSocketHandler {

    private final ObjectMapper objectMapper;
    private final EditorRepository editorRepository;
    private final Map<String, Set<WebSocketSession>> orderRooms = new ConcurrentHashMap<>();
    private final Set<WebSocketSession> globalSessions = new CopyOnWriteArraySet<>();

    @Override
    public void afterConnectionEstablished(WebSocketSession session) {
        Map<String, String> params = parseQueryParams(session.getUri());
        String orderNumber = params.getOrDefault("orderNumber", "GLOBAL");
        session.getAttributes().put("orderNumber", orderNumber);
        session.getAttributes().put("role", params.getOrDefault("role", "CLIENT"));
        String editorName = params.getOrDefault("editorName", "").trim();
        if (!editorName.isEmpty()) {
            session.getAttributes().put("editorName", editorName);
        }

        if ("GLOBAL".equalsIgnoreCase(orderNumber) || orderNumber.isBlank()) {
            globalSessions.add(session);
        } else {
            orderRooms.computeIfAbsent(orderNumber, k -> new CopyOnWriteArraySet<>()).add(session);
        }
    }

    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        globalSessions.remove(session);
        String orderNumber = (String) session.getAttributes().get("orderNumber");
        if (orderNumber != null) {
            Set<WebSocketSession> room = orderRooms.get(orderNumber);
            if (room != null) {
                room.remove(session);
                if (room.isEmpty()) {
                    orderRooms.remove(orderNumber);
                }
            }
        }
        String role = String.valueOf(session.getAttributes().getOrDefault("role", ""));
        String edName = String.valueOf(session.getAttributes().getOrDefault("editorName", "")).trim();
        if ("EDITOR".equalsIgnoreCase(role)
                && !edName.isEmpty()
                && "GLOBAL".equalsIgnoreCase(String.valueOf(orderNumber))
                && status != null
                && status.getCode() == CloseStatus.NORMAL.getCode()) {
            boolean stillConnected = globalSessions.stream()
                    .anyMatch(s -> s.isOpen() && edName.equalsIgnoreCase(String.valueOf(s.getAttributes().getOrDefault("editorName", "")).trim()));
            if (!stillConnected) {
                editorRepository.findByName(edName).ifPresent(ed -> {
                    ed.setIsOnline(false);
                    ed.setStatus("OFFLINE");
                    ed.setBusyRate("Offline • App closed");
                    editorRepository.save(ed);
                });
            }
        }
    }

    @Override
    protected void handleTextMessage(WebSocketSession session, TextMessage message) {
        try {
            Map<String, Object> payload = objectMapper.readValue(
                    message.getPayload(),
                    new TypeReference<Map<String, Object>>() {}
            );
            String type = String.valueOf(payload.getOrDefault("type", ""));
            if ("PING".equalsIgnoreCase(type)) {
                sendSafe(session, new TextMessage("{\"type\":\"PONG\"}"));
                return;
            }

            String roomKey = String.valueOf(
                    payload.getOrDefault("orderNumber",
                            session.getAttributes().getOrDefault("orderNumber", ""))
            );
            if (roomKey.isBlank() || "GLOBAL".equalsIgnoreCase(roomKey)) {
                return;
            }

            String serialized = objectMapper.writeValueAsString(payload);
            TextMessage out = new TextMessage(serialized);
            Set<WebSocketSession> peers = orderRooms.get(roomKey);
            if (peers != null) {
                for (WebSocketSession peer : peers) {
                    if (!peer.getId().equals(session.getId()) && peer.isOpen()) {
                        sendSafe(peer, out);
                    }
                }
            }
        } catch (Exception ignored) {
        }
    }

    public void broadcastOrderUpdate(Order order) {
        if (order == null || order.getOrderNumber() == null) return;
        Map<String, Object> event = new LinkedHashMap<>();
        event.put("type", "ORDER_UPDATED");
        event.put("orderNumber", order.getOrderNumber());
        event.put("status", order.getStatus() != null ? order.getStatus().name() : "");
        event.put("order", order);
        broadcastToRoomAndGlobal(order.getOrderNumber(), event);
    }

    public void broadcastChatMessage(String orderNumber, ChatMessage chatMessage) {
        if (orderNumber == null || chatMessage == null) return;
        Map<String, Object> event = new LinkedHashMap<>();
        event.put("type", "CHAT_MESSAGE");
        event.put("orderNumber", orderNumber);
        event.put("message", chatMessage);
        broadcastToRoomAndGlobal(orderNumber, event);
    }

    public void broadcastSyncEvent(String orderNumber, String eventType, Object payload) {
        if (orderNumber == null) return;
        Map<String, Object> event = new LinkedHashMap<>();
        event.put("type", eventType);
        event.put("orderNumber", orderNumber);
        event.put("payload", payload);
        broadcastToRoom(orderNumber, event);
    }

    private void broadcastToRoom(String orderNumber, Map<String, Object> event) {
        Set<WebSocketSession> room = orderRooms.get(orderNumber);
        if (room == null || room.isEmpty()) return;
        try {
            TextMessage msg = new TextMessage(objectMapper.writeValueAsString(event));
            for (WebSocketSession session : room) {
                if (session.isOpen()) {
                    sendSafe(session, msg);
                }
            }
        } catch (Exception ignored) {
        }
    }

    private void broadcastToRoomAndGlobal(String orderNumber, Map<String, Object> event) {
        try {
            TextMessage msg = new TextMessage(objectMapper.writeValueAsString(event));
            Set<WebSocketSession> room = orderRooms.get(orderNumber);
            if (room != null) {
                for (WebSocketSession session : room) {
                    if (session.isOpen()) {
                        sendSafe(session, msg);
                    }
                }
            }
            for (WebSocketSession session : globalSessions) {
                if (session.isOpen()) {
                    sendSafe(session, msg);
                }
            }
        } catch (Exception ignored) {
        }
    }

    private void sendSafe(WebSocketSession session, TextMessage message) {
        synchronized (session) {
            try {
                if (session.isOpen()) {
                    session.sendMessage(message);
                }
            } catch (Exception ignored) {
            }
        }
    }

    private Map<String, String> parseQueryParams(URI uri) {
        Map<String, String> map = new HashMap<>();
        if (uri == null || uri.getQuery() == null) return map;
        for (String pair : uri.getQuery().split("&")) {
            int idx = pair.indexOf('=');
            if (idx > 0) {
                String k = URLDecoder.decode(pair.substring(0, idx), StandardCharsets.UTF_8);
                String v = URLDecoder.decode(pair.substring(idx + 1), StandardCharsets.UTF_8);
                map.put(k, v);
            }
        }
        return map;
    }
}
