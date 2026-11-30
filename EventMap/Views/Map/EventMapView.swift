    import SwiftUI
    import MapKit
    import Supabase



    // ① 地図でイベントを見る画面（旧 CurrentlocationMapView）
    struct EventMapView: View {
        // マップのタブを表示中か(マイページなどにいる間は、追従やピンのアニメーションを止める)
        var isActive = true

        @Environment(LocationManager.self) private var locationManager
        @Environment(EventStore.self) private var eventStore
        @Environment(GatheringMode.self) private var gathering   // 集合モード（GroupModeUI.swift）
        @Environment(AuthManager.self) private var authManager
        // 設定画面の「参加できる範囲を表示」と同じ名前で読む
        @AppStorage("showJoinableRange") private var showJoinableRange = true
            @AppStorage("showGatheringEffect") private var showGatheringEffect = true   // 集合モードの光と振動を出すか


        // 追従は MapKit 標準の .userLocation を使わず、自分でカメラを動かして行う
        // （.userLocation に切り替えると MapKit が勝手に縮尺を変えるため）
        @State private var cameraPosition: MapCameraPosition = .automatic
        @State private var isFollowing = true                // 現在地を追従中か
        @State private var followDistance: Double = EventMapView.homeDistance // 追従中の高さ(m)
        @State private var hasCenteredOnce = false           // 起動後、最初に現在地へ合わせたか
        @State private var selectedEventID: Event.ID?
        @State private var showCreateEvent = false
        @State private var showFarEvents = false //各地のイベントの一覧を出すか
        @State private var lastCamera: MapCamera?
        @State private var cameraTask: Task<Void, Never>?   // 実行中のカメラの動き
        @State private var isReturningHome = false          // 現在地へ戻っている最中
        @State private var savedCamera: MapCamera?          // ピンを押す前のカメラ
        @State private var wasFollowing = false             // ピンを押す前に追従中だったか
        @State private var groundScale: Double?             // 真上から見たとき「画面1ポイント÷カメラの高さ」が地面の何mか
        @State private var certificateEvent: CertificateEvent? //到着時の記念写真画面を開いているイベント   
        @State private var dropInGlowEvent: Event?  // 記念写真の画面を開いている間も光らせる途中参加型のイベント 
        @State private var gatheringEvent:GatheringEvent?   //今「集合中」のイベント
        @State private var openedGathering:GatheringEvent?   //開いている集合画面
        @State private var photoEvents: [PhotoEvent] = []    // 今、思い出の写真を撮れるイベント
        @State private var openedPhotoEvent: PhotoEvent?     // 開いている撮影画面
        @State private var showFilter = false               // フィルター画面を表示中か
        @State private var showNearbyList = false           // 近くのイベント一覧を表示中か    
        @State private var openedCluster: EventCluster?     // 一覧を開いている、まとめたピン
        @State private var openedDropInGuide: Event?        // 開いている途中参加OK型の集合画面
        @State private var showsLocationPopup = false       // 位置情報の警告のポップアップを開いているか
        @AppStorage(PinStyle.storageKey) private var pinStyle: PinStyle = .pin2   // ピンの種類(設定画面で切り替え)
        @State private var searchedPlace: MKMapItem?        // 上の検索バーで選んだ場所(全国のイベントの地図をそこから開く)
        @State private var clusterPickedEvent: Event?       // 一覧で選んだイベント(一覧を閉じたら詳細を開く)

        var body: some View {
            ZStack(alignment: .bottomTrailing) {
                mapLayer


                controlButtons
            }
            // 左下:近くのイベントの一覧を開くボタン(0件のときは全国のイベントへ案内)
            .overlay(alignment: .bottomLeading) {
                nearbyEventsButton
            }
            // 近くにイベントがないとき:画面の真ん中にメッセージ
            .overlay {
                noNearbyEventsMessage
            }
            .animation(.snappy, value: mapEvents.isEmpty)

            // 集合モードの光とカウントダウン（GroupModeUI.swift）
            .gatheringModeOverlay()
            //途中参加型:会場(100m以内)に入ってから、記念写真の画面を閉じるまで光らせる
            .overlay {
            if isDropInGlowing && showGatheringEffect {                    ScreenEdgeGlowView()
                        .transition(.opacity)
                }
            }
                    // 位置情報・カメラが使えないときの、画面のふちの枠(集合モードの光が出ている間は出さない)
            .overlay {
                if !permissionWarnings.isEmpty && !isEdgeGlowShown {
                    PermissionEdgeFrame(isStrong: permissionWarnings.isStrong)
                }
            }

        
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    if !isGatheringShown {
                        EventTypeChips(onOpenFarEvents: { showFarEvents = true })               
                    }
                    // 位置情報・カメラが使えないときの警告の帯(押すと理由と「設定を開く」)
                    if !permissionWarnings.isEmpty {
                        LocationWarningBanner(warnings: permissionWarnings) {
                            showsLocationPopup = true
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    arrivalBadge
                    if eventStore.isLoading {
                        ProgressView()
                            .padding(10)
                            .background(.regularMaterial, in: Capsule())
                    }
                }
                .padding(.top, isGatheringShown ? 80 : 8)
            }
            .animation(.spring, value: permissionWarnings)
                // 集合場所・会場の100m以内に入ったら「到着しました」ボタン(まだ到着していないときだけ)
                .overlay(alignment: .bottom) {
                    arrivalButton
                }
                // 会場に向かっている間:「集合場所まで あと ○m」(100m以内に入ったら「到着しました」に替わる)
                .overlay(alignment: .bottom) {
                    if arrivalButtonEventID == nil {
                        approachBadge
                    }
                }
                
                .animation(.spring, value: arrivalButtonEventID)

                // 到着の記念写真の画面(閉じたら、途中参加型の光を終える)
                .fullScreenCover(item: $certificateEvent, onDismiss: {
                    dropInGlowEvent = nil
                }) { event in
                    ArrivalCertificateView(event: event)
                }
                .animation(.easeInOut(duration: 0.4), value: isDropInGlowing)            
                .task(id: eventStore.arrivalEffectEvent?.id) {
                    guard eventStore.arrivalEffectEvent != nil else { return }
                    try? await Task.sleep(for: .seconds(60))
                    guard !Task.isCancelled else { return }
                    eventStore.arrivalEffectEvent = nil
            }
            // およそ100m動くたびに読み込みを試す(実際の読み込みは300m以上動いたときだけ)
            .task(id: locationKey) {
                if let userLocation = locationManager.userLocation {
                    await eventStore.load(near: userLocation)
                }
            }
            // 起動時、すでに現在地がわかっていればそこへ合わせる
            .onAppear { followUser() }
            // マップのタブに戻ってきたら、現在地に合わせ直す
            .onChange(of: isActive) { _, active in
                if active { followUser() }
            }
            // 現在地が動いたら、追従中ならカメラもついていく
            .onChange(of: followKey) { _, _ in
                followUser()
            }
            // ユーザーが地図を指で動かしたら追従をやめる
            .onChange(of: cameraPosition) { _, newValue in
                if newValue.positionedByUser {
                    isFollowing = false
                    if isReturningHome {          // 戻る途中で触られたら戻るのも中止
                        cameraTask?.cancel()
                        isReturningHome = false
                    }
                }
            }
            // 予約結果やエラーのお知らせ
            .alert(eventStore.message ?? "", isPresented: Binding(
                get: { eventStore.message != nil && selectedEventID == nil && !showCreateEvent && !showFarEvents && !showFilter && !showNearbyList},
                set: { if !$0 { eventStore.message = nil } }
            )) {
                Button("OK", role: .cancel) { }
            }
            .onChange(of: locationManager.authorizationStatus) { _, status in
                // 許可されたら改めて現在地の追従を始める（位置が届いた時点でカメラが動く）
                switch status {
                case .authorizedWhenInUse, .authorizedAlways:
                    isFollowing = true
                    followUser()
                default:
                    break
                }
            }
            // 詳細シートを閉じたら、ピンを押す前の場所に戻る
            .onChange(of: selectedEventID) { _, newValue in
                if newValue == nil {
                    returnToSavedCamera()
                }
            }
            // ピンが選択されたら詳細シートを表示
            .sheet(item: Binding(
                get: { mapEvents.first { $0.id == selectedEventID } },
                set: { if $0 == nil { selectedEventID = nil } }   // 閉じたら選択解除
            )) { event in
                EventDetailView(event: event)
                    .environment(eventStore)
                    .environment(locationManager)
                    .presentationDetents([.medium, .large])
            }
            
            
            // まとめたピンの一覧(選んだら、一覧を閉じてからそのピンへ)
            .sheet(item: $openedCluster, onDismiss: {
                if let event = clusterPickedEvent {
                    clusterPickedEvent = nil
                    selectPin(event)
                }
            }) { cluster in
                ClusterListView(events: cluster.events) { event in
                    clusterPickedEvent = event
                    openedCluster = nil
                }
                .presentationDetents([.medium, .large])
            }
            // 近くのイベント一覧(800m圏内)
            .sheet(isPresented: $showNearbyList) {
                NearbyEventListView()
                    .environment(eventStore)
                    .environment(locationManager)
            }
            // フィルター画面
            .sheet(isPresented: $showFilter) {
                EventFilterView()
                    .environment(eventStore)
                    .presentationDetents([.medium])
            }

            // 「+」でイベント作成画面を表示
            /*
            .sheet(isPresented: $showCreateEvent) {
                // 作成に成功したらシートを閉じてマップに戻る
                CreateEventView(onCreated: { showCreateEvent = false })
                    .environment(eventStore)
                    .environment(locationManager)
                    .environment(authManager)
            }
            */

            //ユーザーが移動したら参加予定の途中参加可能型イベントの会場に着いたかしらべる
            .onChange(of: arrivingKey) {
                if let here = locationManager.userLocation {
                    eventStore.arriveIfNear(here)
                }
            }

            .onChange(of: eventStore.focusedEvent?.id) {
                if let event = eventStore.focusedEvent {
                    showFarEvents = false 
                    showNearbyList = false //一覧から「マップで場所を見る」を押した時も閉じる
                    moveToFocusedEvent(event)
                }
            }


            
            .sheet(isPresented: $showFarEvents, onDismiss: {
                searchedPlace = nil   // 閉じたら、次はメニューから開いたときと同じ状態に戻す
            }) {
                FarEventsView(startCamera: searchedPlaceCamera ?? farEventsStartCamera,
                            initialPlace: searchedPlace)
                .environment(eventStore)
                .environment(locationManager)
            }

            .task {
                while !Task.isCancelled {
                    await checkGathering()
                    try? await Task.sleep(for: .seconds(30))
                }
            }
            // 開催中のイベントの写真の枚数を、1分ごとに読み直す(ピンが少しずつ盛り上がる)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    await eventStore.loadPhotoCounts()
                }
            }

            // 次の集合モードが始まる時刻ぴったりにも確認する(30秒ごとだと最大30秒遅れるため)
            .task(id: eventStore.nextGatheringStart) {
                guard let start = eventStore.nextGatheringStart else { return }
                let wait = start.timeIntervalSinceNow + 1   // サーバーと時計が少しずれても大丈夫なように1秒待つ
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                await checkGathering()
            }

            // 地図に出ているイベントのどれかが集合モードに入る時刻(時間厳守型の開始5分前)や
            // 開始時刻になったら、地図を自動で読み直す
            // (募集の締め切り・開始前の炎 → 開催中の炎 などの表示を最新にするため)
            // 読み直すと次に始まるイベントの時刻に変わるので、また待ち直す
            .task(id: eventStore.nextEventStart) {
                guard let start = eventStore.nextEventStart else { return }
                let wait = start.timeIntervalSinceNow + 1   // サーバーと時計が少しずれても大丈夫なように1秒待つ
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                await eventStore.reload()
            }

            // 定期的に地図を読み直す(ポーリング。中身は下の MapPolling)
            // ピンの詳細を開いている間は休む
            .modifier(MapPolling(eventStore: eventStore, isPaused: { selectedEventID != nil }))

            // 集合中のイベントがあれば、画面の上にバナーを出す
            /*.safeAreaInset(edge: .top) {
                VStack(spacing: 8) {
                    if let gatheringEvent {
                        gatheringBanner(for: gatheringEvent)
                    }
                    // 思い出の写真を撮れるイベントがあれば、撮影画面へのバナーも出す
                    if let photoEvent = photoEvents.first {
                        photoBanner(for: photoEvent)
                    }
                }
            }*/

            // 撮影画面
            .sheet(item: $openedPhotoEvent) { event in
                MemoryCameraView(event: event)
                    .environment(locationManager)
            }
            // 集合画面(全画面)
            // 途中参加OK型の集合画面(全画面)
            .fullScreenCover(item: $openedDropInGuide) { event in
                DropInGuideView(event: event)
                    .environment(locationManager)
                    .environment(eventStore)
            }
            .fullScreenCover(item: $openedGathering) { event in
                GatheringView(event: event)
                    .environment(locationManager)
                    .environment(gathering)
            }

            //通知がタップされたら、集合画面を開く
            .onChange(of: NotificationDelegate.shared.tappedEventID){_,eventID in
                guard let eventID else {return}
                Task{
                    gatheringEvent = try? await JiifooAPI.myGatheringEvent()
                    if let gatheringEvent, gatheringEvent.id == eventID{
                        openedGathering = gatheringEvent
                    }
                NotificationDelegate.shared.tappedEventID = nil //開いたら連絡板を消す    
            }
        }
    }

        // MARK: - 集合モード



        // 自分が集合中のイベントがあるか確認する
        // 始まったら光・振動・カウントダウンを出し、終わったら消す
        private func checkGathering() async {
            let previous = gatheringEvent?.id
            gatheringEvent = try? await JiifooAPI.myGatheringEvent()
            //イベント開催時刻よりも前に会場にいた場合
            if let here = locationManager.userLocation {
                eventStore.arriveIfNear(here)
            }
            // 思い出の写真を撮れるイベント(撮影のバナー用)
            if let list = try? await JiifooAPI.myPhotoEvents() {
                photoEvents = list
            }

            // 集合モードが始まった・終わったとき
            if previous != gatheringEvent?.id {
                if let event = gatheringEvent {
                    gathering.start(title: event.title, meetTime: event.startsAt)   // 突入の演出
                } else {
                    gathering.stop()
                }
                await eventStore.reload()   // 地図を読み直す(終わったイベントを消すため)
            }
        }



        // MARK: - 画面の部品

        // 会場に初めて着いたときに上に出す「会場に到着しました」(× で演出を消す)
        @ViewBuilder
        private var arrivalBadge: some View {
            if let event = eventStore.arrivalEffectEvent {
                HStack(spacing: 10) {
                    Image(systemName: "party.popper.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("会場に到着しました")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(event.title)
                            .font(.subheadline.bold())
                            .lineLimit(1)
                    }
                    Button {
                        eventStore.arrivalEffectEvent = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }



        // 途中参加OK型の集合画面を開けるイベント
        // (参加予定で、開催中のもの。複数あるときは先に終わるもの)
        private func dropInGuideEvent(at now: Date) -> Event? {
            eventStore.joinedEvents
                .filter { $0.joinType == .dropIn && $0.startsAt <= now && now < $0.endsAt }
                .min { $0.endsAt < $1.endsAt }
        }

        // 位置情報とカメラの警告(どちらも問題なければ空)
        private var permissionWarnings: PermissionWarnings {
            PermissionWarnings(location: locationManager.permissionProblem,
                            camera: CameraPermission.shared.problem)
        }

        // 集合モードや途中参加型の光が、画面のふちに出ているか(出ている間は警告の枠を出さない)
        private var isEdgeGlowShown: Bool {
            showGatheringEffect && (gathering.isActive || isDropInGlowing)
        }

        // 集合モードのカウントダウンが上に出ているか(出ている間は、検索バーを隠して下にずらす)
        private var isGatheringShown: Bool {
            gathering.isActive || gatheringEvent != nil
        }

        // 検索バーで選んだ場所を映すカメラ(全国のイベントの地図の、検索で選んだときと同じ高さ)
        private var searchedPlaceCamera: MapCamera? {
            guard let searchedPlace else { return nil }
            return MapCamera(centerCoordinate: searchedPlace.location.coordinate,
                            distance: 20_000, heading: 0, pitch: 0)
        }

        //イベント一覧表示機能用のカメラ
        private var farEventsStartCamera: MapCamera? {
            guard let here = locationManager.userLocation else { return nil }
            return MapCamera(centerCoordinate: here,
            distance: lastCamera?.distance ?? Self.homeDistance,
            heading: 0,
            pitch: 0)
        }

        //地図に表示するイベント（読み込んだイベントかつ「マップ上で場所を見る」ボタンを押したイベント）
        private var mapEvents: [Event] {
            //絞り込みに合致して、現在地から800m以内(参加できる範囲)のイベント
            //参加予定のイベント(自分が主催したものも含む)は、800mより遠くても出す
            //(現在地がまだわからないときは、全部出す)
            let shown = eventStore.filteredEvents.filter { event in
                locationManager.userLocation == nil
                    || eventStore.isJoined(event)
                    || locationManager.isJoinable(event.coordinate)
            }
            guard let focused = eventStore.focusedEvent,
                !shown.contains(where: {$0.id == focused.id }) else {
                    return shown
            }
            return shown + [focused]
        }    
        
        // 地図を動かせる範囲（現在地から800m）とズームアウトの上限
        private var cameraBounds: MapCameraBounds? {
            // 「地図で場所を見る」で遠くのイベントを見ているときと、ピンを選んでいるときは制限しない
            // (範囲の端のピンでも、詳細シートに隠れない位置までカメラをずらせるように)
            guard eventStore.focusedEvent == nil,
                  selectedEventID == nil,
                let here = locationManager.userLocation else { return nil }
            let region = MKCoordinateRegion(center: here,
                                            latitudinalMeters: Self.limitRadius * 2,
                                            longitudinalMeters: Self.limitRadius * 2)
            return MapCameraBounds(centerCoordinateBounds: region,
                                minimumDistance: nil,
                                maximumDistance: Self.maxZoomOutDistance)
        }

        // 地図(中身は EventMapLayer.swift)
        // ピンのまとめの計算や、ピンの大きさの変更は EventMapLayer の中で行う
        private var mapLayer: some View {
            EventMapLayer(cameraPosition: $cameraPosition,
                        selectedEventID: $selectedEventID,
                        bounds: cameraBounds,
                        events: mapEvents,
                        showJoinableRange: showJoinableRange,
                        userLocation: locationManager.userLocation,
                        pinStyle: pinStyle,
                        isActive: isActive,
                        photoCounts: eventStore.photoCounts,
                        onSelectPin: { selectPin($0) },
                        onTapCluster: { openedCluster = $0 },
                        onCameraEnd: { camera, proxy in
                            lastCamera = camera   // カメラの位置だけ記録する(読み込みの基準は現在地)
                            // 真上から見ているときに、画面と地面の縮尺を測っておく(ピンへのズームで使う)
                            if camera.pitch < 1 {
                                measureGroundScale(proxy: proxy, distance: camera.distance)
                            }
                        })
        }

        // 右下のボタン（フィルター・再読み込み・イベント作成・現在地）
        private var controlButtons: some View {
            VStack(spacing: 12) {
                // 集合モード中だけ:集合モード画面を開く
                if let gatheringEvent {
                    // 集合モード画面を開く
                    colorCircleButton(systemName: "flame.fill", color: .orange) {
                        openedGathering = gatheringEvent
                    }
                    .accessibilityLabel("集合モード")

                }
                // 途中参加OK型:参加予定で開催中のイベントがあれば、集合画面を開く(30秒ごとに確かめる)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if let event = dropInGuideEvent(at: context.date) {
                        colorCircleButton(systemName: "flame.fill", color: .orange) {
                            openedDropInGuide = event
                        }
                        .accessibilityLabel("集合モード(途中参加OK)")
                    }
                }
                // 思い出の写真を撮れる時間だけ:撮影画面を開く(会場の外では灰色)
                if let photoEvent = photoEvents.first {
                    colorCircleButton(systemName: "camera.fill",
                                    color: isInVenue(photoEvent) ? .blue : .gray) {
                        openedPhotoEvent = photoEvent
                    }
                                    .accessibilityLabel("思い出カメラ")
                }

                // 位置情報・カメラが使えないときの警告(現在地ボタンのすぐ上)
                if !permissionWarnings.isEmpty {
                    LocationWarningButton(warnings: permissionWarnings, showsPopup: $showsLocationPopup)
                }
                // 現在地ボタン
                circleButton(systemName: (isFollowing || isReturningHome) ? "location.fill" : "location") {
                    backTo2D()
                    eventStore.focusedEvent = nil //「地図で場所を見る」のイベントは消す
                }
            }
            .padding(.trailing, 16)
            .padding(.bottom, 24)
        }
        // 左下の「近くのイベント」ボタン(1件以上あるときだけ)
        // ・現在地がわからないとき、「到着しました」ボタンが出ているときは出さない
        @ViewBuilder
        private var nearbyEventsButton: some View {
            if locationManager.userLocation != nil,
               arrivalButtonEventID == nil,
               !mapEvents.isEmpty {
                NearbyEventsButton(count: mapEvents.count,
                                   onOpenList: { showNearbyList = true })
                    .padding(.leading, 16)
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }

        // 近くにイベントがないときの、画面の真ん中のメッセージ
        // ・最初の読み込みが終わるまで、現在地がわからないとき、集合モード中は出さない
        @ViewBuilder
        private var noNearbyEventsMessage: some View {
            if locationManager.userLocation != nil,
               eventStore.hasLoaded,
               mapEvents.isEmpty,
               !isGatheringShown {
                NoNearbyEventsMessage(isFiltering: eventStore.filter.isActive,
                                      onResetFilter: { withAnimation(.snappy) { eventStore.filter = EventFilter() } },
                                      onOpenFarEvents: { showFarEvents = true })                    
                    .offset(y: -120)   // 真ん中の現在地(青い点)を隠さないよう少し上に
                    .transition(.opacity)
            }
        }



        // 色付きの丸いボタン(集合モード・カメラなど、その時間だけ出すもの)
        private func colorCircleButton(systemName: String, color: Color, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: systemName)
                    .font(.title2)
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(color, in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .shadow(radius: 3)
            }
        }

        // 撮影の会場の中にいるか(カメラのボタンの色に使う)
        private func isInVenue(_ event: PhotoEvent) -> Bool {
            let distance = locationManager.distance(
                to: CLLocationCoordinate2D(latitude: event.latitude, longitude: event.longitude))
            return (distance ?? .infinity) <= MemoryCameraView.venueRadius
        }

        // 丸いボタン1つ分の見た目
        private func circleButton(systemName: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: systemName)
                    .font(.title2)
                    .foregroundStyle(.blue)
                    .frame(width: 50, height: 50)
                    .background(.regularMaterial, in: Circle())
                    .shadow(radius: 3)
            }
        }

        //会場に着いたかを調べる用,10mごとに変化
        private var arrivingKey: String{
            guard let l = locationManager.userLocation else { return "none" }
            return String(format: "%.4f,%.4f", l.latitude, l.longitude)
        }

        // 現在地をおよそ100m単位に丸めた目印。これが変わったら読み込み直す
        private var locationKey: String {
            guard let l = locationManager.userLocation else { return "none" }
            return String(format: "%.3f,%.3f", l.latitude, l.longitude)
        }
        // 撮影画面を開くバナー(会場の外では灰色。開いて写真を見ることはできる)
        private func photoBanner(for event: PhotoEvent) -> some View {
            let distance = locationManager.distance(
                to: CLLocationCoordinate2D(latitude: event.latitude, longitude: event.longitude))
            let isInVenue = (distance ?? .infinity) <= MemoryCameraView.venueRadius
            return Button {
                openedPhotoEvent = event
            } label: {
                HStack {
                    Image(systemName: "camera.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isInVenue ? "思い出カメラ" : "会場から離れています")
                            .font(.caption.bold())
                        Text(event.title)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text("開く")
                        .font(.subheadline.bold())
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(isInVenue ? Color.blue : Color.gray, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal)
            }
        }

        // 「到着しました」ボタンを出す、集合中のイベント
        // (集合場所の100m以内にいて、まだ到着していないときだけ。それ以外は nil)
        private var arrivalTarget: GatheringEvent? {
            guard let event = gatheringEvent,
                event.myStatus != "checked_in",
                let distance = locationManager.distance(to: event.coordinate),
                distance <= GatheringView.checkInRadius else { return nil }
            return event
        }


        // 地図の下に出す「到着しました」ボタン(時間厳守型・途中参加型)
        @ViewBuilder
        private var arrivalButton: some View {
            if let event = arrivalTarget {
                // 時間厳守型
                MapArrivalButton(eventID: event.id) { isFirst in
                    // 初めて到着したときだけ、到着の記念写真の画面を開く
                    if isFirst {
                        certificateEvent = CertificateEvent(event: event, organizerName: await organizerName(of: event.id))
                    }
                    // 到着できたら読み直す(到着済みになるので、ボタンが消える)
                    gatheringEvent = try? await JiifooAPI.myGatheringEvent()
                }
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let event = dropInArrivalTarget {
                // 途中参加型
                MapArrivalButton(eventID: event.id) { isFirst in
                    // 到着済みにする(ボタンが消える)
                    eventStore.didArriveDropIn(event)
                    // 初めて到着したときだけ、到着の記念写真の画面を開く(閉じるまで光らせ続ける)
                    if isFirst {
                        dropInGlowEvent = event
                        certificateEvent = CertificateEvent(event: event, organizerName: await organizerName(of: event.id))
                    }
                }
                .padding(.bottom, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }

        // 会場に向かっている間、地図の下に出す「集合場所まで あと 320m」(押すと集合画面を開く)
        // ・「到着しました」が出る距離(100m)までの残りを出す
        @ViewBuilder
        private var approachBadge: some View {
            if let event = gatheringEvent, event.myStatus != "checked_in",
               let distance = locationManager.distance(to: event.coordinate) {
                // 時間厳守型(集合モード中)
                approachCapsule(label: "集合場所まで",
                                remaining: distance - GatheringView.checkInRadius) {
                    openedGathering = event
                }
            } else if let event = dropInGuideEvent(at: .now), !eventStore.isCheckedIn(event),
                      let distance = locationManager.distance(to: event.coordinate) {
                // 途中参加OK型(開催中)
                approachCapsule(label: "会場まで",
                                remaining: distance - EventStore.venueRadius) {
                    openedDropInGuide = event
                }
            }
        }

        // 「あと ○m」の見た目
            private func approachCapsule(label: String, remaining: Double, action: @escaping () -> Void) -> some View {
                Button(action: action) {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.walk")
                            .foregroundStyle(.orange)
                        Text(label)
                        Text("あと \(formatDistance(max(remaining, 0)))")
                            .fontWeight(.bold)
                            .foregroundStyle(.orange)
                            .monospacedDigit()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 3)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 24)
                .transition(.opacity)
                .accessibilityHint("押すと集合画面を開きます")
            }
        

        // 「到着しました」ボタンを出しているイベントのID(出る・消えるの動きに使う)
        private var arrivalButtonEventID: UUID? {
            arrivalTarget?.id ?? dropInArrivalTarget?.id
        }

        // 途中参加型の光を出すか(会場に入って「到着しました」が出ている間と、記念写真の画面を開いている間)
        private var isDropInGlowing: Bool {
            dropInArrivalTarget != nil || dropInGlowEvent != nil
        }

        // 途中参加型で「到着しました」ボタンを出すイベント(会場の100m以内で、まだ到着していないとき)
        private var dropInArrivalTarget: Event? {
            eventStore.dropInArrivalTarget(near: locationManager.userLocation)
        }

        // イベントの主催者の名前(スタンプに載せる。メンバー一覧から探す)
        private func organizerName(of eventID: UUID) async -> String? {
            let members = (try? await JiifooAPI.eventMembers(eventId: eventID)) ?? []
            return members.first(where: \.isCreator)?.displayName
        }

        // 集合モードのバナー(body が長くなりすぎないよう分けている)
        private func gatheringBanner(for event: GatheringEvent) -> some View {
            Button {
                openedGathering = event
            } label: {
                HStack {
                    Image(systemName: "flame.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("集合モード")
                            .font(.caption.bold())
                        Text(event.title)
                            .font(.subheadline)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text("開く")
                        .font(.subheadline.bold())
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.orange, in: RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal)
            }
        }
        
        // 追従用の目印（およそ10m単位）。これが変わったらカメラを動かす
        // (1m単位だと GPS のぶれでカメラが動き続けて重くなるため)
        private var followKey: String {
            guard let l = locationManager.userLocation else { return "none" }
            return String(format: "%.4f,%.4f", l.latitude, l.longitude)
        }
        
        // ピンを押したとき:詳細を開いて、そのピンへズームする
        private func selectPin(_ event: Event) {
            // 押したときにはもう募集が終わっていた(参加していないイベント)ときだけ知らせて、地図を最新にする
            if !eventStore.isJoined(event) && eventStore.isRecruitmentClosed(event) {
                eventStore.message = "このイベントの募集は終了しました"
                Task { await eventStore.reload() }
                return
            }

            // ピンを押す前のカメラを記録（2回目以降のタップでは上書きしない）
            if savedCamera == nil {
                savedCamera = lastCamera
                wasFollowing = isFollowing
            }

            isFollowing = false   // ピンを見ている間は現在地に引き戻さない
            selectedEventID = event.id
            zoomToEvent(event)
        }

        // MARK: - 現在地の追従

        // 追従中なら、今の高さ(followDistance)のまま現在地を真上から映す
        private func followUser() {
            guard isActive, isFollowing, !isReturningHome,
                let userLocation = locationManager.userLocation else { return }
            let camera = MapCamera(centerCoordinate: userLocation,
                                distance: followDistance,
                                heading: 0,
                                pitch: 0)
            if hasCenteredOnce {
                withAnimation(.easeInOut(duration: 0.5)) {
                    cameraPosition = .camera(camera)
                }
            } else {
                cameraPosition = .camera(camera)   // 起動直後はアニメーションなしで合わせる
                hasCenteredOnce = true
            }
        }



        // MARK: - カメラ

        private let zoomDistance: Double = 800      // 近づく距離(m)
        private let pinScreenRatio: CGFloat = 0.25  // ピンを置きたい位置（上から1/4。下の詳細シートに隠れないように）

        // 地図で見える範囲の半径(m)。イベントの表示範囲(800m)より少し広めにする
        private static let limitRadius: CLLocationDistance = 1000
        // いちばん引いたときのカメラの高さ(m)。半径に合わせて自動で計算する
        // (800mのとき3000mだった比率をそのまま使う)
        static let maxZoomOutDistance: Double = limitRadius * 3.75   // ズームアウトの限度(テスト画面でも使うので private にしない)    
        private static let homeDistance: Double = maxZoomOutDistance   // 現在地ボタンで戻るときの高さ(m)    // ピンを選んだとき：真上から見たまま、ピンへズームする（傾けたり回したりはしない）
        private func zoomToEvent(_ event: Event) {
            cameraTask?.cancel()   // 前の動きを止める
            isReturningHome = false
            let heading = lastCamera?.heading ?? 0   // 今の向きのまま
            withAnimation(.easeInOut(duration: 1.5)) {
                cameraPosition = .camera(zoomCamera(around: event.coordinate, heading: heading))
            }
        }

        // ピンを上から1/4に置くための、中心のずらし量(m)
        // 画面の真ん中から上1/4の位置までのポイント数 × 1ポイントあたりの地面の長さ
        // (まだ測れていないときは仮の値 200m)
        private var currentOffset: Double {
            guard let groundScale else { return 200 }
            let points = Double(UIScreen.main.bounds.height * (0.5 - pinScreenRatio))
            return points * groundScale * zoomDistance
        }

        // 画面の真ん中と、その100ポイント下が、地面で何m離れているかを測る
        // カメラの高さで割っておけば、どの高さでも使える(真上から見たとき、地面の縮尺は高さに比例する)
        private func measureGroundScale(proxy: MapProxy, distance: Double) {
            let screen = UIScreen.main.bounds
            let center = CGPoint(x: screen.midX, y: screen.midY)
            let below = CGPoint(x: screen.midX, y: screen.midY + 100)
            guard distance > 0,
                let a = proxy.convert(center, from: .global),
                let b = proxy.convert(below, from: .global) else { return }
            let meters = CLLocation(latitude: a.latitude, longitude: a.longitude)
                .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
            groundScale = meters / 100 / distance
        }

        // ピンが画面の上側に見えるカメラを作る（向いている方向の手前へ中心をずらす）
        private func zoomCamera(around coordinate: CLLocationCoordinate2D, heading: Double) -> MapCamera {
            let rad = (heading + 180) * .pi / 180
            let dLat = currentOffset * cos(rad) / 111_000
            let dLon = currentOffset * sin(rad) / (111_000 * cos(coordinate.latitude * .pi / 180))
            let center = CLLocationCoordinate2D(latitude: coordinate.latitude + dLat,
                                                longitude: coordinate.longitude + dLon)
            return MapCamera(centerCoordinate: center,
                            distance: zoomDistance,
                            heading: heading,
                            pitch: 0)   // 0 = 真上から見る(2D)
        }

        // 詳細を閉じたとき：ピンを押す前のカメラへ戻る
        private func returnToSavedCamera() {
            guard let saved = savedCamera else { return }
            let follow = wasFollowing
            savedCamera = nil

            cameraTask?.cancel()
            if follow { isReturningHome = true }

            cameraTask = Task { @MainActor in
                withAnimation(.easeInOut(duration: 1.5)) {
                    cameraPosition = .camera(saved)
                }
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled else { return }

                isReturningHome = false
                // 追従中だった場合は、戻った高さのまま追従を再開する（縮尺は変えない）
                if follow {
                    followDistance = saved.distance
                    isFollowing = true
                    followUser()
                }
            }
        }

        //「地図で場所を見る」ボタンを押したイベントの場所へ移動する
        private func moveToFocusedEvent(_ event: Event) {
            cameraTask?.cancel()
            savedCamera = nil
            isFollowing = false
            isReturningHome = false
            withAnimation(.easeInOut(duration: 1.5)) {
                cameraPosition = .camera(MapCamera(centerCoordinate: event.coordinate,
                                                    distance: 1500,
                                                    heading: 0,
                                                    pitch: 0))
            }
        }

        // 現在地ボタン：2D（真上・北が上）に戻して現在地追従へ
        private func backTo2D() {
            cameraTask?.cancel()
            savedCamera = nil      // 詳細を閉じたときの「元に戻る」は使わない
            selectedEventID = nil
            followDistance = Self.homeDistance   // 毎回同じ縮尺で追従する

            if let userLocation = locationManager.userLocation {
                cameraPosition = .camera(MapCamera(centerCoordinate: userLocation,
                                                    distance: Self.homeDistance,
                                                    heading: 0,
                                                    pitch: 0))
            } 
            // ここで .userLocation に切り替えない（切り替えると縮尺が勝手に戻ってしまう）
            isReturningHome = false
            isFollowing = true
            hasCenteredOnce = true
        }
    }


    #Preview {
        EventMapView()
            .environment(LocationManager())
            .environment(EventStore(events: sampleEvents))
            .environment(GatheringMode())
            .environment(AuthManager())
    }
            


    // 地図を定期的に読み直す(ポーリング)
    // 他の人の変化(新しいイベント・参加人数・中止・編集・写真の枚数)をピンに反映するため
    // ・アプリが前に出ている間だけ動く(裏に回ると止まり、戻ると再開する)
    // ・地図の画面を離れると止まる(.task は画面が消えると取り消される)
    // ・isPaused が true の間(ピンの詳細を開いている間)や、読み込み中は1回休む
    // ※ EventMapView の body に直接書くと式が長すぎてコンパイルできないため、別に分けている
    private struct MapPolling: ViewModifier {
        let eventStore: EventStore
        let isPaused: () -> Bool
        static let interval: Double = 45      // 読み直す間隔(秒)

        @Environment(\.scenePhase) private var scenePhase

        func body(content: Content) -> some View {
            content
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(Self.interval))
                        guard !Task.isCancelled else { return }
                        if !isPaused() && !eventStore.isLoading {
                            await eventStore.reload()
                        }
                    }
                }
                // アプリに戻ってきたときは、待たずにすぐ1回読み直す
                .onChange(of: scenePhase) { oldPhase, newPhase in
                    if oldPhase != .active && newPhase == .active {   // 裏から戻るときは inactive を通るため
                        Task { await eventStore.reload() }
                    }
                }
                // 新しいイベントが作られたら、45秒を待たずにすぐ読み直す(Supabase Realtime)
                // ・アプリが前に出ている間だけつなぐ(裏に回ると切れて、戻るとつなぎ直す)
                // ・通知を取りこぼしても、上の45秒ごとの読み直しで追いつく
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    let channel = supabase.channel("map-new-events")
                    let inserts = channel.postgresChange(
                        InsertAction.self,
                        schema: "public",
                        table: "events"
                    )
                    try? await channel.subscribeWithError()
                    for await _ in inserts {
                        try? await Task.sleep(for: .seconds(1))   // 保存が落ち着くのを少し待つ
                        guard !Task.isCancelled else { break }
                        if !isPaused() && !eventStore.isLoading {
                            await eventStore.reload()
                        }
                    }
                    await supabase.removeChannel(channel)   // 裏に回ったら切る
                }
        }
    }
