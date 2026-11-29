import SwiftUI
import AVFoundation

// 位置情報・カメラが使えないときの警告(まとめ役)
// ・位置情報の理由は LocationPermissionProblem、カメラの理由は CameraPermissionProblem
// ・2つをまとめた PermissionWarnings を、警告ボタン・上の帯・画面のふちの枠に渡す
// ・両方オフのときは、帯もボタンも1つにまとめる(位置情報のほうを先に書く)

// MARK: - カメラが使えない理由

enum CameraPermissionProblem: String {
    case denied       // このアプリにカメラを許可しなかった
    case restricted   // スクリーンタイムなどの制限で、本人が変えられない

    var title: String {
        switch self {
        case .denied:     return "カメラがオフになっています"
        case .restricted: return "カメラが制限されています"
        }
    }

    var message: String {
        switch self {
        case .denied:
            return Self.reason + "\n\n「設定を開く」から「カメラ」をオンにしてください。"
        case .restricted:
            return Self.reason + "\n\nスクリーンタイムなどで制限されています。iPhone の管理者に確認してください。"
        }
    }

    var bannerText: String {
        switch self {
        case .denied:     return "カメラがオフです"
        case .restricted: return "カメラが制限されています"        
        }
    }

    // カメラを使う理由
    private static let reason = """
        到着の記念写真を撮るために使います。オフのあいだは、会場周辺の地図が代わりに使われます。
        """

    var canOpenSettings: Bool { self != .restricted }
}

// MARK: - カメラの許可の状態(アプリ全体で1つ)

@Observable @MainActor
final class CameraPermission {
    static let shared = CameraPermission()

    private(set) var problem: CameraPermissionProblem?

    @ObservationIgnored private var observer: NSObjectProtocol?

    private init() {
        refresh()
        // アプリに戻ってきたら確かめ直す(設定アプリで変えて戻ってきたとき)
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in CameraPermission.shared.refresh() }
        }
    }

    func refresh() {
        #if targetEnvironment(simulator)
        problem = nil   // シミュレーターはカメラがないので警告しない
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied:     problem = .denied
        case .restricted: problem = .restricted
        default:          problem = nil   // 許可済み・まだ聞いていない(初めて撮るときに iPhone が聞く)
        }
        #endif
    }
}

// MARK: - 位置情報とカメラをまとめた警告

struct PermissionWarnings: Equatable {
    var location: LocationPermissionProblem?
    var camera: CameraPermissionProblem?

    var isEmpty: Bool { location == nil && camera == nil }

    // 画面のふちの枠を強くするか(位置情報が使えず、地図がほぼ使えないとき)
    var isStrong: Bool {
        switch location {
        case .denied, .restricted, .servicesOff: return true
        default: return false
        }
    }

    // ポップアップの見出し
    var title: String {
        switch (location, camera) {
        case let (location?, nil): return location.title
        case let (nil, camera?):   return camera.title
        case (_?, _?):             return "位置情報とカメラの設定を確認してください"
        default:                   return ""
        }
    }

    // ポップアップの本文(両方のときは、位置情報 → カメラの順につなげる)
    var message: String {
        [location?.message, camera?.message].compactMap { $0 }.joined(separator: "\n\n――――\n\n")
    }

    // 上の帯の短い文
    var bannerText: String {
        switch (location, camera) {
        case let (location?, nil): return location.bannerText
        case let (nil, camera?):   return camera.bannerText
        case (_?, _?):             return "位置情報とカメラがオフです"
        default:                   return ""
        }
    }

    // 「設定を開く」を出すか(どちらか1つでも本人が直せるなら出す。設定アプリの同じ画面で両方直せる)
    var canOpenSettings: Bool {
        (location?.canOpenSettings ?? false) || (camera?.canOpenSettings ?? false)
    }

    // 色:位置情報の問題があればその色。カメラだけなら弱めの黄色
    var backgroundColor: Color { location?.backgroundColor ?? .yellow }
    var iconColor: Color { location?.iconColor ?? .black }

    // 自動でポップアップを開いたかを覚えておく名前(状態ごと)
    // ※ 位置情報の名前は今までと同じにして、すでに見た人には出さない
    var autoShowKeys: [String] {
        var keys: [String] = []
        if let location { keys.append("didAutoShowLocationWarning.\(location.rawValue)") }
        if let camera { keys.append("didAutoShowCameraWarning.\(camera.rawValue)") }
        return keys
    }
}

// MARK: - 画面のふちの枠(動かない。重くならないように、ぼかしやアニメーションは使わない)

struct PermissionEdgeFrame: View {
    let isStrong: Bool   // true:位置情報がオフ(太く濃く) / false:カメラだけ・正確な位置情報だけ(細く薄く)

    var body: some View {
        RoundedRectangle(cornerRadius: 55, style: .continuous)   // 集合モードの光と同じ角の丸み
            // 線の中心を画面のふちに合わせ、外側半分は画面の外に出す(角の丸みのずれが見えにくくなる)
            .stroke(Color.orange.opacity(isStrong ? 0.9 : 0.55), lineWidth: isStrong ? 18 : 12)
            // ぼかして、ふちから内側へふんわりにじむ光にする
            .blur(radius: isStrong ? 10 : 7)
            .ignoresSafeArea()
            .allowsHitTesting(false)   // 地図の操作をじゃましない
    }
}
