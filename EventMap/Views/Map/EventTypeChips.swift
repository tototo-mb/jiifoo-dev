import SwiftUI

// 地図の検索バーの下に並べる、イベントタイプの絞り込みボタン(チップ)
// ・何も選んでいないとき:全部のタイプを表示
// ・1つ選ぶ:そのタイプだけ表示 / もう一度押すと解除(全部表示に戻る)
// ・中身は右下メニューの「絞り込み」と同じ eventStore.filter.joinTypes を使うので、両方の画面で状態がそろう
// ・あとでカテゴリのチップを、この横に並べられるように横スクロールにしている
struct EventTypeChips: View {
    @Environment(EventStore.self) private var eventStore
    var onOpenFarEvents: () -> Void = {}   // 「全国」を押したとき

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                farEventsChip   // 全国のイベントの地図
                Divider().frame(height: 24)   // ここから右は絞り込み
                ForEach(JoinType.allCases, id: \.self) { type in
                    chip(for: type)
                }
                joinedChip   // 参加中のイベントだけ
                // ここにカテゴリのチップを追加する
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)   // 影が切れないように少し余白
        }
        .sensoryFeedback(.selection, trigger: eventStore.filter)    }

    // チップ1つ分
    private func chip(for type: JoinType) -> some View {
        let isSelected = isChipSelected(type)
        return Button {
            toggle(type)
        } label: {
            Label(Self.shortLabel(type), systemImage: Self.icon(type))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        Capsule().fill(Color.blue)
                    } else {
                        Capsule().fill(.regularMaterial)
                    }
                }
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? "押すと絞り込みを解除します" : "押すとこのタイプのイベントだけ表示します")
    }

    // 「参加中」のチップ(参加予定のイベントと、自分が主催したイベントだけを表示)
    private var joinedChip: some View {
        let isSelected = eventStore.filter.onlyJoined
        return Button {
            withAnimation(.snappy) { eventStore.filter.onlyJoined.toggle() }
        } label: {
            Label("参加中", systemImage: "person.fill.checkmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background {
                    if isSelected {
                        Capsule().fill(Color.blue)
                    } else {
                        Capsule().fill(.regularMaterial)
                    }
                }
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isSelected ? "押すと絞り込みを解除します" : "押すと参加中のイベントだけ表示します")
    }

    // 「全国」のチップ(押すと全国のイベントの地図を開く。絞り込みではないので色は変わらない)
    private var farEventsChip: some View {
        Button(action: onOpenFarEvents) {
            HStack(spacing: 4) {
                Label("全国マップ", systemImage: "globe.asia.australia.fill")
                Image(systemName: "chevron.right")   // 押すと別の画面に移る印
                    .font(.caption.weight(.bold))
            }                
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.blue)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(.regularMaterial))
            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityHint("押すと全国のイベントの地図を開きます")
    }

    // MARK: - 選ばれているか・押したとき

    // 全部表示のときは、どれも選ばれていない見た目にする
    private func isChipSelected(_ type: JoinType) -> Bool {
        let types = eventStore.filter.joinTypes
        return types != Set(JoinType.allCases) && types.contains(type)
    }

    private func toggle(_ type: JoinType) {
        let all = Set(JoinType.allCases)
        var types = eventStore.filter.joinTypes

        if types == all {
            types = [type]                 // 全部表示 → このタイプだけ
        } else if types.contains(type) {
            types.remove(type)             // 選んでいたものを解除
        } else {
            types.insert(type)             // ほかのタイプも追加
        }
        // 何も残らない・全部そろったときは「全部表示」に戻す
        if types.isEmpty || types == all { types = all }

        withAnimation(.snappy) {
            eventStore.filter.joinTypes = types
        }
    }

    // MARK: - 見た目

    // チップに出す短い名前
    private static func shortLabel(_ type: JoinType) -> String {
        switch type {
        case .fixed:  return "時間厳守"
        case .dropIn: return "途中参加OK"
        }
    }

    private static func icon(_ type: JoinType) -> String {
        switch type {
        case .fixed:  return "clock.fill"
        case .dropIn: return "figure.walk"
        }
    }
}

#Preview {
    EventTypeChips()
        .environment(EventStore(events: sampleEvents))
}
