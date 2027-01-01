<p align="center"><img src="app/assets/brand/dsh-iphone.svg" width="132" alt="DSH iPhone"></p>

# DSH iPhone：DSH Go 的 iPhone 强化版

- **是什么：** 装在 iPhone 上的 AI 助手。引擎就跑在手机里，填上 DeepSeek 就能聊天、干活，还有伙伴小屋和酒馆。
- **比原版强在哪：** 界面简化重做，底栏一点就切换；多了无痕对话和关掉 app 也会弹的提醒；语音更稳；能接 iCTRL 操控手机。
- **怎么装：** 没有安装包。要一台 Mac 和 Xcode，照着[怎么装](#怎么装)自己编，免费 Apple ID 就行。

非官方，和原作者没有隶属关系。基于 [ccch1mneyyy/dsh-go](https://github.com/ccch1mneyyy/dsh-go) 2.3.3，按 [AGPL-3.0](LICENSE) 开源。现在是 **V2**，以前叫 Whale Go，改动见 [CHANGELOG.md](CHANGELOG.md)。

## 为什么要做

DSH Go 是一个非常成熟的软件。唯一的问题是，没什么苹果用户会用它。

毕竟不是每个人都有一台 MacBook，还装着 Xcode，还愿意把手机插上去，就为了装一个 IPA。

我自己也有安卓手机。安卓版下载好就能用，配上 DeepSeek，挺舒服的。苹果版没怎么适配，操控手机也很难用起来。那安卓版都装好了，我还费那个心思干什么呢？正常人根本没必要专门为 iOS 做一遍优化。

<p align="center"><img src="docs/readme/meme.png" width="560" alt="但这是废物的思维。"></p>

于是我把苹果版重新编译了一遍，简化了界面，又加了点东西。

## 改了什么，直接看图

左边原版，右边现在。

### 首页

拿掉四张快捷卡片和一排选项，只剩问候和输入框。模型和思考深度点进输入框再换；打了字，通话键自动变发送键。开场动画也删了，打开就能用。

| 原版 DSH Go | DSH iPhone |
|:---:|:---:|
| <img src="docs/readme/home-before.jpg" width="280" alt="原版：首页"> | <img src="docs/readme/home-after.jpg" width="280" alt="DSH iPhone：首页"> |

### 切换聊天、小屋、酒馆

原版要先打开侧栏，再点图标，再选模式。现在底下多了一条底栏，点一下就到，切回来页面还在原地。

| 原版 DSH Go | DSH iPhone |
|:---:|:---:|
| <img src="docs/readme/switch-before.jpg" width="280" alt="原版：切换聊天、小屋、酒馆"> | <img src="docs/readme/switch-after.jpg" width="280" alt="DSH iPhone：切换聊天、小屋、酒馆"> |

### 侧栏

搜索、设置、新对话都放到底下，拇指够得着。对话按“答完的时间”排，黄点是没看过或在等你，灰点是正在跑。

| 原版 DSH Go | DSH iPhone |
|:---:|:---:|
| <img src="docs/readme/sidebar-before.jpg" width="280" alt="原版：侧栏"> | <img src="docs/readme/sidebar-after.jpg" width="280" alt="DSH iPhone：侧栏"> |

### 用量和对话信息

原来挤在右侧面板里。现在点右上角的用量圈，只看用量和余额，别的收进「对话详情」。

| 原版 DSH Go | DSH iPhone |
|:---:|:---:|
| <img src="docs/readme/panel-before.jpg" width="280" alt="原版：用量和对话信息"> | <img src="docs/readme/panel-after.jpg" width="280" alt="DSH iPhone：用量和对话信息"> |

### 对话里

左上角的 ≡ 随时能拉出侧栏，不用先退回首页。右侧面板里剩下的功能都在 ⋯ 里：后台活动、置顶、改名、对话设置，不常用的放进「更多」。

<p align="center"><img src="docs/readme/menu.jpg" width="280" alt="DSH iPhone：对话里的 ≡ 和 ⋯ 菜单"></p>

### 设置

重新分了组，主机和引擎放到最上面，相近的几项合成一页。

| 原版 DSH Go | DSH iPhone |
|:---:|:---:|
| <img src="docs/readme/settings-before.jpg" width="280" alt="原版：设置"> | <img src="docs/readme/settings-after.jpg" width="280" alt="DSH iPhone：设置"> |

### 酒馆

四个标签减成两个：书架和对话。资源库和「我的」收进右上角的齿轮。

| 原版 DSH Go | DSH iPhone |
|:---:|:---:|
| <img src="docs/readme/tavern-before.jpg" width="280" alt="原版：酒馆"> | <img src="docs/readme/tavern-after.jpg" width="280" alt="DSH iPhone：酒馆"> |

### 无痕对话

原版没有。点首页右上角的小幽灵就开聊，不进列表和搜索，离开就从手机上删掉。消息仍会发给模型服务商。

点一下，幽灵从右上角跳到中间；退出时，它原路跳回去。

<p align="center"><img src="docs/readme/incognito.jpg" width="280" alt="DSH iPhone：无痕对话"></p>

### 看不见的改动

- 语音输入边说边出字，停顿一下不会被掐掉。
- 语音通话不再把安静当成你在说话，也不再自己打断自己。
- 输入框停在半空、被键盘挡住时，会自己归位。
- 关掉 app 也会弹本机提醒。
- 往回滑表格和代码块，不再把侧栏拽出来。
- 可以接 iCTRL 操控手机，付款、密码、验证码留给你自己点。

## V2 改了什么

- 改名 DSH iPhone，可以直接覆盖安装 V1，数据还在。
- 手机操控合成一个开关，只走 iCTRL，旧连接方式的按钮都拿掉了。
- iPhone 上点了没用的按钮收起来了；终端和安装 Agent 连上电脑才出现。
- 移除伙伴素材，不再删掉你写的名字和人设。
- 酒馆的图真的能存进相册。
- 语音识别写的是哪种，用的就是哪种。

完整记录在 [CHANGELOG](CHANGELOG.md)。

## V1 修好了什么

上一版列在「已知问题」里的，这次修了这些：

- 更新运行环境时，不再显示“0 / 0 MB”。
- 引擎还在启动时，侧栏先显示上次的对话。
- 提示挪到顶栏下面，不再压住输入框。
- 切换底栏不震动了，四格收拢居中，各页的按钮一样大。
- ⋯ 和 ＋ 菜单看不到背后的字了；打开面板，后面的页面不再缩小。
- 打开旧对话再新建对话，首页标识不再消失。
- 无痕有动画了，幽灵按钮打开 app 就在，不用等引擎。
- 对话里能直接打开侧栏。
- 引擎启动时会整理运行记录，不容易再写满 64 MB。
- 「外观」页只留字号、明暗和配色，其余收进「更多外观」。

<sub>截图来自真机和测试渲染，真机的几张是改名前截的，私人内容打了码。原版截图里的图标和形象归原作者。</sub>

## 选一款适合你的

| | DSH Go 安卓版 | DSH Go 苹果版 | **DSH iPhone** |
|---|:---:|:---:|:---:|
| | **下载就能用** | **能用，但得折腾** | **也得折腾，但好用一点** |
| 安装 | APK | 未签名 IPA，自己签 | 源码，自己编 |
| 更新 | app 内更新 | 重新签名安装 | 重新编译安装 |
| 界面 | 功能很全，都摆在面上 | 同左 | 首页只剩问候和输入框 |
| 切换聊天、小屋、酒馆 | 模式图标 | 模式图标 | 底栏点一下 |
| 用量和对话设置 | 右侧面板 | 右侧面板 | 一个用量圈，一个 ⋯ 菜单 |
| 无痕对话 | — | — | 有 |
| 操控手机 | 无障碍 / Shizuku | 靠 LocalDevVPN，它已从 App Store 下架¹ | 靠 iCTRL，刷一次脸开工² |
| 关掉 app 后的本机提醒 | 没对比过 | — | 有 |
| 伙伴角色包 | 鲸娘素材包 | 鲸娘素材包 | 不带，自己导入 |
| 宠物角色包 | 自带 3 只 | 自带 3 只 | 不带，自己导入或去创意工坊下载 |

¹ 以前下载过的人还能从已购里重新下载，见上游 [#4176](https://github.com/ccch1mneyyy/dsh-go/issues/4176)。<br>
² 要先用 Mac 把[改过的 iCTRL](https://github.com/Inksdx/ictrl) 装到手机上。

## 和原版有什么不一样

引擎还是原版的，重做的是界面和操作方式，参考了 Claude 的 app。

原版的思路是把能做的都摆出来，你来挑。我们的思路是：**你想干什么，直接说；要用的时候，它就在那。** 功能没删，只是收起来了。

## 已知问题

你可以让 AI 跑一遍，然后问我为什么有这么多 bug。我知道。下面这些是已经知道的，晚点有空再改：

- 底栏第四格“电脑”是灰的，还没做。平板和电脑界面这一轮没设计，其他平台没验证过。
- 伙伴小屋不带素材包，要自己导入。全新安装时，要先导入带 Live2D 运行库的完整素材包，从创意工坊装伙伴才能成功。
- **付款拦截可能漏。** 付款按钮如果画在一大块混着别的文字的区域里，有可能认不出来。涉及钱的时候请盯着屏幕。
- 引擎记录在运行途中写满 64 MB 时，工具会停用，重启引擎就恢复。
- 退到后台后任务可能被 iOS 暂停。
- 手机重启后，iCTRL 要用的开发者组件需要重新挂载（连一次 Mac）。
- 粘贴输入会覆盖你当时的剪贴板。
- 伙伴的门廊（串门、信箱）还没开放，入口先收起来了。
- 旧的手机连接方式，代码还留在里面，只是用不到了。
- 测试用的对比截图没有放进来，因为里面还有原版的标识，所以截图对比类的测试现在跑不过。

不在上面的，欢迎[开 Issue](https://github.com/Inksdx/dsh-go-iphone/issues)。

## 给原作者

谢谢你做了 DSH Go，还把它开源。这一版先放出来，也是想让你看看我们改了什么。

原版的名称、图标、桌宠和伙伴素材都没有放进来。如果你愿意授权我们非商用地使用图标和素材包，请在 [#4675](https://github.com/ccch1mneyyy/dsh-go/issues/4675) 说一声，我们会标明作者和出处。不愿意也没关系，有哪里不合适，告诉我们就改。

## 怎么装

没有现成安装包，要自己编。需要：**Mac、Xcode 26、一个 Apple ID（免费的就行）、一台 iPhone（iOS 15 以上，我们只在 iOS 27 上用过）**，还有 Flutter 3.47.7、Python 3.11+、Homebrew、rustup。

1. iPhone 打开 Developer Mode：`Settings › Privacy & Security › Developer Mode`，按提示重启。
2. 拉源码，准备本机引擎（需要联网下载，不快，去接杯水）：

   ```sh
   brew install meson ninja llvm lld
   export PATH="$(brew --prefix llvm)/bin:$(brew --prefix lld)/bin:$PATH"
   git clone https://github.com/Inksdx/dsh-go-iphone && cd dsh-go-iphone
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

选自己的手机，`Product › Test`。同样是 7 天签名。然后在手机上允许 DSH iPhone 的配对请求。

想让 DSH iPhone 自己把 iCTRL 拉起来，要把 `app/ios/Runner/IOSPhoneICTRL.swift` 里的 `runnerBundleID` 换成你编出来的那个 iCTRL 的 Bundle ID；不换也能用，自己先打开 iCTRL 就行。

## 手机操控是怎么回事

iCTRL 在你的手机上开一个本机服务，DSH iPhone 和它配对后，AI 就能看屏幕、点按、打字。配对要你自己在通知里点允许。屏幕上的文字会发给你选的模型。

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

## 最后

喜欢的话，点个关注，点个小心心。

（GitHub 没有小心心。这是在玩梗，不用真点。）
