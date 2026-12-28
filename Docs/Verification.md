# Peano 0.2.0 验证记录

本次构建使用 Xcode 27.3，应用最低系统版本设为 iOS / iPadOS 17.0。主要测试环境为 iPad Air 11 英寸和 iPhone 17 模拟器，系统版本 27.3。另用 iPad mini 和 iPad Pro 13 英寸模拟器检查横屏。旧版系统、实体琴和真实房间声学需要另外验证。

## 可复现的检查

在仓库根目录执行。界面测试会启动独立的练习库，模拟器不需要 Apple 开发签名。

```sh
swift test --package-path PeanoCore
PEANO_SCALE_SWEEP=1 swift test -c release --package-path PeanoCore
./启动\ iPad\ 模拟器.command --test --hidden
./启动\ iPad\ 模拟器.command --test --device iPhone --hidden
xcodebuild -project Peano.xcodeproj -scheme Peano \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

另从 Git 存档在全新目录编译了 Apple 芯片 Mac 的模拟器 Release 版，压缩并解压后在 iPad mini 模拟器冷启动，通过了签名完整性检查，首页与琴键显示正常。

最后一条命令用于检查 iPhoneOS 编译与资源。实际安装请按[签名与运行说明](iPad.md)操作。

| 检查范围 | 结果与覆盖内容 |
| --- | --- |
| PeanoCore | Debug、Release 各 26 项通过。涵盖 MusicXML / MXL、扫描、校谱、历史、分手、和弦、延音、音频和时间判定 |
| iPad 与 iPhone 应用内集成 | 每台主要模拟器 11 项通过。覆盖键盘布局、练习中断、续练、试听、校准、合成音频、节拍输出、MIDI 和成绩持久化 |
| iPad 与 iPhone 界面 | 每台主要模拟器 11 项通过。覆盖横屏启动、旋转、逐键点按、选段、改谱重启、图片、关联与取消替换、跟拍复练、节拍校准、设置与输入页 |
| 通用设备构建 | iPhoneOS Release 构建通过，产物为 arm64，设备族为 iPhone 和 iPad。包含蓝牙和麦克风用途说明、隐私清单、离线谱面和练习资源 |

## 横屏与 88 键

- 使用同一份键位布局绘制琴键、处理触摸和定位辅助功能按钮。六种宽度下均为 52 个白键和 36 个黑键。逐一检查每个键的中心、两侧、黑键下沿及键盘外侧。
- 在 iPad Air 和 iPhone 17 模拟器上，从 A0 到 C8 逐个点按 88 键，逐次比对收到的音名。再从竖放冷启动，检查键盘是否沿屏幕长边展开。向左和向右旋转、换手后再检查键盘位置和边缘按键。
- 在 iPad mini 和 iPad Pro 13 英寸上各运行 3 项横屏测试，分别检查启动、键盘边缘与手别切换、按键判定。模拟器启动脚本会保留已有的横屏方向。
- 在较窄的 iPhone 17e 上额外检查边缘按键、横屏试弹、PDF 校谱、选段与复练。调整横屏选段页和成绩页后，在 iPad Air、iPhone 17 和 17e 上各复测跟拍和等音两种流程，均通过。
- 当前版本在 iPad 上使用全屏兼容设置。Xcode 27 的运行日志提示此设置将来可能失效。更新 SDK 时应重测竖放冷启动和窗口缩放。参见 [Apple TN3192](https://developer.apple.com/documentation/technotes/tn3192-migrating-your-app-from-the-deprecated-uirequiresfullscreen-key)。

## 亮键、落键与判分

- 使用 60 BPM、300 毫秒提前亮键，自动测试连续观察八个提示，每次提示后等 350 毫秒触发屏幕琴键。iPad Air 模拟器本轮记录的偏差为 +59 至 +71 毫秒，iPhone 17 为 +57 至 +79 毫秒。两台均匹配 8 个音，全部落在默认入门窗口内。
- 时间偏差以预定拍点为基准。音高匹配后才统计节奏。同一目标的单次错键只算一次错音。置信度不足的麦克风事件可标记为未评估，完全没有输入的目标会记为漏弹。
- 两种模式均检查按键。触屏「弹对再走」允许单指依次凑齐和弦，MIDI 要求真实的同时按下。当前主要评价音高和起音时刻，力度、踏板和放键时值用于输入反馈或试听，不计入演奏分。

## MIDI 与声音

- 在 Mac 的私有 Core MIDI 端点连续连接、收发、断开 5 轮，每轮 422 条按键和踏板消息。另在 iOS 模拟器创建 MIDI 测试源，分组发送键号 21 至 108 的按下和释放，逐组核对应用收到的键位，再验证踏板、和弦和断开暂停逻辑。蓝牙射频和真实琴的时间戳需要真机验证。
- 测试源仅用于模拟器调试。Debug 模拟器使用 [SimulatorInfo.plist](../PeanoTests/SimulatorInfo.plist) 以允许创建虚拟源。设备应用没有启用后台音频。
- 麦克风算法测试覆盖 88 个合成单音、静音、5 组和弦拒识、重复同音和参考音调整。另将 44.1 与 48 kHz 的合成音频缓冲区输入后台检测器并接入判分，每组 4 次起音全部匹配。未使用真实麦克风录音。
- 节拍器分别以 60、90、120 BPM 做 10 分钟离线渲染，得到 600、900、1200 个拍点。另在模拟器的 AVAudioPlayerNode 采样检查 8 次点击，7 个间隔均在预定值的 ±2 毫秒内。真实扬声器或耳机仍有输出延迟。

## 识谱结果的适用范围

所有测试谱均来自同一套三份内置基础练习，共用有限的版式与字体。比较单位为小节、起音位置和 MIDI 音高，延音线会影响是否应再次起音。结果没有覆盖所有制谱软件、符号、手写谱、照片透视、时值细节和真实出版物。

- 每首练习分别用 PDF 及 2480、1600、1280、960 像素宽 PNG 检查。15 个文件的判分音符序列均与参考 MusicXML 一致。另验证带空白封面的 PDF 选页、重试、提示及原稿页码。
- 开启 `PEANO_SCALE_SWEEP=1` 后，每首从 940 到 1600 像素宽，每 20 像素一档，共 102 个测试用例。最终 102 个序列匹配，40 个小节在不同分辨率读数之间有差异，仍提示人工复核。
- 额外检查另一组宽度，从 947 到 1607 像素，每 20 像素一档，用 Core Graphics 从 2480 像素样本高质量缩放。102 张中 100 张起音位置和音高集合完全匹配。和弦练习在 1107、1127 像素宽仍有错漏。请先核对自己的谱，尤其是连梁、变音、重复音与延音。
- Mac 助手用外部 Audiveris 5.11.0 验证了中文带空格路径、相对路径、PDF 转 MXL 以及重名文件保护。应用的主功能不依赖该助手。

## 上琴后要验证

1. 开发签名安装并冷启动。确认蓝牙权限提示，选中琴的 MIDI 源，核对中央 C、力度、通道、同键重按、同时按下和踏板。
2. 各用一轮「弹对再走」和「跟节拍弹」。测试蓝牙中断、重新选源和继续，确认没有重复记分或自动切到麦克风。
3. 用自己的单旋律在安静和一般房间中测底噪、单音识别和误反应。分别检查耳机、闪拍和外放回授。
4. 选一份真实常用谱的两小节，核对原稿、修改、保存、重开、练习和成绩。保留原稿备份。

隐私清单记录应用偏好存储和计时用途，参见 [Apple 的 API 用途说明](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)。
