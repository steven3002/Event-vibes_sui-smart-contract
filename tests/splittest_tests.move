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
}
