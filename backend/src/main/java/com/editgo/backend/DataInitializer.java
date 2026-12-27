package com.editgo.backend;

import com.editgo.backend.model.EditService;
import com.editgo.backend.model.Product;
import com.editgo.backend.model.PromoCode;
import com.editgo.backend.model.Role;
import com.editgo.backend.model.User;
import com.editgo.backend.repository.*;
import org.springframework.boot.CommandLineRunner;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import java.util.List;
import java.util.Map;
import java.util.Set;

@Component
public class DataInitializer implements CommandLineRunner {

    private final ProductRepository productRepository;
    private final EditorRepository editorRepository;
    private final PromoCodeRepository promoCodeRepository;
    private final EditServiceRepository editServiceRepository;
    private final OrderRepository orderRepository;
    private final PayoutRepository payoutRepository;
    private final UserRepository userRepository;
    private final SyncVoiceNoteRepository syncVoiceNoteRepository;
    private final PasswordEncoder passwordEncoder;

    public DataInitializer(
            ProductRepository productRepository,
            EditorRepository editorRepository,
            PromoCodeRepository promoCodeRepository,
            EditServiceRepository editServiceRepository,
            OrderRepository orderRepository,
            PayoutRepository payoutRepository,
            UserRepository userRepository,
            SyncVoiceNoteRepository syncVoiceNoteRepository,
            PasswordEncoder passwordEncoder
    ) {
        this.productRepository = productRepository;
        this.editorRepository = editorRepository;
        this.promoCodeRepository = promoCodeRepository;
        this.editServiceRepository = editServiceRepository;
        this.orderRepository = orderRepository;
        this.payoutRepository = payoutRepository;
        this.userRepository = userRepository;
        this.syncVoiceNoteRepository = syncVoiceNoteRepository;
        this.passwordEncoder = passwordEncoder;
    }

    @Override
    public void run(String... args) {
        System.out.println(">>> CLEANING MOCKUP USERS & EDITORS >>>");

        // Remove legacy seeded mockup accounts (keep all real registered accounts & Admin)
        Set<String> legacyMockEmails = Set.of(
                "priya.client@editgo.in",
                "aravind@editgo.in",
                "priya.editor@editgo.in",
                "vignesh@editgo.in",
                "sanjay@editgo.in",
                "divya@editgo.in"
        );
        userRepository.findAll().stream()
                .filter(u -> u.getEmail() != null && legacyMockEmails.contains(u.getEmail().toLowerCase()))
                .forEach(userRepository::delete);

        // Keep ONLY editors that correspond to a real ROLE_EDITOR user account
        Set<String> realEditorNames = userRepository.findAll().stream()
                .filter(u -> u.getRole() == Role.ROLE_EDITOR && u.getName() != null)
                .map(u -> u.getName().trim().toLowerCase())
                .collect(java.util.stream.Collectors.toSet());
        editorRepository.findAll().stream()
                .filter(ed -> ed.getName() == null || !realEditorNames.contains(ed.getName().trim().toLowerCase()))
                .forEach(editorRepository::delete);

        // Remove legacy unowned mockup orders & mockup payouts with no customer email
        orderRepository.findAll().stream()
                .filter(o -> o.getCustomerEmail() == null || o.getCustomerEmail().trim().isEmpty())
                .forEach(orderRepository::delete);

        payoutRepository.findAll().stream()
                .filter(p -> p.getEditorName() == null || !realEditorNames.contains(p.getEditorName().trim().toLowerCase()))
                .forEach(payoutRepository::delete);

        // Remove legacy mock Watch Party voice notes that have no real recorded audio file
        syncVoiceNoteRepository.findAll().stream()
                .filter(vn -> vn.getAudioVoiceUrl() == null || vn.getAudioVoiceUrl().trim().isEmpty())
                .forEach(syncVoiceNoteRepository::delete);

        // Ensure real Admin console account exists
        if (userRepository.findByEmail("admin@editgo.in").isEmpty()) {
            userRepository.save(User.builder()
                    .name("EditGo Admin")
                    .email("admin@editgo.in")
                    .password(passwordEncoder.encode("admin123"))
                    .role(Role.ROLE_ADMIN)
                    .build());
        }

        List<EditService> requiredServices = List.of(
                EditService.builder().title("Insta Reels").basePrice(25).minPrice(25).maxPrice(65).maxDurationSeconds(180).etaMinutes(18).iconName("phone_iphone").bgColorHex("0xFFF9C80E").fgColorHex("0xFF5D1049").imageUrl("/api/media/image/cat_reels.jpg").isActive(true).build(),
                EditService.builder().title("YT Shorts").basePrice(49).minPrice(49).maxPrice(149).maxDurationSeconds(180).etaMinutes(20).iconName("play_arrow").bgColorHex("0xFFFCE2BE").fgColorHex("0xFF00897B").imageUrl("/api/media/image/cat_shorts.jpg").isActive(true).build(),
                EditService.builder().title("Cinematic").basePrice(149).minPrice(149).maxPrice(499).maxDurationSeconds(600).etaMinutes(30).iconName("movie_creation").bgColorHex("0xFF00ACA6").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_cinematic.jpg").isActive(true).build(),
                EditService.builder().title("Wedding").basePrice(299).minPrice(299).maxPrice(999).maxDurationSeconds(900).etaMinutes(35).iconName("favorite").bgColorHex("0xFFF4B4CE").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_wedding.jpg").isActive(true).build(),
                EditService.builder().title("Podcasts").basePrice(129).minPrice(129).maxPrice(399).maxDurationSeconds(1800).etaMinutes(25).iconName("mic").bgColorHex("0xFF2CB5E8").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_podcasts.jpg").isActive(true).build(),
                EditService.builder().title("Slow Motion").basePrice(59).minPrice(59).maxPrice(179).maxDurationSeconds(180).etaMinutes(20).iconName("slow_motion").bgColorHex("0xFFF39C12").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_slowmo.jpg").isActive(true).build(),
                EditService.builder().title("Thumbnails").basePrice(49).minPrice(49).maxPrice(149).maxDurationSeconds(60).etaMinutes(15).iconName("image").bgColorHex("0xFF6326DC").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_thumbnails.jpg").isActive(true).build(),
                EditService.builder().title("Social Posters").basePrice(79).minPrice(79).maxPrice(249).maxDurationSeconds(60).etaMinutes(20).iconName("campaign").bgColorHex("0xFFF43F5E").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_posters.png").isActive(true).build(),
                EditService.builder().title("Product Ads").basePrice(149).minPrice(149).maxPrice(499).maxDurationSeconds(180).etaMinutes(25).iconName("shopping_bag").bgColorHex("0xFF0CAF72").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_product_ads.jpg").isActive(true).build(),
                EditService.builder().title("YouTube Vlogs").basePrice(199).minPrice(199).maxPrice(599).maxDurationSeconds(900).etaMinutes(30).iconName("video_camera_back").bgColorHex("0xFF2563EB").fgColorHex("0xFFFFFFFF").imageUrl("/api/media/image/cat_vlogs.png").isActive(true).build(),
                EditService.builder().title("Invites & Cards").basePrice(99).minPrice(99).maxPrice(299).maxDurationSeconds(120).etaMinutes(20).iconName("card_giftcard").bgColorHex("0xFFC4B5FD").fgColorHex("0xFF4C1D95").imageUrl("/api/media/image/cat_invites.png").isActive(true).build(),
                EditService.builder().title("Logo & Intro").basePrice(99).minPrice(99).maxPrice(349).maxDurationSeconds(60).etaMinutes(20).iconName("auto_awesome").bgColorHex("0xFF99F6E4").fgColorHex("0xFF0F5132").imageUrl("/api/media/image/cat_logo_intro.png").isActive(true).build()
        );

        Set<String> existingTitles = editServiceRepository.findAll().stream()
                .map(s -> s.getTitle() != null ? s.getTitle().trim().toLowerCase() : "")
                .collect(java.util.stream.Collectors.toSet());

        for (EditService req : requiredServices) {
            if (!existingTitles.contains(req.getTitle().trim().toLowerCase())) {
                editServiceRepository.save(req);
            }
        }

        Map<String, String> defaultImageByTitle = Map.ofEntries(
                Map.entry("insta reels", "/api/media/image/cat_reels.jpg"),
                Map.entry("yt shorts", "/api/media/image/cat_shorts.jpg"),
                Map.entry("cinematic", "/api/media/image/cat_cinematic.jpg"),
                Map.entry("wedding", "/api/media/image/cat_wedding.jpg"),
                Map.entry("podcasts", "/api/media/image/cat_podcasts.jpg"),
                Map.entry("slow motion", "/api/media/image/cat_slowmo.jpg"),
                Map.entry("thumbnails", "/api/media/image/cat_thumbnails.jpg"),
                Map.entry("social posters", "/api/media/image/cat_posters.png"),
                Map.entry("product ads", "/api/media/image/cat_product_ads.jpg"),
                Map.entry("youtube vlogs", "/api/media/image/cat_vlogs.png"),
                Map.entry("invites & cards", "/api/media/image/cat_invites.png"),
                Map.entry("logo & intro", "/api/media/image/cat_logo_intro.png")
        );

        editServiceRepository.findAll().forEach(svc -> {
                boolean changed = false;
                String t = svc.getTitle() != null ? svc.getTitle().trim().toLowerCase() : "";
                if (svc.getMinPrice() == null) {
                    int defMin = t.contains("insta") ? 25 : (svc.getBasePrice() != null ? svc.getBasePrice() : 49);
                    svc.setMinPrice(defMin);
                    svc.setBasePrice(defMin);
                    changed = true;
                }
                if (svc.getMaxPrice() == null) {
                    int defMax = t.contains("insta") ? 65 : Math.max(svc.getMinPrice() + 40, svc.getMinPrice() * 3);
                    svc.setMaxPrice(defMax);
                    changed = true;
                }
                if (svc.getMaxDurationSeconds() == null) {
                    int defSec = t.contains("podcast") ? 1800 : (t.contains("wedding") || t.contains("vlog") ? 900 : (t.contains("cinematic") ? 600 : 180));
                    svc.setMaxDurationSeconds(defSec);
                    changed = true;
                }
                if ((svc.getImageUrl() == null || svc.getImageUrl().isEmpty()) && defaultImageByTitle.containsKey(t)) {
                    svc.setImageUrl(defaultImageByTitle.get(t));
                    changed = true;
                }
                if (changed) {
                    editServiceRepository.save(svc);
                }
        });

        if (productRepository.count() == 0) {
            productRepository.saveAll(List.of(
                    Product.builder().title("Insta Viral Reel Pack (60s)").price("149").oldPrice("299").offer("50% OFF").iconName("phone_iphone").category("Insta Reels").isDealOfDay(true).isTrending(true).build(),
                    Product.builder().title("Wedding Teaser Cinematic").price("399").oldPrice("799").offer("50% OFF").iconName("favorite").category("Wedding").isDealOfDay(true).isTrending(false).build(),
                    Product.builder().title("YouTube Shorts Kinetic").price("179").oldPrice("299").offer("40% OFF").iconName("play_arrow").category("YT Shorts").isDealOfDay(true).isTrending(true).build(),
                    Product.builder().title("Podcast Micro-Clip Bundle").price("249").oldPrice("449").offer("45% OFF").iconName("mic").category("Podcasts").isDealOfDay(false).isTrending(true).build(),
                    Product.builder().title("Gaming Montage SFX Pro").price("299").oldPrice("499").offer("40% OFF").iconName("videogame_asset").category("Cinematic").isDealOfDay(false).isTrending(true).build()
            ));
        }

        if (promoCodeRepository.count() == 0) {
            promoCodeRepository.saveAll(List.of(
                    PromoCode.builder().code("EDITGO50").discountAmount(50.0).minOrderAmount(150.0).isActive(true).build(),
                    PromoCode.builder().code("FIRST100").discountAmount(100.0).minOrderAmount(250.0).isActive(true).build(),
                    PromoCode.builder().code("VIRAL30").discountAmount(30.0).minOrderAmount(99.0).isActive(true).build()
            ));
        }
    }
}
