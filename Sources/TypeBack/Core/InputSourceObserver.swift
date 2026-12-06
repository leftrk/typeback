import Foundation

/// 输入源变化监听 —— 用系统通知替代原先的 0.5 秒轮询
///
/// 2026-10-07 实测（同一台机器、连续快速切换中英输入法）：
/// 每次选中输入源变化，系统都会立即发出 `AppleSelectedInputSourcesChangedNotification`，
/// 通知到达与"切换后能读到新值"之间的延迟在 **10 毫秒量级**；
/// 而 0.5 秒轮询在同一段操作里只看见 3 次变化、漏掉 4 次（中间态整段丢失）。
///
/// 两条实测结论，改这里时别踩：
/// 1. **必须按具体通知名注册**——用 `name: nil` 注册，本机一条通知都收不到
///    （连进程内自己发的都收不到）；
/// 2. 该通知**不带任何内容**（`object`、`userInfo` 均为空），只表示"变了"，
///    不告诉你变成了哪个——收到后仍需自己读一次 `TISCopyCurrentKeyboardInputSource()`。
///
/// 通知只在"变化"时来，因此启动时先补读一次；
/// 切 App（系统按 App 恢复输入法）与睡眠唤醒后的补读，由 `AppDelegate` 负责。
@MainActor
final class InputSourceObserver {

    /// 输入源发生变化时的回调（主线程）
    private let onChange: () -> Void

    private var tokens: [NSObjectProtocol] = []

    /// 选中输入源变化；可用输入源列表增删（装了/删了输入法）也顺手补读一次
    private static let notificationNames = [
        "AppleSelectedInputSourcesChangedNotification",
        "AppleTextInputSourcesChangedNotification",
    ]

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard tokens.isEmpty else { return }

        let center = DistributedNotificationCenter.default()
        for name in Self.notificationNames {
            let token = center.addObserver(
                forName: Notification.Name(name),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.onChange()
                }
            }
            tokens.append(token)
        }

        logInfo("输入源监听已启动（通知驱动，替代 0.5 秒轮询）")

        // 启动时补读一次，避免漏掉"启动前就已经是中文"的情况
        onChange()
    }

    func stop() {
        guard !tokens.isEmpty else { return }

        let center = DistributedNotificationCenter.default()
        tokens.forEach { center.removeObserver($0) }
        tokens.removeAll()

        logInfo("输入源监听已停止")
    }
}
