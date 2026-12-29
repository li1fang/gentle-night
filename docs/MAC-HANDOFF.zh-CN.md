# Gentle Night 多屏实机交接

目标是验收 [PR #3](https://github.com/li1fang/gentle-night/pull/3) 上的维护者改动。请在 `li1fang/gentle-night` 的 `codex/display-lifecycle` 分支工作。贡献者提交 `b34e165` 已在历史中。保留两次原始提交及署名，不动贡献者分支和 main，不合并，不向 PR 发消息。

## 准备

使用登录图形桌面的 Mac、macOS 14 以上、Xcode 16 以上、Python 3。准备两个扩展桌面，推荐不同缩放倍率，副屏放在内屏左侧或下方。镜像只算一个逻辑屏幕。只有单屏时，先完成单屏项目，将多屏项目记为待测。

使用新工作树保留本地改动。在现有仓库根目录核对 origin 和工作区，确认 origin 指向上述仓库后执行以下步骤。若路径已存在，选择新的空路径。

```sh
git remote get-url origin
git status --short
git fetch origin codex/display-lifecycle
git worktree add --detach ../gentle-night-verify FETCH_HEAD
cd ../gentle-night-verify
git rev-parse HEAD
git merge-base --is-ancestor b34e165 HEAD
xcodebuild -version
sw_vers
```

退出已运行的 Gentle Night 再构建。记录原有显示器勾选、自动模式、光标和音频保持设置，测试结束恢复。无需录屏、辅助功能授权、管理员权限或更改全局电源和锁屏设置。测试期间不要在真实交易或含有危险操作的窗口上盲点。

## 先做自动验证

1. 运行 `bash scripts/test.sh --with-display`。保留 `test-results/` 下的日志。每个实际展示的小窗应有至少 3 个递增渐变进度、1 次全黑确认、2 个递减恢复进度，之后窗口消失。测试期间不要切换前台应用。
2. 检查丢失第一次黑帧回调、跳过第一次黑帧绘制后均能重试成功。双屏以上再检查排除第一屏、冻结第二个窗口。故意冻结时只有第 2 个窗口应失败，随后驱动应打印 `NEGATIVE CONTROL PASS`。若仅出现 `MULTI-DISPLAY SKIP`，不能签收多屏。
3. 启动 `open "dist/Gentle Night.app"`，在菜单选好至少一块屏幕后退出应用。运行 `bash scripts/test.sh --full-screen`，全屏阶段不要输入。空闲约 3 秒开始渐暗，12 秒全黑，45 秒退出。检查全黑确认的屏数，以及该进程的 `PreventUserIdleDisplaySleep` 在运行中存在、退出后消失。保留第一次失败及现场条件，查明原因后再复测。

## 需要实机观察的项目

用 `bash scripts/run-accelerated.sh` 做短周期交互验证。该模式绕过音频保持，退出有时限。涉及睡眠、切换用户或重启时用普通应用和菜单预览，避免自动退出混淆结果。

| 场景 | 操作与通过标准 |
| --- | --- |
| 全选、混合缩放 | 双屏同时观察渐变、全黑和恢复。四边无漏光区域或重复偏移。切换 Spaces、全屏应用，再改变屏幕排列和分辨率。 |
| 只选外屏 | 用内屏作为前台，指针停在内屏。仅外屏渐变。打开实验性隐藏后内屏指针保持可见。分别在部分渐变和全黑时向空白文档输入一个字符，焦点不变、首个字符送达、恢复无闪烁。 |
| 全部取消 | 普通应用开启自动模式，先勾选再全部取消。检查菜单和预览，无遮罩、无隐藏光标。用 `pmset -g assertions` 确认应用原有断言已释放。重新勾选后只有一条相关断言。 |
| 热插拔、重新启动 | 只选外屏并在渐变中拔除。应清除所有遮罩并释放断言。重连后菜单和电源状态正确，从新空闲周期开始。再排除外屏并重连、重启应用，验证排除保留。 |
| 休眠、会话切换 | 分别测试系统睡眠、显示器睡眠、手动锁屏、切换用户再返回。唤醒后应清晰可见、指针正常，无残留窗口。会话重新活跃且选中显示器后，检查断言及下一轮渐变。若某项无法执行，单独列为未测。 |
| 长时间运行 | 保持会话活跃、前台不变，运行下方命令。检查同一进程的 200 轮窗口开合、内存趋势和超时。单次峰值不能证明泄漏。 |

```sh
set -o pipefail
python3 scripts/test-windows.py --soak 200 | tee "test-results/soak-$(date -u +%Y%m%dT%H%M%SZ).log"
```

## 失败时怎么定位

- 如果各屏展示计数全为零，运行 `xcrun swift scripts/probe-presentation.swift`。这是独立的 MetalKit 对照窗口。退出码 77 代表 GPU 完成了工作但未取得有效展示时间戳，记录为环境待核。本地验收仍须让应用窗口测试通过。
- 关注 `Slow Metal draw`。目前在主线程逐屏调用 `nextDrawable()`，单窗耗时超过 100 ms 会在加速或窗口测试中记录。若拔插或恢复时出现跨屏停顿，记录耗时和屏幕序号，再评估异步取帧与每屏在途帧限制。
- `Entry.swift` 负责通知、窗口、指针和断言。`WindowSmoke.swift` 负责逐窗证据和故障注入。`FrameTracker.swift` 负责黑帧重试与旧回调隔离。模拟跳过绘制与丢弃确认不能覆盖真实 GPU 驱动故障。
- 有需要时从当前工作树创建新的本地修复分支，先补失败用例，再修复并复测。不要直接向 main 或贡献者仓库推送。

交回提交 SHA、系统与 Xcode 版本、逻辑屏幕数量及排列、各项通过／失败／跳过、日志路径和最小复现步骤。省略设备 UUID、序列号及私密桌面内容。区分 Metal 展示回调与面板观感。完成后恢复设置，清除测试窗口并检查断言。
