# Peano 陪练

在 iPad 和 iPhone 上横屏练琴。上方显示五线谱，下面的 88 键从 A0 一直排到 C8。导入 PDF 或清晰截图，核对音符后就可以边看五线谱边弹。蓝牙或 USB MIDI 适合双手与和弦，麦克风适合单旋律，没带琴时可以点屏幕键盘。

![iPad 横屏练习，乐谱下方是完整的 88 键键盘](Docs/Images/iPad.png)

[在 iPad 上安装和试琴](Docs/iPad.md) · [导入与校对](Docs/Import.md) · [测试记录与已知边界](Docs/Verification.md)

## 先弹一小节

1. 在 Mac 上用 Xcode 打开 [Peano.xcodeproj](Peano.xcodeproj)。选中 Peano 和一个 iPad 模拟器，按 ⌘R。也可双击根目录的 **启动 iPad 模拟器.command**。
2. 如果 [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub/) 显示设备列表，选中终端提示的 iPad 模拟器。将设备向左或向右横放。首页的《双手入门练习》默认练右手。用「弹对再走」点亮起的 C4，再按提示继续。点谱面的某小节可从那里重新开始。
3. 点小节范围，连续两次点第 1 小节，再点「应用」。切到「跟节拍弹」，保持 60 BPM，点「开始」。听完一小节预备拍，在拍点落键。
4. 结束后可查看每一拍的目标、错音和时间偏差。点「降速循环」会把速度降到原来的 80%，从问题小节的前一小节开始复练。

模拟器可验证触屏练习、识谱、校谱、节拍器和成绩。用真实电钢琴时，请先在 iPad 上安装开发签名版本。

## 练习方式

琴键上的圆点提示下一音。中央 C（C4）下方有短线，便于找到中央音区。点白键时，落在黑键下方的空白处更容易按准。用外接琴时，按键和放键也会同步显示在这排琴键上。

![iPhone 横屏练习，底部一排为完整键盘](Docs/Images/iPhone.png)

| 入口 | 用法 |
| --- | --- |
| 连接电钢琴 | 进入系统蓝牙 MIDI 配对页，返回后选择输入源。可核对中央 C、按键力度、通道、移调和延音踏板 |
| 麦克风 | 首次使用需授权。安静约两秒测底噪，可用 A4 校准标准音。双手或重叠音请用 MIDI |
| 屏幕琴键 | 52 个白键和 36 个黑键同时显示，切换左右手时位置不变。支持多点触控，「弹对再走」允许依次点齐一个和弦 |
| 弹对再走 | 音高匹配后继续，保留错音记录。可分手、选段、循环和试听 |
| 跟节拍弹 | 分开统计音高与节奏。亮键默认提前 300 毫秒，入门容差为 ±220 毫秒，密集音符会缩短窗口 |
| 独立节拍器 | 在练习设置中打开。支持轻点测速、40–200 BPM、首拍重音、闪拍、2/4、3/4、4/4、6/8 |
| 曲谱库 | 本机保存原稿副本、校对结果、选段、断点与每首最近 150 轮成绩 |

## 乐谱与隐私

- 内置三份基础练习。可通过「文件」、照片选择器，或由其他应用打开自己的 PDF、图片、MusicXML 和 MXL。
- **本机识谱仍处于试验阶段**。适合清晰、水平、结构简单的印刷谱。请核对调号、休止、和弦、连音及分声部。未确认的小节和手动跳过的小节都不评分。
- 复杂页面可只保留原稿，先用节拍器练习，之后关联正确的 MusicXML。Mac 辅助转谱工具需要另行安装 Audiveris。
- 应用本身无需登录。谱面排版、识谱、音高分析和评分在本机进行。麦克风音频只用作短时分析，不存录音。进入后台会暂停并关闭监听。
- 本仓库只提供项目及开发测试材料。自己的曲谱请在应用中导入，保存重要校对结果时可导出 MusicXML。

## 开发

部署目标为 iOS / iPadOS 17.0 及以上。工程已生成，使用完整 Xcode 即可构建。模拟器脚本调用 Xcode 工具和 Python 3。开发时可选用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 按 [project.yml](project.yml) 重建工程，重建前请保留本地签名设置。

```sh
# 在仓库根目录执行
open Peano.xcodeproj
./启动\ iPad\ 模拟器.command --device iPhone
swift test --package-path PeanoCore
./启动\ iPad\ 模拟器.command --test --hidden
```

- [PeanoCore](PeanoCore/Sources/PeanoCore) 包含乐谱解析、图像初读、时间轴、判分、音高跟踪、MIDI 事件解析和曲谱库。
- [Peano](Peano) 包含 SwiftUI 界面、Core MIDI 输入、AVAudioEngine 音频、PDFKit 与本机 WebKit 排版。
- [PeanoTests](PeanoTests) 和 [PeanoUITests](PeanoUITests) 包含模拟器集成与界面回归。[Tools/Mac](Tools/Mac) 提供可选的转谱助手。

## 外部组件

应用随附 [OpenSheetMusicDisplay](https://github.com/opensheetmusicdisplay/opensheetmusicdisplay) 的本地浏览器构建及[第三方声明](Peano/ScoreFiles/Licenses.txt)，可在应用「练习设置」中查看。可选 Mac 助手调用用户另行安装的 [Audiveris](https://github.com/Audiveris/audiveris)，仓库不包含其可执行文件。
