<p align="center"><img src="app/assets/brand/whale-go.svg" width="132" alt="Whale Go"></p>

# Whale Go

**非官方的 [DSH Go](https://github.com/ccch1mneyyy/dsh-go) 修改版，专门把 iPhone 版往顺手了改。** 基于 ccch1mneyyy 的 DSH Go 2.3.3，改动见 [CHANGELOG.md](CHANGELOG.md)。

> **早期版本。** 源码先放出来给大家看、给大家挑刺。目前没有安装包，也还没有从头完整编译和测试过这份改名后的源码。想日常用，请等下一次更新。

## 为什么会有这个东西

DSH Go 的主要用户在安卓。所以苹果版差一点，好像也说得过去。

“因为 DSH Go 基本受众是安卓手机，而放弃改善苹果版？”

**那是废物的思维！**

（这句是骂我们自己的。安卓用户没有任何问题，原作者更没有。没有原版，我们连熬夜的对象都没有。）

于是我们打开了 Xcode。然后天亮了。

## 在 iPhone 上多了什么、修了什么

有几处修复还没在真机上逐项试过，[CHANGELOG.md](CHANGELOG.md) 里标了 ※。

**界面**

- 底栏一点就在聊天、伙伴小屋、酒馆之间切换，切回来页面还在原地。
- 首页只剩 logo、问候和输入框；模型和思考深度点进输入框就能换，打了字，通话键自动变发送键。
- 对话页右上角一个用量圈加一个 ⋯ 菜单，原来右侧面板里的东西都搬进去了。
- 无痕对话：点小幽灵开聊，不进列表和搜索，离开就从手机上删掉（消息照样会发给模型服务商，幽灵也帮不了你）。
- 侧栏按“答完的时间”排序；黄点是没看过或在等你，灰点是正在跑。

**打字和说话**

- 语音输入边说边出字，停顿一下不会被掐掉。
- 输入框停在半空、被键盘挡住时，会自己归位。它终于学会了脚踏实地。
- 语音通话不再把安静当成你在说话，也不再自己打断自己；耳机中途插拔，通话继续。

**手机操控**

- 可以接 iCTRL 来操作别的 app；开工前刷一次脸或输一次锁屏密码，不再连环弹窗。
- 需要你接手时发通知叫你；过完验证码或登录，它接着干（付款除外）。
- 有些小程序的搜索框打不进字？改成粘贴进去。

**别的修复**

- 补上了关掉 app 也会弹的本机提醒（在伙伴小屋里用一句话设）。
- 往回滑表格和代码块，不再把侧边栏拽出来（上游 [#4408](https://github.com/ccch1mneyyy/dsh-go/issues/4408)、[#4101](https://github.com/ccch1mneyyy/dsh-go/issues/4101) 说的表格横滑）。
- 伙伴小屋不再报“本机引擎暂时打不开伙伴会话”。

## 已知问题

嘴再硬，这些也得认。不用重复报，都在排队修：

- 更新运行环境时显示“0 / 0 MB”。
- 引擎启动那几秒侧栏是空的，要等一会儿才看到对话。
- 报错提示会压住输入框。
- 切换底栏会震动；底栏偏散；各页按钮大小不统一。
- ⋯ 菜单太透；打开用量面板时后面的页面会缩小。
- 打开旧对话再新建对话，首页标识会消失。
- 无痕还没有动画。
- 底栏第四格“电脑”是灰的，还没做。平板和电脑界面这一轮没设计，其他平台没验证过。
- 伙伴小屋不带素材包，要自己导入。全新安装时，要先导入带 Live2D 运行库的完整素材包，从创意工坊装伙伴才能成功。
- **付款拦截可能漏。** 付款按钮如果画在一大块混着别的文字的区域里，有可能认不出来。涉及钱的时候请盯着屏幕。
- 引擎记录写满 64 MB 后，工具会用不了。
- 退到后台后任务可能被 iOS 暂停。
- 手机重启后，iCTRL 要用的开发者组件需要重新挂载（连一次 Mac）。
- 粘贴输入会覆盖你当时的剪贴板。
- 测试用的对比截图没有放进来，因为里面还有原版的标识，所以截图对比类的测试现在跑不过。

别的问题请[开 Issue](https://github.com/Inksdx/whale-go/issues)，越具体越好。

## 怎么装

没有现成安装包，要自己编。需要：**Mac、Xcode 26、一个 Apple ID（免费的就行）、一台 iPhone（iOS 15 以上，我们只在 iOS 27 上用过）**，还有 Flutter 3.47.7、Python 3.11+、Homebrew、rustup。

1. iPhone 打开 Developer Mode：`Settings › Privacy & Security › Developer Mode`，按提示重启。
2. 拉源码，准备本机引擎（需要联网下载，不快，去接杯水）：

   ```sh
   brew install meson ninja llvm lld
   export PATH="$(brew --prefix llvm)/bin:$(brew --prefix lld)/bin:$PATH"
   git clone https://github.com/Inksdx/whale-go && cd whale-go
   tooling/ios/prepare-engine.sh
   cd app && flutter pub get && open ios/Runner.xcworkspace
   ```

3. 在 Xcode 里给各个 target 选你自己的 Team，并换成你自己的 Bundle ID（要改哪几处见 [app/ios/README.md](app/ios/README.md)）。
4. 选中你的手机，运行。第一次打开按提示信任开发者。

### 每 7 天的仪式

免费 Apple ID 的签名 **7 天到期**。到期前把手机连上 Mac，在 Xcode 里重新运行一次，**直接覆盖安装**。

**千万别删掉 app 重装**，数据会跟着走。别问我们为什么加粗。

### 手机操控（可选）

需要另外把 iCTRL 装到手机上。用我们改过的版本（[Inksdx/ictrl](https://github.com/Inksdx/ictrl)），在它的目录里：

```sh
brew install xcodegen
make build
open iCTRL.xcodeproj
```

选自己的手机，`Product › Test`。同样是 7 天签名。然后在手机上允许 Whale Go 的配对请求。

想让 Whale Go 自己把 iCTRL 拉起来，要把 `app/ios/Runner/IOSPhoneICTRL.swift` 里的 `runnerBundleID` 换成你编出来的那个 iCTRL 的 Bundle ID；不换也能用，自己先打开 iCTRL 就行。

## 手机操控是怎么回事

iCTRL 在你的手机上开一个本机服务，Whale Go 和它配对后，AI 就能看屏幕、点按、打字。配对要你自己在通知里点允许。屏幕上的文字会发给你选的模型。

**付款、密码、验证码，永远留给人自己点。** 到了这些步骤，AI 停手，叫你来。原因很简单：AI 会看错，会被网页里的话带偏，而钱付出去不一定要得回来。我们可以熬夜替你改代码，但不会替你付钱。

拦截不是万能的（见上面的已知问题）。iCTRL 拿到的是整台手机的控制权，只在自己的设备上用，不用时停掉它。

## 许可和致谢

- 本项目基于 [ccch1mneyyy/dsh-go](https://github.com/ccch1mneyyy/dsh-go)，按 [AGPL-3.0](LICENSE) 发布，源码公开（`sdk/`、`examples/` 沿用原来的 MIT）。
- DSH Go 的名称、标识和吉祥物形象**不在** AGPL 授权范围内，本仓库已经换掉或拿掉，见 [ASSETS.md](ASSETS.md)。衔尾鲸图标是自己画的。
- 手机控制用到了 [iCTRL](https://github.com/OpenMinis/iCTRL)（Apache-2.0），配对和通信部分改写自它。
- DSH Go 基于 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)。其他第三方声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

真心感谢原作者做出 DSH Go，并把它开源。我们只是站在上面，给苹果这一角多拧了几颗螺丝。

## 声明

**这不是 DSH Go 官方版本**，和原作者、DeepSeek 都没有隶属关系。这个分支的问题请提到本仓库，别去打扰上游。软件按现状提供，不作担保。
