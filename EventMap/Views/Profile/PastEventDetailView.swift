import SwiftUI

// 過去のイベントの詳細(マイページの「過去に参加したイベント」のスタンプから開く)
// いちばん上に参加スタンプを大きく出し、その下に写真を表示する
//   参加者 → 自分が撮った写真だけ
//   主催者 → 全員分
// ※ 誰の写真が見えるかは Supabase の Storage のルールで決まっている(ここは表示するだけ)
struct PastEventDetailView: View {
    let event: PastEvent

    @State private var photoUserIDs: [UUID] = []
    @State private var myArrivalID: UUID?              // 自分の到着写真があれば自分のID(サムネイルと同じ写真)
    @State private var memberNames: [UUID: String] = [:]
    @State private var isLoading = true
    @State private var viewingUserID: UUID?
    @State private var memoryPaths: [String] = []      // 自分が撮った思い出の写真(古い順)
    @State private var viewingMemoryPath: String?      // 大きく表示している思い出の写真

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        List {
            // 参加スタンプを大きく表示
            Section {
                StampOnPaper(stamp: ParticipationStamp(event: event), padding: 20, cornerRadius: 16)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                LabeledContent("日時") {
                    Text(event.startsAt, format: .dateTime.year().month().day().hour().minute())
                }
                LabeledContent("場所", value: event.placeName)
                LabeledContent("立場", value: event.isCreator ? "主催" : "参加")
            }


            // 思い出の写真(自分だけが見られる)
            Section {
                if isLoading {
                    HStack { ProgressView(); Text("読み込み中…") }
                } else if memoryPaths.isEmpty {
                    Text("このイベントで撮影した写真はありません")
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(memoryPaths, id: \.self) { path in
                            Button {
                                viewingMemoryPath = path
                            } label: {
                                StoredPhotoView(path: path)
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("思い出の写真")
            } footer: {
                Text("自分だけが見られます")
            }


            // 自分の到着写真(全員)
            Section {
                if isLoading {
                    HStack { ProgressView(); Text("読み込み中…") }
                } else if let myArrivalID {
                    StoredPhotoView(path: PhotoStorage.arrivalPath(eventID: event.id, userID: myArrivalID),
                                    contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .frame(height: 320)
                        .listRowInsets(EdgeInsets())
                        .onTapGesture { viewingUserID = myArrivalID }
                } else {
                    Text("到着したときの写真はありません")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("自分の写真")
            } footer: {
                Text(event.isCreator
                     ? "到着したときに撮った写真です"
                     : "到着したときに撮った写真です。主催者も見ることができます")
            }

            // 参加者の到着写真(主催者だけ。自分の写真は入れない)
            if event.isCreator {
                Section {
                    if isLoading {
                        HStack { ProgressView(); Text("読み込み中…") }
                    } else if photoUserIDs.isEmpty {
                        Text("参加者の写真はありません")
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(photoUserIDs, id: \.self) { userID in
                                Button {
                                    viewingUserID = userID
                                } label: {
                                    VStack(spacing: 4) {
                                        StoredPhotoView(path: PhotoStorage.arrivalPath(eventID: event.id, userID: userID))
                                            .aspectRatio(1, contentMode: .fit)
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                        Text(memberNames[userID] ?? "参加者")
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("参加者の写真")
                } footer: {
                    Text("参加者が到着したときに撮った写真です")
                }
            }
        }
        .contentMargins(.bottom, 72, for: .scrollContent)   // 下に浮かんでいるタブのボタンに隠れないよう、下をあける
        .navigationTitle(event.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        // 写真を大きく表示
        .sheet(item: Binding(
            get: { viewingUserID.map(IdentifiedUUID.init) },
            set: { viewingUserID = $0?.id }
        )) { item in
            NavigationStack {
                StoredPhotoView(path: PhotoStorage.arrivalPath(eventID: event.id, userID: item.id),
                                contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle(item.id == myArrivalID ? "自分の写真" : (memberNames[item.id] ?? "参加者"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        if item.id == myArrivalID {   // 保存できるのは自分の写真だけ
                            ToolbarItem(placement: .topBarLeading) {
                                PhotoSaveButton(path: PhotoStorage.arrivalPath(eventID: event.id, userID: item.id))
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { viewingUserID = nil }
                        }
                    }
            }
        }
        // 思い出の写真を大きく表示
        .sheet(item: Binding(
            get: { viewingMemoryPath.map(IdentifiedPath.init) },
            set: { viewingMemoryPath = $0?.id }
        )) { item in
            NavigationStack {
                StoredPhotoView(path: item.id, contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle("思い出の写真")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            PhotoSaveButton(path: item.id)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { viewingMemoryPath = nil }
                        }
                    }
            }
        }

    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        // 自分が撮った思い出の写真
        memoryPaths = (try? await JiifooAPI.myPhotoPaths(eventId: event.id)) ?? []
        // 見られる写真だけが返ってくる(参加者は自分の分、主催者は全員分)
        let ids = (try? await PhotoStorage.arrivalPhotoUserIDs(eventID: event.id)) ?? []
        // 自分の到着写真と、ほかの人の到着写真を分ける(主催者の一覧に自分の写真を混ぜないため)
        let myID = await JiifooAPI.currentUserID()
        myArrivalID = ids.first { $0 == myID }
        photoUserIDs = ids.filter { $0 != myID }.sorted { $0.uuidString < $1.uuidString }

        // 主催者には名前も出す(読み込めなければ「参加者」と表示)
        if event.isCreator, let members = try? await JiifooAPI.eventMembers(eventId: event.id) {
            memberNames = Dictionary(uniqueKeysWithValues: members.map { ($0.userId, $0.displayName) })
        }
    }
}

// sheet(item:) で UUID を使うための入れ物
private struct IdentifiedUUID: Identifiable {
    let id: UUID
}

private struct IdentifiedPath: Identifiable {
    let id: String
}

#Preview {
    NavigationStack {
        PastEventDetailView(event: PastEvent(
            id: UUID(), title: "缶蹴り", placeName: "記念公園",
            startsAt: .now, kind: "corporate", isCreator: true, organizerName: "法人名"))
    }
}
