import SwiftUI

// 地図の左下に置く「近くのイベント」ボタン(右下の丸いボタンと同じ 50pt)
// ・押すと近くのイベントの一覧を開く
// ・右上に件数のバッジを出す
struct NearbyEventsButton: View {
    let count: Int              // 地図に出ている近くのイベントの数
    var onOpenList: () -> Void

    var body: some View {
        Button(action: onOpenList) {
            Image(systemName: "list.bullet")
                .font(.title2)
                .foregroundStyle(.blue)
                .frame(width: 50, height: 50)
                .background(.regularMaterial, in: Circle())
                .shadow(radius: 3)
                .overlay(alignment: .topTrailing) {
                    Text(count > 99 ? "99+" : "\(count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 20, minHeight: 20)
                        .background(Color.blue, in: Capsule())
                        .overlay(Capsule().stroke(.white, lineWidth: 1.5))
                        .offset(x: 4, y: -4)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("近くのイベント \(count)件")
        .accessibilityHint("押すと一覧を開きます")
    }
}

// 近くにイベントがないときに、地図の真ん中あたりに出すメッセージ
// ・絞り込みで0件のとき:「条件に合うイベントはありません」
// ・本当に0件のとき:「近くにイベントはありません」(押せないので、地図の操作のじゃまをしない)
struct NoNearbyEventsMessage: View {
    let isFiltering: Bool
    var onResetFilter: () -> Void
    var onOpenFarEvents: () -> Void = {}   // 「全国のイベントを見る」を押したとき
    
    var body: some View {
        Text(isFiltering ? "条件に合うイベントはありません" : "近くにイベントはありません")
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(radius: 3)
            .allowsHitTesting(false)   // 押せない表示なので、下の地図をそのまま触れる
    }
}

#Preview {
    VStack(spacing: 24) {
        NearbyEventsButton(count: 12, onOpenList: {})
        NoNearbyEventsMessage(isFiltering: false, onResetFilter: {})
        NoNearbyEventsMessage(isFiltering: true, onResetFilter: {})
    }
    .padding()
}
