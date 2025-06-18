#[test_only]
module memory::splittest_tests {
    use sui::test_scenario::{Self, Scenario, next_tx, ctx};
    use sui::clock::{Self, Clock};
    use sui::coin::{Self, Coin};
    use sui::sui::SUI;
    use sui::object::{Self, ID, UID};
    use sui::transfer;
    use std::string::{Self, String};
    use std::vector;
    use sui::dynamic_object_field as ofields; // For User object access
    use sui::types::is_one_time_witness; // For checking OTW

    use memory::MEMO::{
        Self,
        Application,
        TagHandlerEvent,
        TagHandlerPhoto,
        Category,
        Profile,
        Event,
        Photo,
        User,
        NewEvent,
        NewImage,
        NewLike,
        SearchResult, // For search tests
        EInvalidTimeParameter,
        EInvalidEventParameters,
        EInvalidEventImageParameter,
        EInsufficentEventFee,
        EInvalidLenTags,
        EEventTimeAhead,
        EInvalidEventState,
        EHasLiked
    };
    use memory::config;

    const USER1: address = @0xA1;
    const USER2: address = @0xA2;

    fun setup_scenario_with_clock(scenario: &mut Scenario, timestamp: u64) {
        clock::create_for_testing(ctx(scenario));
        clock::set_for_testing(scenario.clock_mut(), timestamp);
    }

    fun init_memo(scenario: &mut Scenario, admin: address) {
        next_tx(scenario, admin);
        MEMO::init(ctx(scenario));
    }

    fun create_profile_for_user(scenario: &mut Scenario, user: address, name: vector<u8>, image: vector<u8>, email: vector<u8>) {
        next_tx(scenario, user);
        let app = scenario.take_shared_mut<Application>();
        MEMO::set_profile(
            app,
            string::utf8(name),
            string::utf8(image),
            string::utf8(email),
            ctx(scenario)
        );
        scenario.return_shared(app);
    }

    // Updated to include event_name_tags
    fun create_event_for_user_with_tags(
        scenario: &mut Scenario,
        user: address,
        event_time_offset: u64,
        event_long: u64, event_lat: u64,
        event_name_tags: vector<String> // Added this parameter
    ): ID {
        next_tx(scenario, user);
        let app = scenario.take_shared_mut<Application>();
        let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
        let category_obj = scenario.take_shared_mut<Category>();
        let mut profile = scenario.take_from_sender<Profile>();
        let clock = scenario.clock();
        let fee_coin = coin::mint_for_testing<SUI>(config::get_event_creation_fee(), ctx(scenario));

        let event_time = clock.timestamp_ms() + event_time_offset;

        MEMO::create_event(
            app, &mut profile, tag_handler_event, category_obj,
            event_time, event_long, event_lat,
            string::utf8(b"Test Event Helper"), string::utf8(b"Event Desc Helper"),
            string::utf8(b"ep_h.png"), string::utf8(b"eb_h.png"),
            string::utf8(b"RN_H"), string::utf8(b"RD_H"), string::utf8(b"ri_h.png"),
            event_name_tags, // Use the passed parameter
            string::utf8(b"Community_H"),
            &mut fee_coin, clock, ctx(scenario)
        );

        let emitted_event = scenario.emitted_events<NewEvent>().last();
        let event_id = emitted_event.event_id;

        scenario.return_shared(app);
        scenario.return_shared(tag_handler_event);
        scenario.return_shared(category_obj);
        transfer::public_transfer(profile, user);
        event_id
    }

    // Reusing old create_event_for_user for simplicity if no tags needed for some older tests
    fun create_event_for_user(scenario: &mut Scenario, user: address, event_time_offset: u64, event_long: u64, event_lat: u64): ID {
        create_event_for_user_with_tags(scenario, user, event_time_offset, event_long, event_lat, vector::singleton(string::utf8(b"default_event_tag")))
    }


    fun add_image_to_event(scenario: &mut Scenario, user: address, event_id: ID, image_name: vector<u8>, image_url: vector<u8>, img_long: u64, img_lat: u64, tags: vector<String>): ID {
        next_tx(scenario, user);
        let app = scenario.take_shared_mut<Application>();
        let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
        let tag_handler_photo = scenario.take_shared_mut<TagHandlerPhoto>();
        let clock = scenario.clock();

        MEMO::add_image(
            app, &mut event, tag_handler_photo,
            string::utf8(image_name), string::utf8(image_url),
            img_long, img_lat, tags,
            clock, ctx(scenario)
        );

        let emitted_image_event = scenario.emitted_events<NewImage>().last();
        let image_id = emitted_image_event.image_id;

        scenario.return_shared(app);
        scenario.return_shared(event);
        scenario.return_shared(tag_handler_photo);
        image_id
    }

    #[test]
    fun test_create_event_success() {
        let scenario = test_scenario::begin(USER1);
        let initial_timestamp = 1000;
        setup_scenario_with_clock(&mut scenario, initial_timestamp);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"User One", b"user1.png", b"user1@example.com");

        next_tx(&mut scenario, USER1);
        {
            let app_before_event = scenario.take_shared<Application>();
            let initial_event_count = app_before_event.event_counts;
            scenario.return_shared(app_before_event);

            let profile_before_event = scenario.take_from_sender<Profile>();
            let initial_profile_event_list_len = profile_before_event.event_list.length();
            scenario.return_to_sender(profile_before_event);

            let _event_id = create_event_for_user(&mut scenario, USER1, 10000, 12345, 54321);

            let app_after_event = scenario.take_shared<Application>();
            assert!(app_after_event.event_counts == initial_event_count + 1, 0);
            scenario.return_shared(app_after_event);

            let profile_after_event = scenario.take_from_sender<Profile>();
            assert!(profile_after_event.event_list.length() == initial_profile_event_list_len + 1, 1);
            scenario.return_to_sender(profile_after_event);

            let emitted_event = scenario.emitted_events<NewEvent>().last();
            assert!(emitted_event.creator == USER1, 2);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidTimeParameter)]
    fun test_create_event_fail_invalid_time() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u.png", b"u@e.com");

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
            let category_obj = scenario.take_shared_mut<Category>();
            let mut profile = scenario.take_from_sender<Profile>();
            let clock = scenario.clock();
            let fee_coin = coin::mint_for_testing<SUI>(config::get_event_creation_fee(), ctx(&mut scenario));

            MEMO::create_event(
                app, &mut profile, tag_handler_event, category_obj,
                clock.timestamp_ms() - 1,
                1, 1, string::utf8(b"N"), string::utf8(b"D"), string::utf8(b"ep.png"), string::utf8(b"eb.png"),
                string::utf8(b"RN"), string::utf8(b"RD"), string::utf8(b"ri.png"),
                vector::empty<String>(), string::utf8(b"C"),
                &mut fee_coin, clock, ctx(&mut scenario)
            );
            scenario.return_shared(app);
            scenario.return_shared(tag_handler_event);
            scenario.return_shared(category_obj);
            transfer::public_transfer(profile, USER1);
            coin::destroy_for_testing(fee_coin);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidEventParameters)]
    fun test_create_event_fail_empty_name() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u.png", b"u@e.com");

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
            let category_obj = scenario.take_shared_mut<Category>();
            let mut profile = scenario.take_from_sender<Profile>();
            let clock = scenario.clock();
            let fee_coin = coin::mint_for_testing<SUI>(config::get_event_creation_fee(), ctx(&mut scenario));

            MEMO::create_event(
                app, &mut profile, tag_handler_event, category_obj,
                clock.timestamp_ms() + 100,
                1, 1, string::utf8(b""), string::utf8(b"D"), string::utf8(b"ep.png"), string::utf8(b"eb.png"),
                string::utf8(b"RN"), string::utf8(b"RD"), string::utf8(b"ri.png"),
                vector::empty<String>(), string::utf8(b"C"),
                &mut fee_coin, clock, ctx(&mut scenario)
            );
            scenario.return_shared(app);
            scenario.return_shared(tag_handler_event);
            scenario.return_shared(category_obj);
            transfer::public_transfer(profile, USER1);
            coin::destroy_for_testing(fee_coin);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidEventParameters)]
    fun test_create_event_fail_empty_description() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u.png", b"u@e.com");

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
            let category_obj = scenario.take_shared_mut<Category>();
            let mut profile = scenario.take_from_sender<Profile>();
            let clock = scenario.clock();
            let fee_coin = coin::mint_for_testing<SUI>(config::get_event_creation_fee(), ctx(&mut scenario));

            MEMO::create_event(
                app, &mut profile, tag_handler_event, category_obj,
                clock.timestamp_ms() + 100,
                1, 1, string::utf8(b"Name"), string::utf8(b""), string::utf8(b"ep.png"), string::utf8(b"eb.png"),
                string::utf8(b"RN"), string::utf8(b"RD"), string::utf8(b"ri.png"),
                vector::empty<String>(), string::utf8(b"C"),
                &mut fee_coin, clock, ctx(&mut scenario)
            );
            scenario.return_shared(app);
            scenario.return_shared(tag_handler_event);
            scenario.return_shared(category_obj);
            transfer::public_transfer(profile, USER1);
            coin::destroy_for_testing(fee_coin);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidEventImageParameter)]
    fun test_create_event_fail_empty_profile_image() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u.png", b"u@e.com");

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
            let category_obj = scenario.take_shared_mut<Category>();
            let mut profile = scenario.take_from_sender<Profile>();
            let clock = scenario.clock();
            let fee_coin = coin::mint_for_testing<SUI>(config::get_event_creation_fee(), ctx(&mut scenario));

            MEMO::create_event(
                app, &mut profile, tag_handler_event, category_obj,
                clock.timestamp_ms() + 100,
                1, 1, string::utf8(b"Name"), string::utf8(b"Desc"), string::utf8(b""), string::utf8(b"eb.png"),
                string::utf8(b"RN"), string::utf8(b"RD"), string::utf8(b"ri.png"),
                vector::empty<String>(), string::utf8(b"C"),
                &mut fee_coin, clock, ctx(&mut scenario)
            );
            scenario.return_shared(app);
            scenario.return_shared(tag_handler_event);
            scenario.return_shared(category_obj);
            transfer::public_transfer(profile, USER1);
            coin::destroy_for_testing(fee_coin);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidEventImageParameter)]
    fun test_create_event_fail_empty_banner_image() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u.png", b"u@e.com");

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
            let category_obj = scenario.take_shared_mut<Category>();
            let mut profile = scenario.take_from_sender<Profile>();
            let clock = scenario.clock();
            let fee_coin = coin::mint_for_testing<SUI>(config::get_event_creation_fee(), ctx(&mut scenario));

            MEMO::create_event(
                app, &mut profile, tag_handler_event, category_obj,
                clock.timestamp_ms() + 100,
                1, 1, string::utf8(b"Name"), string::utf8(b"Desc"), string::utf8(b"ep.png"), string::utf8(b""),
                string::utf8(b"RN"), string::utf8(b"RD"), string::utf8(b"ri.png"),
                vector::empty<String>(), string::utf8(b"C"),
                &mut fee_coin, clock, ctx(&mut scenario)
            );
            scenario.return_shared(app);
            scenario.return_shared(tag_handler_event);
            scenario.return_shared(category_obj);
            transfer::public_transfer(profile, USER1);
            coin::destroy_for_testing(fee_coin);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInsufficentEventFee)]
    fun test_create_event_fail_insufficient_fee() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u.png", b"u@e.com");

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let tag_handler_event = scenario.take_shared_mut<TagHandlerEvent>();
            let category_obj = scenario.take_shared_mut<Category>();
            let mut profile = scenario.take_from_sender<Profile>();
            let clock = scenario.clock();

            let insufficient_fee = if config::get_event_creation_fee() > 0 {
                config::get_event_creation_fee() - 1
            } else {
                0
            };
            let fee_coin = coin::mint_for_testing<SUI>(insufficient_fee, ctx(&mut scenario));

            MEMO::create_event(
                app, &mut profile, tag_handler_event, category_obj,
                clock.timestamp_ms() + 100,
                1, 1, string::utf8(b"Name"), string::utf8(b"Desc"), string::utf8(b"ep.png"), string::utf8(b"eb.png"),
                string::utf8(b"RN"), string::utf8(b"RD"), string::utf8(b"ri.png"),
                vector::empty<String>(), string::utf8(b"C"),
                &mut fee_coin, clock, ctx(&mut scenario)
            );
            scenario.return_shared(app);
            scenario.return_shared(tag_handler_event);
            scenario.return_shared(category_obj);
            transfer::public_transfer(profile, USER1);
            coin::destroy_for_testing(fee_coin);
        };
        test_scenario::end(scenario);
    }

    // --- Tests for add_image ---

    // Updated to generate specific number of tags, and more varied names for 8 tags
    fun generate_photo_tags(count: u64): vector<String> {
        let mut tags = vector::empty<String>();
        let mut i = 0;
        while (i < count) {
            let tag_val = if i == 0 { string::utf8(b"tag0") }
                          else if i == 1 { string::utf8(b"tag1") }
                          else if i == 2 { string::utf8(b"tag2") }
                          else if i == 3 { string::utf8(b"tag3") }
                          else if i == 4 { string::utf8(b"tag4") }
                          else if i == 5 { string::utf8(b"tag5") }
                          else if i == 6 { string::utf8(b"tag6") }
                          else { string::utf8(b"tag7") }; // Assuming count is 8 based on config
            tags.push_back(tag_val);
            i = i + 1;
        };
        tags
    }

    // Helper to generate a specific set of 8 tags for photo search tests
    fun photo_tags_set1(): vector<String> {
        vector::pack_8(
            string::utf8(b"alpha"), string::utf8(b"beta"), string::utf8(b"gamma"), string::utf8(b"common1"),
            string::utf8(b"common2"), string::utf8(b"common3"), string::utf8(b"uniqueA"), string::utf8(b"uniqueB")
        )
    }
    fun photo_tags_set2(): vector<String> {
        vector::pack_8(
            string::utf8(b"alpha"), string::utf8(b"beta"), string::utf8(b"delta"), string::utf8(b"common1"),
            string::utf8(b"common2"), string::utf8(b"common4"), string::utf8(b"uniqueC"), string::utf8(b"uniqueD")
        )
    }
     fun photo_tags_set_no_match(): vector<String> {
        vector::pack_8(
            string::utf8(b"zeta"), string::utf8(b"iota"), string::utf8(b"kappa"), string::utf8(b"lambda"),
            string::utf8(b"mu"), string::utf8(b"nu"), string::utf8(b"xi"), string::utf8(b"omicron")
        )
    }


    #[test]
    fun test_add_image_success() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");

        let event_id = create_event_for_user(&mut scenario, USER1, 100, 123, 456);

        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);

        next_tx(&mut scenario, USER1);
        {
            let app_before = scenario.take_shared<Application>();
            let initial_app_image_count = app_before.image_count;
            scenario.return_shared(app_before);

            let event_before = scenario.take_shared_mut_by_id<Event>(event_id);
            let initial_event_image_count = event_before.total_images;
            let event_location = event_before.location;
            scenario.return_shared(event_before);

            let tags = generate_photo_tags(config::get_tag_length()); // Use new helper for 8 tags
            let image_long = event_location.long;
            let image_lat = event_location.lat;

            let _image_id = add_image_to_event(&mut scenario, USER1, event_id, b"My Photo", b"photo.png", image_long, image_lat, tags);

            let app_after = scenario.take_shared<Application>();
            assert!(app_after.image_count == initial_app_image_count + 1, 100);
            scenario.return_shared(app_after);

            let event_after = scenario.take_shared<Event>(event_id);
            assert!(event_after.total_images == initial_event_image_count + 1, 101);

            scenario.return_shared(event_after);
            let event_for_user_check = scenario.take_shared_mut_by_id<Event>(event_id);
            if (ofields::exists_<address>(&event_for_user_check.id, USER1)) {
                 let user_card = ofields::borrow<address, User>(&event_for_user_check.id, USER1);
                 assert!(user_card.submit == 1, 102);
            };
            scenario.return_shared(event_for_user_check);


            let emitted_new_image = scenario.emitted_events<NewImage>().last();
            assert!(emitted_new_image.creator == USER1, 103);
            assert!(emitted_new_image.event_id == event_id, 104);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidLenTags)]
    fun test_add_image_fail_invalid_tag_length() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 123, 456);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);

        let mut invalid_tags = generate_photo_tags(config::get_tag_length() - 1); // One less than required

        add_image_to_event(&mut scenario, USER1, event_id, b"PhotoX", b"photox.png", 123, 456, invalid_tags);

        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EEventTimeAhead)]
    fun test_add_image_fail_event_not_started() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");

        let event_id = create_event_for_user(&mut scenario, USER1, 10000, 123, 456);

        let tags = generate_photo_tags(config::get_tag_length());
        add_image_to_event(&mut scenario, USER1, event_id, b"PhotoY", b"photoy.png", 123, 456, tags);

        test_scenario::end(scenario);
    }

    // --- Tests for like_pic ---

    #[test]
    fun test_like_pic_success() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 10, 20);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);
        let tags = generate_photo_tags(config::get_tag_length());
        let photo_id = add_image_to_event(&mut scenario, USER1, event_id, b"Pic1", b"pic1.png", 10, 20, tags);

        create_profile_for_user(&mut scenario, USER2, b"U2", b"u2.png", b"u2@e.com");

        next_tx(&mut scenario, USER2);
        {
            let app_before = scenario.take_shared<Application>();
            let initial_app_likes = app_before.total_likes;
            scenario.return_shared(app_before);

            let event_before = scenario.take_shared<Event>(event_id);
            let initial_event_likes = event_before.total_likes;
            scenario.return_shared(event_before);

            let photo_before = scenario.take_shared<Photo>(photo_id);
            let initial_photo_likes = photo_before.total_likes;
            scenario.return_shared(photo_before);

            let app = scenario.take_shared_mut<Application>();
            let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
            let mut photo = scenario.take_shared_mut_by_id<Photo>(photo_id);

            MEMO::like_pic(app, &mut event, &mut photo, ctx(&mut scenario));

            let app_after = scenario.take_shared<Application>();
            assert!(app_after.total_likes == initial_app_likes + 1, 200);
            scenario.return_shared(app_after);

            let event_after = scenario.take_shared<Event>(event_id);
            assert!(event_after.total_likes == initial_event_likes + 1, 201);

            let photo_after = scenario.take_shared<Photo>(photo_id);
            assert!(photo_after.total_likes == initial_photo_likes + 1, 202);
            scenario.return_shared(photo_after);

            scenario.return_shared(event_after);
            let event_for_user_check = scenario.take_shared_mut_by_id<Event>(event_id);
            if (ofields::exists_<address>(&event_for_user_check.id, USER2)) {
                let user2_card = ofields::borrow<address, User>(&event_for_user_check.id, USER2);
                assert!(user2_card.vote.contains(&photo_id), 203);
            };
             scenario.return_shared(event_for_user_check);


            let emitted_like = scenario.emitted_events<NewLike>().last();
            assert!(emitted_like.event_id == event_id, 204);
            assert!(emitted_like.image_id == photo_id, 205);
            assert!(emitted_like.like_count == initial_photo_likes + 1, 206);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidEventState)]
    fun test_like_pic_fail_photo_not_in_event() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");
        let event1_id = create_event_for_user(&mut scenario, USER1, 100, 10, 20);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);
        let tags = generate_photo_tags(config::get_tag_length());
        let photo1_id = add_image_to_event(&mut scenario, USER1, event1_id, b"Pic1E1", b"pic1e1.png", 10, 20, tags);

        let event2_id = create_event_for_user(&mut scenario, USER1, 100, 30, 40);

        next_tx(&mut scenario, USER1);
        {
            let app = scenario.take_shared_mut<Application>();
            let mut event2 = scenario.take_shared_mut_by_id<Event>(event2_id);
            let mut photo1 = scenario.take_shared_mut_by_id<Photo>(photo1_id);

            MEMO::like_pic(app, &mut event2, &mut photo1, ctx(&mut scenario));

            scenario.return_shared(app);
            scenario.return_shared(event2);
            scenario.return_shared(photo1);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EHasLiked)]
    fun test_like_pic_fail_already_liked() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 10, 20);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);
        let tags = generate_photo_tags(config::get_tag_length());
        let photo_id = add_image_to_event(&mut scenario, USER1, event_id, b"Pic1", b"pic1.png", 10, 20, tags);

        create_profile_for_user(&mut scenario, USER2, b"U2", b"u2.png", b"u2@e.com");

        next_tx(&mut scenario, USER2);
        {
            let app = scenario.take_shared_mut<Application>();
            let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
            let mut photo = scenario.take_shared_mut_by_id<Photo>(photo_id);
            MEMO::like_pic(app, &mut event, &mut photo, ctx(&mut scenario));
            scenario.return_shared(app);
            scenario.return_shared(event);
            scenario.return_shared(photo);
        };

        next_tx(&mut scenario, USER2);
        {
            let app = scenario.take_shared_mut<Application>();
            let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
            let mut photo = scenario.take_shared_mut_by_id<Photo>(photo_id);
            MEMO::like_pic(app, &mut event, &mut photo, ctx(&mut scenario));

            scenario.return_shared(app);
            scenario.return_shared(event);
            scenario.return_shared(photo);
        };
        test_scenario::end(scenario);
    }

    // --- Tests for search (photos) ---

    #[test]
    fun test_search_photos_success_matching_tags() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1S", b"u1s.png", b"u1s@e.com");

        let event_id = create_event_for_user(&mut scenario, USER1, 100, 100, 200);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);

        let photo1_tags = photo_tags_set1(); // common1, common2, common3, alpha, beta, gamma, uniqueA, uniqueB
        let photo2_tags = photo_tags_set2(); // common1, common2, common4, alpha, beta, delta, uniqueC, uniqueD

        let photo1_id = add_image_to_event(&mut scenario, USER1, event_id, b"P1", b"p1.png", 100, 200, photo1_tags);
        let photo2_id = add_image_to_event(&mut scenario, USER1, event_id, b"P2", b"p2.png", 100, 200, photo2_tags);

        next_tx(&mut scenario, USER1);
        {
            let event = scenario.take_shared<Event>(event_id);
            let tag_handler_photo = scenario.take_shared<TagHandlerPhoto>();

            // Search query: common1, common2, common3, alpha, beta, gamma, searchX, searchY
            let search_tags = vector::pack_8(
                string::utf8(b"common1"), string::utf8(b"common2"), string::utf8(b"common3"),
                string::utf8(b"alpha"), string::utf8(b"beta"), string::utf8(b"gamma"),
                string::utf8(b"searchX"), string::utf8(b"searchY")
            );

            let results = MEMO::search(&event, tag_handler_photo, search_tags);

            // Photo1 matches: common1, common2, common3, alpha, beta, gamma (6 tags)
            // Photo2 matches: common1, common2, alpha, beta (4 tags)
            // CommonFactor is 3. Both should be included. Photo1 should be first.
            assert!(results.ids.length() == 2, 300);
            assert!(results.ids[0] == photo1_id, 301);
            assert!(results.values[0] == 6, 302);
            assert!(results.ids[1] == photo2_id, 303);
            assert!(results.values[1] == 4, 304);


            scenario.return_shared(event);
            scenario.return_shared(tag_handler_photo);
            // results object is dropped
        };
        test_scenario::end(scenario);
    }

    #[test]
    fun test_search_photos_success_no_common_factor_match() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1S", b"u1s.png", b"u1s@e.com");

        let event_id = create_event_for_user(&mut scenario, USER1, 100, 100, 200);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);

        let photo1_tags = photo_tags_set1(); // Has common1, common2, common3 etc.
        let _photo1_id = add_image_to_event(&mut scenario, USER1, event_id, b"P1", b"p1.png", 100, 200, photo1_tags);

        next_tx(&mut scenario, USER1);
        {
            let event = scenario.take_shared<Event>(event_id);
            let tag_handler_photo = scenario.take_shared<TagHandlerPhoto>();
            // Search with tags that have no overlap with photo1_tags
            let search_tags_no_match = photo_tags_set_no_match();

            let results = MEMO::search(&event, tag_handler_photo, search_tags_no_match);

            // Commonality will be 0, which is less than CommonFactor = 3
            assert!(results.ids.is_empty(), 310);
            assert!(results.values.is_empty(), 311);

            scenario.return_shared(event);
            scenario.return_shared(tag_handler_photo);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidLenTags)]
    fun test_search_photos_fail_empty_tags_input() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1S", b"u1s.png", b"u1s@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 100, 200);
        clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);
        // Add a photo so the event is not empty of photos (though not strictly necessary for this error)
        let _ = add_image_to_event(&mut scenario, USER1, event_id, b"P", b"p.png", 1,1, generate_photo_tags(config::get_tag_length()));


        next_tx(&mut scenario, USER1);
        {
            let event = scenario.take_shared<Event>(event_id);
            let tag_handler_photo = scenario.take_shared<TagHandlerPhoto>();
            let empty_tags = vector::empty<String>();
            // This will fail because config::get_tag_length() is 8, and empty_tags.length() is 0
            MEMO::search(&event, tag_handler_photo, empty_tags);

            scenario.return_shared(event);
            scenario.return_shared(tag_handler_photo);
        };
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidLenTags)]
    fun test_search_photos_fail_tags_not_matching_config_length() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1S", b"u1s.png", b"u1s@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 100, 200);
         clock::set_for_testing(scenario.clock_mut(), scenario.clock().timestamp_ms() + 200);
        let _ = add_image_to_event(&mut scenario, USER1, event_id, b"P", b"p.png", 1,1, generate_photo_tags(config::get_tag_length()));

        next_tx(&mut scenario, USER1);
        {
            let event = scenario.take_shared<Event>(event_id);
            let tag_handler_photo = scenario.take_shared<TagHandlerPhoto>();
            // Generate tags with length 2, config is 8
            let short_tags = generate_photo_tags(2);
            MEMO::search(&event, tag_handler_photo, short_tags);

            scenario.return_shared(event);
            scenario.return_shared(tag_handler_photo);
        };
        test_scenario::end(scenario);
    }

    // --- Tests for search_event ---

    #[test]
    fun test_search_event_success_matching_tags() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1SE", b"u1se.png", b"u1se@e.com");
        create_profile_for_user(&mut scenario, USER2, b"U2SE", b"u2se.png", b"u2se@e.com");

        let event1_tags = vector::pack_3(string::utf8(b"live"), string::utf8(b"music"), string::utf8(b"rock"));
        let event1_id = create_event_for_user_with_tags(&mut scenario, USER1, 100, 1, 1, event1_tags);

        let event2_tags = vector::pack_3(string::utf8(b"live"), string::utf8(b"conference"), string::utf8(b"tech"));
        let _event2_id = create_event_for_user_with_tags(&mut scenario, USER2, 100, 2, 2, event2_tags);

        next_tx(&mut scenario, USER1); // Search can be done by anyone
        {
            let tag_handler_event = scenario.take_shared<TagHandlerEvent>();
            // Search for events matching "live" AND "music"
            let search_query_tags = vector::pack_2(string::utf8(b"live"), string::utf8(b"music"));
            let results = MEMO::search_event(tag_handler_event, search_query_tags);

            // Event1 matches "live", "music" (score 2)
            // Event2 matches "live" (score 1)
            // search_event filters results_value[p] < tags.length() (i.e. score < 2 for this query)
            // So only Event1 should remain.
            assert!(results.ids.length() == 1, 400);
            assert!(results.ids[0] == event1_id, 401);
            assert!(results.values[0] == 2, 402); // Score for event1

            scenario.return_shared(tag_handler_event);
        };
        test_scenario::end(scenario);
    }

    #[test]
    fun test_search_event_no_results() {
        let scenario = test_scenario::begin(USER1);
        setup_scenario_with_clock(&mut scenario, 1000);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1SE", b"u1se.png", b"u1se@e.com");
        let event1_tags = vector::pack_3(string::utf8(b"concert"), string::utf8(b"pop"), string::utf8(b"outdoor"));
        let _event1_id = create_event_for_user_with_tags(&mut scenario, USER1, 100, 1, 1, event1_tags);

        next_tx(&mut scenario, USER1);
        {
            let tag_handler_event = scenario.take_shared<TagHandlerEvent>();
            let search_query_tags = vector::pack_2(string::utf8(b"art"), string::utf8(b"gallery"));
            let results = MEMO::search_event(tag_handler_event, search_query_tags);

            assert!(results.ids.is_empty(), 410);
            assert!(results.values.is_empty(), 411);

            scenario.return_shared(tag_handler_event);
        };
        test_scenario::end(scenario);
    }

    #[test]
    fun test_set_profile_success() {
        let scenario = test_scenario::begin(USER1);
        init_memo(&mut scenario, USER1); // Initialize MEMO module

        // Create profile for USER2
        next_tx(&mut scenario, USER2);
        let app = scenario.take_shared_mut<Application>();
        MEMO::set_profile(
            app,
            string::utf8(b"User Two"),
            string::utf8(b"user2.png"),
            string::utf8(b"user2@example.com"),
            ctx(&mut scenario)
        );
        scenario.return_shared(app);

        // Verify profile creation
        next_tx(&mut scenario, USER2); // Need to advance tx for reads
        let app_check = scenario.take_shared<Application>();
        assert!(MEMO::has_created_profile(&app_check, USER2), 0);
        let profile_id = MEMO::get_profile_id_by_address(&app_check, USER2);
        scenario.return_shared(app_check);

        // Check if Profile object exists and was transferred to USER2
        // We expect USER2 to have 1 Profile object.
        let profile_obj_option = test_scenario::try_take_from_address_by_type<Profile>(&mut scenario, USER2);
        assert!(profile_obj_option.is_some(), 1);
        let profile_obj = profile_obj_option.destroy_some(); // destroy_some takes the object
        assert!(profile_obj.id == profile_id, 2); // Verify ID matches
        assert!(profile_obj.name == string::utf8(b"User Two"), 3);
        // Return the profile object to USER2 as it was taken by destroy_some
        transfer::public_transfer(profile_obj, USER2);


        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EProfileCreationConflit)]
    fun test_set_profile_fail_already_exists() {
        let scenario = test_scenario::begin(USER1);
        init_memo(&mut scenario, USER1);

        // Create initial profile for USER1
        create_profile_for_user(&mut scenario, USER1, b"User One Original", b"user1_orig.png", b"user1_orig@example.com");

        // Attempt to create profile again for USER1
        next_tx(&mut scenario, USER1);
        let app = scenario.take_shared_mut<Application>();
        // Keep original profile details to check they are not overwritten if test fails before abort
        let original_profile_id = MEMO::get_profile_id_by_address(&app, USER1);

        MEMO::set_profile(
            app,
            string::utf8(b"User One New Name"), // Different data
            string::utf8(b"user1_new.png"),
            string::utf8(b"user1_new@example.com"),
            ctx(&mut scenario)
        );
        // This part should not be reached if the abort happens as expected.
        // If it is reached, it means the abort did not happen.
        scenario.return_shared(app);


        // If we reach here, the expected abort didn't happen.
        // We should check that the original profile was not altered.
        // This also serves as a check in case the abort mechanism is removed or changed.
        next_tx(&mut scenario, USER1);
        let app_check = scenario.take_shared<Application>();
        let current_profile_id = MEMO::get_profile_id_by_address(&app_check, USER1);
        assert!(current_profile_id == original_profile_id, 10); // Check ID is the same
        scenario.return_shared(app_check);

        let profile_obj_option = test_scenario::try_take_from_address_by_type<Profile>(&mut scenario, USER1);
        assert!(profile_obj_option.is_some(), 11);
        let profile_obj = profile_obj_option.destroy_some();
        assert!(profile_obj.name == string::utf8(b"User One Original"), 12); // Name should be original
        transfer::public_transfer(profile_obj, USER1); // Return the profile

        test_scenario::end(scenario);
    }

    #[test]
    fun test_edit_profile_success() {
        let scenario = test_scenario::begin(USER1);
        init_memo(&mut scenario, USER1);

        // 1. Create initial profile for USER1
        let initial_name = b"User One Original";
        let initial_image = b"user1_orig.png";
        let initial_email = b"user1_orig@example.com";
        create_profile_for_user(&mut scenario, USER1, initial_name, initial_image, initial_email);

        // 2. Define new values
        let new_name_bytes = b"User One Updated";
        let new_image_bytes = b"user1_updated.png";
        let new_email_bytes = b"user1_updated@example.com";

        let new_name = string::utf8(new_name_bytes);
        let new_image = string::utf8(new_image_bytes);
        let new_email = string::utf8(new_email_bytes);

        // 3. Advance tx and take profile
        next_tx(&mut scenario, USER1);
        let mut profile = scenario.take_from_sender<Profile>();

        // 4. Call MEMO::edit_profile
        MEMO::edit_profile(&mut profile, new_name, new_image, new_email);

        // 5. Verify fields are updated
        assert!(profile.name == string::utf8(new_name_bytes), 0);
        assert!(profile.image_url == string::utf8(new_image_bytes), 1);
        assert!(profile.email == string::utf8(new_email_bytes), 2);

        // 6. Return profile to sender
        transfer::public_transfer(profile, USER1);

        // 7. Retrieve and double-check
        next_tx(&mut scenario, USER1); // Advance tx to allow taking object again
        let checked_profile = scenario.take_from_sender<Profile>();
        assert!(checked_profile.name == string::utf8(new_name_bytes), 3);
        assert!(checked_profile.image_url == string::utf8(new_image_bytes), 4);
        assert!(checked_profile.email == string::utf8(new_email_bytes), 5);

        // Return for cleanup
        transfer::public_transfer(checked_profile, USER1);

        test_scenario::end(scenario);
    }

    // Helper function to add multiple images for a user to an event
    fun add_multiple_images_to_event(
        scenario: &mut Scenario,
        user: address,
        event_id: ID,
        count: u64,
        base_name: vector<u8>,
        base_url: vector<u8>,
        img_long: u64,
        img_lat: u64
    ): vector<ID> {
        let mut image_ids = vector::empty<ID>();
        let mut i = 0;
        while (i < count) {
            let image_name = std::string::utf8(base_name);
            // To make names unique if needed, append i, but for test simplicity, may not be required.
            // image_name.append(std::string::utf8(std::bcs::to_bytes(&i)));
            let image_url_str = std::string::utf8(base_url);

            let tags = generate_photo_tags(config::get_tag_length()); // Use existing helper
            let image_id = add_image_to_event(scenario, user, event_id, image_name.into_bytes(), image_url_str.into_bytes(), img_long, img_lat, tags);
            image_ids.push_back(image_id);
            i = i + 1;
        };
        image_ids
    }

    // Helper function to like multiple images
    fun like_multiple_images(
        scenario: &mut Scenario,
        user: address, // The user performing the like action
        event_id: ID,
        photo_ids: &vector<ID>
    ) {
        let mut i = 0;
        while (i < photo_ids.length()) {
            let photo_id = *vector::borrow(photo_ids, i);
            next_tx(scenario, user);
            let app = scenario.take_shared_mut<Application>();
            let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
            let mut photo = scenario.take_shared_mut_by_id<Photo>(photo_id);
            MEMO::like_pic(app, &mut event, &mut photo, ctx(scenario));
            scenario.return_shared(app);
            scenario.return_shared(event);
            scenario.return_shared(photo);
            i = i + 1;
        };
    }

    #[test]
    fun test_claim_nft_success() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 1000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"User One", b"u1.png", b"u1@e.com");
        create_profile_for_user(&mut scenario, USER2, b"User Two", b"u2.png", b"u2@e.com");

        let event_time_offset = 100; // Event starts in 100ms
        let event_id = create_event_for_user(&mut scenario, USER1, event_time_offset, 123, 456);

        // Advance clock to be after event start time for adding images
        clock::set_for_testing(scenario.clock_mut(), current_time + event_time_offset + 50);

        let submit_criteria = config::get_criteria_submit();
        let vote_criteria = config::get_criteria_vote();

        // USER2 adds `submit_criteria` images
        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);

        let user2_image_ids = add_multiple_images_to_event(
            &mut scenario, USER2, event_id, submit_criteria,
            b"user2_pic_", b"u2_pic.png", event_loc_long, event_loc_lat
        );

        // USER2 likes `vote_criteria` of their own images
        // Ensure we only try to like up to the number of images added.
        // This test assumes submit_criteria >= vote_criteria for simplicity of setup, or that USER1 adds images.
        // For this specific test, USER2 likes their own images.
        assert!(user2_image_ids.length() >= vote_criteria, 99); // Pre-condition for this test setup

        let mut images_to_like_ids = vector::empty<ID>();
        let mut k = 0;
        while (k < vote_criteria) {
            images_to_like_ids.push_back(*user2_image_ids.borrow(k));
            k = k + 1;
        };
        like_multiple_images(&mut scenario, USER2, event_id, &images_to_like_ids);

        // USER2 calls MEMO::claim_nft
        next_tx(&mut scenario, USER2);
        let app = scenario.take_shared_mut<Application>();
        let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
        let mut user2_profile = scenario.take_from_sender<Profile>();

        MEMO::claim_nft(app, &mut event, &mut user2_profile, ctx(&mut scenario));

        // Verify ClaimedNft event
        let emitted_claim = scenario.emitted_events<MEMO::ClaimedNft>().last();
        assert!(emitted_claim.event_id == event_id, 0);
        assert!(emitted_claim.recipient == USER2, 1);
        let claimed_poap_id = emitted_claim.poap_id;

        // Verify POAP object transferred to USER2 (by checking if it's there)
        // This requires a way to get the POAP object. We know its ID from the event.
        // The POAP object is a dynamic field on the Event object, but also transferred to the user.
        // For now, we'll check the profile's claimedNft_list and the event's user card.
        let poap_option = test_scenario::try_take_object_by_id<MEMO::POAP>(&mut scenario, claimed_poap_id);
        assert!(poap_option.is_some(), 2);
        let poap = poap_option.destroy_some(); // Take it
        assert!(poap.recipient_address == USER2, 3);
        assert!(poap.event_id == event_id, 4);
        transfer::public_transfer(poap, USER2); // Return it to USER2

        // Verify USER2's User struct in event has has_claimed = true
        let event_after_claim = scenario.take_shared<Event>(event_id);
        let user_card = ofields::borrow<address, User>(&event_after_claim.id, USER2);
        assert!(user_card.has_claimed == true, 5);
        scenario.return_shared(event_after_claim);

        // Verify USER2's Profile has new POAP ID
        assert!(user2_profile.claimedNft_list.contains(&claimed_poap_id), 6);

        scenario.return_shared(app);
        scenario.return_shared(event);
        transfer::public_transfer(user2_profile, USER2);

        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EClaimedNft)]
    fun test_claim_nft_fail_already_claimed() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 2000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"User One", b"u1.png", b"u1@e.com");
        create_profile_for_user(&mut scenario, USER2, b"User Two", b"u2.png", b"u2@e.com");

        let event_time_offset = 100;
        let event_id = create_event_for_user(&mut scenario, USER1, event_time_offset, 789, 101);

        clock::set_for_testing(scenario.clock_mut(), current_time + event_time_offset + 50);

        let submit_criteria = config::get_criteria_submit();
        let vote_criteria = config::get_criteria_vote();

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);

        let user2_image_ids = add_multiple_images_to_event(
            &mut scenario, USER2, event_id, submit_criteria,
            b"user2_pic_ac_", b"u2_pic_ac.png", event_loc_long, event_loc_lat
        );

        let mut images_to_like_ids = vector::empty<ID>();
        let mut k = 0;
        while (k < vote_criteria) {
             // Ensure we are not trying to access out of bounds if submit_criteria < vote_criteria
            if (k < user2_image_ids.length()) {
                images_to_like_ids.push_back(*user2_image_ids.borrow(k));
            } else {
                // This case should ideally not be hit if submit_criteria is reasonably high
                // or other images exist. For this test, break if not enough images by USER2.
                break;
            };
            k = k + 1;
        };
        // Pre-condition for the test: ensure enough images were available and liked.
        assert!(images_to_like_ids.length() == vote_criteria, 100);
        like_multiple_images(&mut scenario, USER2, event_id, &images_to_like_ids);

        // First claim (should be successful)
        next_tx(&mut scenario, USER2);
        let app = scenario.take_shared_mut<Application>();
        let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
        let mut user2_profile = scenario.take_from_sender<Profile>();
        MEMO::claim_nft(app, &mut event, &mut user2_profile, ctx(&mut scenario));
        scenario.return_shared(app);
        scenario.return_shared(event);
        transfer::public_transfer(user2_profile, USER2);


        // Attempt to claim again (should fail)
        next_tx(&mut scenario, USER2);
        let app2 = scenario.take_shared_mut<Application>();
        let mut event2 = scenario.take_shared_mut_by_id<Event>(event_id);
        let mut user2_profile2 = scenario.take_from_sender<Profile>();
        MEMO::claim_nft(app2, &mut event2, &mut user2_profile2, ctx(&mut scenario));

        // Cleanup (won't be reached if aborts as expected)
        scenario.return_shared(app2);
        scenario.return_shared(event2);
        transfer::public_transfer(user2_profile2, USER2);

        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EMeetCriteria)]
    fun test_claim_nft_fail_criteria_submit_not_met() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 3000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");
        create_profile_for_user(&mut scenario, USER2, b"U2", b"u2.png", b"u2@e.com");

        let event_time_offset = 100;
        let event_id = create_event_for_user(&mut scenario, USER1, event_time_offset, 11, 22);

        clock::set_for_testing(scenario.clock_mut(), current_time + event_time_offset + 50);

        let submit_criteria = config::get_criteria_submit();
        let vote_criteria = config::get_criteria_vote();

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);

        // USER2 adds `submit_criteria - 1` images
        if (submit_criteria > 0) { // Ensure we don't go negative if submit_criteria is 0
            add_multiple_images_to_event(
                &mut scenario, USER2, event_id, submit_criteria - 1,
                b"user2_pic_csnm_", b"u2_pic_csnm.png", event_loc_long, event_loc_lat
            );
        };
        // (If submit_criteria is 0, this test might not make sense as is,
        // but current config is 3. The goal is to submit *less* than required.)


        // USER2 likes `vote_criteria` images (from other users, or needs USER1 to add images)
        // For this test to be robust, let's assume USER1 adds some images that USER2 can like.
        let user1_image_ids = add_multiple_images_to_event(
            &mut scenario, USER1, event_id, vote_criteria, // USER1 adds images
            b"user1_pic_csnm_", b"u1_pic_csnm.png", event_loc_long, event_loc_lat
        );
        assert!(user1_image_ids.length() >= vote_criteria, 200); // Ensure USER1 added enough
        like_multiple_images(&mut scenario, USER2, event_id, &user1_image_ids);


        next_tx(&mut scenario, USER2);
        let app = scenario.take_shared_mut<Application>();
        let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
        let mut user2_profile = scenario.take_from_sender<Profile>();

        MEMO::claim_nft(app, &mut event, &mut user2_profile, ctx(&mut scenario));

        // Cleanup (won't be reached)
        scenario.return_shared(app);
        scenario.return_shared(event);
        transfer::public_transfer(user2_profile, USER2);

        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EMeetCriteria)]
    fun test_claim_nft_fail_criteria_vote_not_met() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 4000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"U1", b"u1.png", b"u1@e.com");
        create_profile_for_user(&mut scenario, USER2, b"U2", b"u2.png", b"u2@e.com");

        let event_time_offset = 100;
        let event_id = create_event_for_user(&mut scenario, USER1, event_time_offset, 33, 44);

        clock::set_for_testing(scenario.clock_mut(), current_time + event_time_offset + 50);

        let submit_criteria = config::get_criteria_submit();
        let vote_criteria = config::get_criteria_vote();

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);

        // USER2 adds `submit_criteria` images
        add_multiple_images_to_event(
            &mut scenario, USER2, event_id, submit_criteria,
            b"user2_pic_cvnm_", b"u2_pic_cvnm.png", event_loc_long, event_loc_lat
        );

        // USER2 likes `vote_criteria - 1` images
        // Add some images by USER1 for USER2 to like, to avoid issues with liking own photos if vote_criteria is low
        if (vote_criteria > 0) {
            let user1_image_ids = add_multiple_images_to_event(
                &mut scenario, USER1, event_id, vote_criteria -1, // USER1 adds images for USER2 to like
                b"user1_pic_cvnm_", b"u1_pic_cvnm.png", event_loc_long, event_loc_lat
            );
             // This assertion makes sure USER1 added enough images for USER2 to like `vote_criteria -1` of them
            assert!(user1_image_ids.length() >= vote_criteria -1 , 201);
            if (user1_image_ids.length() > 0) { // Only like if there are images to like
                 like_multiple_images(&mut scenario, USER2, event_id, &user1_image_ids);
            }
        };
         // (If vote_criteria is 0, this test might not make sense. Current config is 3)


        next_tx(&mut scenario, USER2);
        let app = scenario.take_shared_mut<Application>();
        let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
        let mut user2_profile = scenario.take_from_sender<Profile>();

        MEMO::claim_nft(app, &mut event, &mut user2_profile, ctx(&mut scenario));

        // Cleanup (won't be reached)
        scenario.return_shared(app);
        scenario.return_shared(event);
        transfer::public_transfer(user2_profile, USER2);

        test_scenario::end(scenario);
    }

    #[test]
    fun test_claim_nft_success_with_deductions() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 5000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        create_profile_for_user(&mut scenario, USER1, b"User OneD", b"u1d.png", b"u1d@e.com");
        create_profile_for_user(&mut scenario, USER2, b"User TwoD", b"u2d.png", b"u2d@e.com");

        let event_time_offset = 100;
        let event_id = create_event_for_user(&mut scenario, USER1, event_time_offset, 55, 66);

        clock::set_for_testing(scenario.clock_mut(), current_time + event_time_offset + 50);

        let submit_criteria = config::get_criteria_submit(); // S
        let vote_criteria = config::get_criteria_vote();   // V

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);

        // USER2 adds `submit_criteria` (S) images
        let user2_image_ids = add_multiple_images_to_event(
            &mut scenario, USER2, event_id, submit_criteria,
            b"user2_pic_ded_", b"u2_pic_ded.png", event_loc_long, event_loc_lat
        );
        assert!(user2_image_ids.length() == submit_criteria, 300);

        // USER1 adds `vote_criteria` (V) images (or more, just need enough for USER2 to like)
        let user1_image_ids = add_multiple_images_to_event(
            &mut scenario, USER1, event_id, vote_criteria,
            b"user1_pic_ded_", b"u1_pic_ded.png", event_loc_long, event_loc_lat
        );
        assert!(user1_image_ids.length() >= vote_criteria, 301);

        // USER2 likes all S of their own images. `deduct` will be S.
        like_multiple_images(&mut scenario, USER2, event_id, &user2_image_ids);

        // USER2 then likes V of USER1's images.
        // Total votes for USER2's User card will be S (own) + V (others).
        // The `meet_criteria` function will calculate net_vote = (S+V) - S = V.
        // This V must be >= `config::get_criteria_vote()`.
        like_multiple_images(&mut scenario, USER2, event_id, &user1_image_ids);

        // USER2 calls MEMO::claim_nft
        next_tx(&mut scenario, USER2);
        let app = scenario.take_shared_mut<Application>();
        let mut event = scenario.take_shared_mut_by_id<Event>(event_id);
        let mut user2_profile = scenario.take_from_sender<Profile>();

        MEMO::claim_nft(app, &mut event, &mut user2_profile, ctx(&mut scenario));

        // Verifications (similar to test_claim_nft_success)
        let emitted_claim = scenario.emitted_events<MEMO::ClaimedNft>().last();
        assert!(emitted_claim.event_id == event_id, 302);
        assert!(emitted_claim.recipient == USER2, 303);
        let claimed_poap_id = emitted_claim.poap_id;

        let poap_option = test_scenario::try_take_object_by_id<MEMO::POAP>(&mut scenario, claimed_poap_id);
        assert!(poap_option.is_some(), 304);
        let poap = poap_option.destroy_some();
        assert!(poap.recipient_address == USER2, 305);
        transfer::public_transfer(poap, USER2);

        let event_after_claim = scenario.take_shared<Event>(event_id);
        let user_card = ofields::borrow<address, User>(&event_after_claim.id, USER2);
        assert!(user_card.has_claimed == true, 306);
        // Check vote counts if necessary: user_card.vote.length() should be S+V
        // For example: assert!(user_card.vote.length() == submit_criteria + vote_criteria, 307);
        scenario.return_shared(event_after_claim);

        assert!(user2_profile.claimedNft_list.contains(&claimed_poap_id), 308);

        scenario.return_shared(app);
        scenario.return_shared(event);
        transfer::public_transfer(user2_profile, USER2);

        test_scenario::end(scenario);
    }

    // --- Tests for viewEvent range errors ---

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidRange)]
    fun test_view_event_fail_invalid_range_start_equals_end() {
        let scenario = test_scenario::begin(USER1);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1ve", b"u1ve.png", b"u1ve@e.com");
        // Create 1 event
        create_event_for_user(&mut scenario, USER1, 100, 1, 1);

        next_tx(&mut scenario, USER1); // User doesn't matter for view functions
        let app = scenario.take_shared<Application>();
        MEMO::viewEvent(&app, 0, 0); // start_index == end_index
        scenario.return_shared(app);
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidRange)]
    fun test_view_event_fail_invalid_range_start_greater_than_end() {
        let scenario = test_scenario::begin(USER1);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1ve", b"u1ve.png", b"u1ve@e.com");
        // Create 1 event
        create_event_for_user(&mut scenario, USER1, 100, 1, 1);

        next_tx(&mut scenario, USER1);
        let app = scenario.take_shared<Application>();
        MEMO::viewEvent(&app, 1, 0); // start_index > end_index
        scenario.return_shared(app);
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidRange)]
    fun test_view_event_fail_invalid_range_end_out_of_bounds() {
        let scenario = test_scenario::begin(USER1);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1ve", b"u1ve.png", b"u1ve@e.com");
        // Create 1 event
        create_event_for_user(&mut scenario, USER1, 100, 1, 1);

        next_tx(&mut scenario, USER1);
        let app = scenario.take_shared<Application>();
        // app.event_counts is 1. Valid end_index for loop access is 0.
        // To trigger EInvalidRange (app.event_counts >= end_index), end_index must be > app.event_counts.
        // So, if app.event_counts = 1, end_index = 2 should trigger it.
        MEMO::viewEvent(&app, 0, app.event_counts + 1); // end_index > app.event_counts
        scenario.return_shared(app);
        test_scenario::end(scenario);
    }

    // --- Tests for viewPhotos range errors ---

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidRange)]
    fun test_view_photos_fail_invalid_range_start_equals_end() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 6000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1vp", b"u1vp.png", b"u1vp@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 1, 1);
        clock::set_for_testing(scenario.clock_mut(), current_time + 200); // Advance time to add photo

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);

        add_image_to_event(&mut scenario, USER1, event_id, b"p1", b"p1.png", event_loc_long, event_loc_lat, generate_photo_tags(config::get_tag_length()));

        next_tx(&mut scenario, USER1);
        let event = scenario.take_shared<Event>(event_id);
        MEMO::viewPhotos(&event, 0, 0); // start_index == end_index
        scenario.return_shared(event);
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidRange)]
    fun test_view_photos_fail_invalid_range_start_greater_than_end() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 7000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1vp", b"u1vp.png", b"u1vp@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 1, 1);
        clock::set_for_testing(scenario.clock_mut(), current_time + 200);

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);
        add_image_to_event(&mut scenario, USER1, event_id, b"p1", b"p1.png", event_loc_long, event_loc_lat, generate_photo_tags(config::get_tag_length()));

        next_tx(&mut scenario, USER1);
        let event = scenario.take_shared<Event>(event_id);
        MEMO::viewPhotos(&event, 1, 0); // start_index > end_index
        scenario.return_shared(event);
        test_scenario::end(scenario);
    }

    #[test]
    #[expected_failure(abort_code = MEMO::EInvalidRange)]
    fun test_view_photos_fail_invalid_range_end_out_of_bounds() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 8000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);
        create_profile_for_user(&mut scenario, USER1, b"U1vp", b"u1vp.png", b"u1vp@e.com");
        let event_id = create_event_for_user(&mut scenario, USER1, 100, 1, 1);
        clock::set_for_testing(scenario.clock_mut(), current_time + 200);

        let event_obj_for_loc = scenario.take_shared<Event>(event_id);
        let event_loc_long = event_obj_for_loc.location.long;
        let event_loc_lat = event_obj_for_loc.location.lat;
        scenario.return_shared(event_obj_for_loc);
        add_image_to_event(&mut scenario, USER1, event_id, b"p1", b"p1.png", event_loc_long, event_loc_lat, generate_photo_tags(config::get_tag_length()));

        next_tx(&mut scenario, USER1);
        let event = scenario.take_shared<Event>(event_id);
        // event.total_images is 1.
        // To trigger EInvalidRange (event.total_images >= end_index), end_index must be > event.total_images.
        // So, if total_images = 1, end_index = 2 should trigger it.
        MEMO::viewPhotos(&event, 0, event.total_images + 1); // end_index > event.total_images
        scenario.return_shared(event);
        test_scenario::end(scenario);
    }

    #[test]
    fun test_search_event_multiple_matches_varied_scores() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 9000;
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        let USER3: address = @0xA3;

        create_profile_for_user(&mut scenario, USER1, b"U1seM", b"u1sem.png", b"u1sem@e.com");
        create_profile_for_user(&mut scenario, USER2, b"U2seM", b"u2sem.png", b"u2sem@e.com");
        create_profile_for_user(&mut scenario, USER3, b"U3seM", b"u3sem.png", b"u3sem@e.com");
        // User for Event D can be USER1 again or another user. Let's use USER1.

        // Event A: "tech", "conference", "sui" by USER1
        let tags_a = vector::pack_3(string::utf8(b"tech"), string::utf8(b"conference"), string::utf8(b"sui"));
        let event_a_id = create_event_for_user_with_tags(&mut scenario, USER1, 100, 1, 1, tags_a);

        // Event B: "tech", "meetup", "web3" by USER2
        let tags_b = vector::pack_3(string::utf8(b"tech"), string::utf8(b"meetup"), string::utf8(b"web3"));
        let _event_b_id = create_event_for_user_with_tags(&mut scenario, USER2, 100, 2, 2, tags_b);

        // Event C: "conference", "sui", "community" by USER3
        let tags_c = vector::pack_3(string::utf8(b"conference"), string::utf8(b"sui"), string::utf8(b"community"));
        let _event_c_id = create_event_for_user_with_tags(&mut scenario, USER3, 100, 3, 3, tags_c);

        // Event D: "tech", "sui", "workshop" by USER1
        let tags_d = vector::pack_3(string::utf8(b"tech"), string::utf8(b"sui"), string::utf8(b"workshop"));
        let event_d_id = create_event_for_user_with_tags(&mut scenario, USER1, 100, 4, 4, tags_d);

        next_tx(&mut scenario, USER1); // Search can be done by anyone
        let tag_handler_event = scenario.take_shared<TagHandlerEvent>();
        let search_query_tags = vector::pack_2(string::utf8(b"tech"), string::utf8(b"sui"));
        let results = MEMO::search_event(tag_handler_event, search_query_tags);

        // Expected: Event A (score 2), Event D (score 2). Event B (score 1), C (score 1) filtered out.
        // Query tags length is 2. Scores < 2 are dropped.
        assert!(results.ids.length() == 2, 500);
        assert!(results.values.length() == 2, 501);

        // Check if Event A and Event D are present with score 2. Order might vary due to sort.
        let mut found_a = false;
        let mut found_d = false;
        let mut i = 0;
        while (i < results.ids.length()) {
            let current_id = *results.ids.borrow(i);
            let current_score = *results.values.borrow(i);
            assert!(current_score == 2, 502); // All remaining events should have score 2
            if (current_id == event_a_id) { found_a = true; };
            if (current_id == event_d_id) { found_d = true; };
            i = i + 1;
        };
        assert!(found_a && found_d, 503); // Both events must be found

        scenario.return_shared(tag_handler_event);
        test_scenario::end(scenario);
    }

    #[test]
    fun test_search_event_no_match_due_to_score_threshold() {
        let scenario = test_scenario::begin(USER1);
        let current_time = 10000; // Different time to avoid any potential conflicts if tests run in parallel in future
        setup_scenario_with_clock(&mut scenario, current_time);
        init_memo(&mut scenario, USER1);

        let USER3: address = @0xA3; // Ensure USER3 is defined if not globally

        create_profile_for_user(&mut scenario, USER1, b"U1seT", b"u1set.png", b"u1set@e.com");
        create_profile_for_user(&mut scenario, USER2, b"U2seT", b"u2set.png", b"u2set@e.com");
        create_profile_for_user(&mut scenario, USER3, b"U3seT", b"u3set.png", b"u3set@e.com");

        // Event A: "tech", "conference", "sui" by USER1
        let tags_a = vector::pack_3(string::utf8(b"tech"), string::utf8(b"conference"), string::utf8(b"sui"));
        create_event_for_user_with_tags(&mut scenario, USER1, 100, 1, 1, tags_a);

        // Event B: "tech", "meetup", "web3" by USER2
        let tags_b = vector::pack_3(string::utf8(b"tech"), string::utf8(b"meetup"), string::utf8(b"web3"));
        create_event_for_user_with_tags(&mut scenario, USER2, 100, 2, 2, tags_b);

        // Event C: "conference", "sui", "community" by USER3
        let tags_c = vector::pack_3(string::utf8(b"conference"), string::utf8(b"sui"), string::utf8(b"community"));
        create_event_for_user_with_tags(&mut scenario, USER3, 100, 3, 3, tags_c);

        // Event D: "tech", "sui", "workshop" by USER1
        let tags_d = vector::pack_3(string::utf8(b"tech"), string::utf8(b"sui"), string::utf8(b"workshop"));
        create_event_for_user_with_tags(&mut scenario, USER1, 100, 4, 4, tags_d);

        next_tx(&mut scenario, USER1);
        let tag_handler_event = scenario.take_shared<TagHandlerEvent>();
        // Search query: "tech", "sui", "london" (3 tags)
        let search_query_tags = vector::pack_3(string::utf8(b"tech"), string::utf8(b"sui"), string::utf8(b"london"));
        let results = MEMO::search_event(tag_handler_event, search_query_tags);

        // Expected: No events should meet the threshold.
        // Event A score 2, B score 1, C score 1, D score 2. All < 3 (query tags length).
        assert!(results.ids.is_empty(), 600);
        assert!(results.values.is_empty(), 601);

        scenario.return_shared(tag_handler_event);
        test_scenario::end(scenario);
    }
}
