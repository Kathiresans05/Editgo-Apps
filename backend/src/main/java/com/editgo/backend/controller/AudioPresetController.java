package com.editgo.backend.controller;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api/presets")
@CrossOrigin(origins = "*")
public class AudioPresetController {

    @GetMapping("/audio")
    public ResponseEntity<List<Map<String, String>>> getAudioPresets() {
        List<Map<String, String>> presets = List.of(
            Map.of("id", "1", "name", "Viral Phonk Drift Beat", "genre", "Trending Reels", "duration", "30s", "bpm", "138 BPM", "streamUrl", "https://actions.google.com/sounds/v1/sports/skate_roll.ogg"),
            Map.of("id", "2", "name", "Lo-Fi Chill Hop Vibes", "genre", "Aesthetic Vlogs", "duration", "45s", "bpm", "85 BPM", "streamUrl", "https://actions.google.com/sounds/v1/ambiences/coffee_shop.ogg"),
            Map.of("id", "3", "name", "Kinetic Swoosh & Sub Bass Drop", "genre", "SFX / Transitions", "duration", "04s", "bpm", "N/A", "streamUrl", "https://actions.google.com/sounds/v1/cartoon/whoosh.ogg"),
            Map.of("id", "4", "name", "Energetic Tech Synth Wave", "genre", "Tech Explainer", "duration", "60s", "bpm", "124 BPM", "streamUrl", "https://actions.google.com/sounds/v1/science_fiction/futuristic_hum.ogg"),
            Map.of("id", "5", "name", "Cinematic Orchestral Rise", "genre", "Trailer & Intro", "duration", "20s", "bpm", "110 BPM", "streamUrl", "https://actions.google.com/sounds/v1/weather/thunder_crack.ogg")
        );
        return ResponseEntity.ok(presets);
    }
}
