import SwiftUI
import Photos

// 自分の写真を端末(写真アプリ)に保存するボタン
// ・写真を大きく表示する画面のツールバーに置く
// ・スクショ対策で画面の写真はスクショに写らないので、残したい写真はこのボタンで保存してもらう
// ・ほかの人の写真には置かないこと(置く場所で自分の写真か判断する)
struct PhotoSaveButton: View {
    let path: String   // 保存する写真の場所(PhotoStorage のパス)

    @State private var isSaving = false
    @State private var message: String?

    var body: some View {
        Button {
            Task { await save() }
        } label: {
            if isSaving {
                ProgressView()
            } else {
                Label("保存", systemImage: "square.and.arrow.down")
            }
        }
        .disabled(isSaving)
        .alert(message ?? "", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        // 写真アプリへの「追加だけ」を許可してもらう(写真を読む許可はいらない)
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            message = "写真に保存するには、設定アプリで「写真」へのアクセスを許可してください"
            return
        }

        do {
            let image = try await PhotoStorage.downloadImage(path: path)
            UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
            message = "写真に保存しました"
        } catch {
            message = "保存できませんでした。通信状況を確かめて、もう一度お試しください"
        }
    }
}
