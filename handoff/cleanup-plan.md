# 清理计划：43 条

按 main 的 `84d06dd` 查的，只看 iPhone 上看得到的界面。**这里只有计划，一行代码都没改，也还没定下来做哪些。**

全部是读代码查出来的，没有在手机上点过。标了「要看手机」的，改之前先在手机上看一眼。

- 行号是 `84d06dd` 的。修复分支改过 `companion_page.dart`、`chat_screen.dart`、`home_shell.dart`、`sessions_drawer.dart`，这几个文件的行号会差几行，按名字找。
- `app/lib/l10n/app_zh.arb` 是生成的，文字要改 `app/lib/l10n/parts/` 里的，再跑 `python3 app/tool/l10n_merge.py`。
- 安卓、鸿蒙和电脑共用这些页面，写「iPhone 上不显示」的都只针对 iPhone。

| 批次 | 内容 | 编号 | 在哪做 |
| --- | --- | --- | --- |
| 第一批 | 会停引擎、丢东西或说错话 | 1 到 5 | 改代码不挑电脑，第 3 条要手机验 |
| 第二批 | 旧版手机操控 | 6 到 10 | 第 10 条要 Mac 编译 |
| 第三批 | 点了没用的 | 11 到 18 | 不挑电脑 |
| 第四批 | 重复的 | 19 到 30 | 不挑电脑 |
| 第五批 | 名字和说明不对的 | 31 到 41 | 不挑电脑 |
| 第六批 | 看不见的旧代码 | 42 | 最后做 |
| 单独定 | 酒馆左滑 | 43 | 先定做不做 |

建议先做第一到第三批，第六批可以不做。

## 第一批：会出事的

### 1. 工作区索引救援（删）

- **界面上：** 设置 › 本机引擎 › 工作区索引救援
- **位置：**
  - app/lib/ui/engine/engine_screen.dart:234
  - app/lib/state/engine_control.dart:62-71
  - app/ios/Runner/EngineChannel.swift（没有实现 setWorkspaceRecovery）
  - app/lib/l10n/parts/workspace_recovery_zh.arb
- **理由：** 点「启用并重启」，引擎会先停掉，后面一步 iPhone 没做，直接报错，引擎不会自己再起来。
- **打算怎么改：** iPhone 上不显示。引擎有问题时，用同一页的「重启」和「重置运行环境」。
- **代价：** 少一个引擎起不来时的自救办法；iPhone 上它本来就不能用，所以没有实际损失。安卓要保留。
- **把握：** 高

### 2. 移除素材会连你写的设定一起删（修）

- **界面上：** 伙伴小屋 › 她的菜单 › 更多 › 移除素材
- **位置：**
  - app/lib/ui/companion/companion_page.dart:4675-4696
  - app/lib/companion/companion_roster.dart:148-169
  - app/lib/l10n/parts/companion_zh.arb:86
- **理由：** 提示写的是「只删这台手机上的角色素材，聊天记录完好」，实际上还会清掉你给她起的名字和你写的设定。
- **打算怎么改：** 只删素材，名字和设定留着。
- **代价：** 删掉素材后，名字和设定会留在手机里；想清干净的人要另外手动删。
- **把握：** 高

### 3. 酒馆「存到相册」没存进相册（修）

- **界面上：** 酒馆舞台 › 本局 › 更多 › 导出成故事书 › 长图 › 存到相册
- **位置：**
  - app/lib/ui/tavern/tavern_storybook_page.dart:140-153, 276-278
  - app/lib/ui/share/share_export.dart:204
  - app/lib/ui/share/share_image_page.dart:155
  - app/ios/Runner/DshPlugin.swift:598
- **理由：** 图存到了 Files 里的 Whale Go 文件夹，却提示「已存到相册」。对话分享页的保存按钮走的也是同一条路。
- **打算怎么改：** 两处都真的存进相册。聊天图片的保存已经是对的，照着用就行。
- **代价：** 第一次保存会弹系统的相册权限；拒绝以后要给出提示。Files 里不再有这份图。
- **把握：** 高，要看手机

### 4. 语音识别写着「系统」，录音可能发给 DeepSeek（修）

- **界面上：** 设置 › 语音 › 识别方式
- **位置：**
  - app/lib/ui/settings/voice_settings_page.dart:107, 174-175
  - app/lib/ui/chat/voice/voice_controller.dart:377-401, 591
  - app/lib/speech/voice_cloud.dart:189-213
- **理由：** 页面固定写「系统」，也点不了。实际跑的是「自动」：没下载边说边出字的模型时用系统识别；下载了以后，如果登录了 DeepSeek 或者填了 API Key，录音会发给 DeepSeek。App 会提示一次「更换」，但是点过去没有东西可换。语音通话从来不用系统识别。
- **打算怎么改：** 显示真实的方式，让你能选「自动 / 系统 / DeepSeek」，并写清楚通话走哪一种。
- **代价：** 语音设置多出三个选项。选「系统」的人会用不到 DeepSeek 的识别。
- **把握：** 高

### 5. 门廊没开放，按钮却全在，还会用掉模型额度（修）

- **界面上：** 伙伴小屋的门廊（信箱、邻居、结契码），设置 › 伙伴小屋里的串门节奏、她自己接待客人、每天最多亲自接待、串门时可以聊起你们的事
- **位置：**
  - app/lib/companion/social/social_client.dart:41, 257
  - app/lib/ui/companion/social/porch_page.dart:98-104
  - app/lib/ui/companion/social/porch_sheets.dart:465-517
  - app/lib/ui/companion/social/porch_rhythm.dart:32-59
- **理由：** 串门、送信和结契用的服务器目前是关着的，这些都用不了。但是第一次打开门廊，她会自动写一张名片，这会用一次你的模型。
- **打算怎么改：** 服务器没开时把这些藏起来，也不自动写名片。代码留着，以后开了再放出来。「外出名片」「参与同频统计」「深潜隐身」不动。
- **代价：** 服务器没开期间，门廊里已经写好的名片暂时看不到。
- **把握：** 高

## 第二批：旧版手机操控

### 6. 旧连接的整套按钮（删）

- **界面上：** 设置 › 手机操控
- **位置：**
  - app/lib/ui/phone/phone_control_screen.dart:641-732（iOS 整页；剪贴板卡 PhoneLinkClipboardCard、本机连接 PhoneLinkSection、增强与清除 PhoneLinkExtrasSection 都在这里摆放）
  - app/lib/ui/phone/ios_phone_link_section.dart:46（剪贴板恢复卡）, 91（本机连接）, 292（XCTest 增强、自动化服务、清除凭据）；253 的 PhoneLinkIctrlCard 要留
- **理由：** 现在走的是 iCTRL。开了 iCTRL 以后，旧的这套不会当备用，有些旧状态反而可能挡住它。
- **打算怎么改：** 删掉：「本机连接」整张卡（导入配对文件、检查连接、开发者镜像的准备和挂载）、剪贴板恢复卡、XCTest 增强、iOS 自动化服务、清除配对凭据，还有让你接通 LocalDevVPN 的说明。 留下：总开关、iCTRL、完成后返回 Whale Go、每个任务授权一次和最长 30 分钟的说明。
- **代价：** 手机重启后，iCTRL 要用的开发者组件得重新挂载。旧卡片里的「挂载」是唯一不用 Mac 的办法，但是它要旧配对文件加 LocalDevVPN，而且 LocalDevVPN 已经从 App Store 下架了。删掉以后，重启就只能连一次 Mac。
- **把握：** 高，要看手机上现在显示的是哪一张卡

### 7. 两个开关合成一个（合并）

- **界面上：** 设置 › 手机操控，总开关和 iCTRL 开关
- **位置：**
  - app/lib/ui/phone/phone_control_screen.dart:641-732（总开关是 OverviewCard 右侧的 Switch）
  - app/lib/ui/phone/ios_phone_link_section.dart:253（iCTRL 开关）
- **理由：** 删掉旧的以后，只开总开关、不开 iCTRL，等于什么都没开。
- **打算怎么改：** 合成一个「手机操控」开关，第一次打开时直接带你配对 iCTRL。
- **代价：** 不能再单独关 iCTRL 而留着总开关。已经开过其中一个的人要做一次状态合并。
- **把握：** 高

### 8. AI 收到的说明书还是旧的（修）

- **界面上：** AI 收到的手机操控工具说明，界面上看不到。
- **位置：**
  - runtime/ios/phone/descriptions.mjs:3-18
- **理由：** 给 AI 看的手机操控说明里，写的是旧连接方式，会叫你去开「XCTest 增强」，一个字没提 iCTRL。只删按钮不改这里，AI 会让你去点一个不存在的按钮。
- **打算怎么改：** 改成 iCTRL 的说法，跟第 6 条一起做。
- **代价：** 要跟第 6 条一起发，不然界面和 AI 说的对不上。
- **把握：** 高

### 9. 其他还在讲旧方式的文字（修）

- **界面上：** 等待时的小提示「手机操控支持本机开发者连接」，还有几条报错。
- **位置：**
  - app/lib/l10n/parts/activity_zh.arb:864（activityTipIosPhoneControl）
  - app/lib/l10n/parts/ios_zh.arb:46, 105（iosPhoneLinkIntro、iosPhoneLinkErrorBusy）
  - app/lib/l10n/parts/phone_zh.arb:958, 960（phoneIosSetupHint、phoneIosNeedsSetup）
  - app/ios/Runner/IOSPhoneRunner.swift:223 附近
- **理由：** 这些文字讲的还是旧的本机开发者连接，跟 iCTRL 对不上。
- **打算怎么改：** 跟第 6 条一起换掉。
- **代价：** 中英文和其他语言的文字都要改，改完要重新生成。
- **把握：** 高

### 10. 旧的底层代码（删，放后面）

- **界面上：** 没有界面，是底层代码。
- **位置：**
  - 之后能删：app/ios/Runner/IOSPhoneDDI.swift、app/ios/Runner/IOSPhonePairingStore.swift、app/ios/Runner/IOSPhoneCoreDevice.swift、app/ios/Runner/IOSPhoneSelfRunner.swift、app/ios/Runner/IOSPhoneClipboard.swift；app/ios/Runner/IOSPhoneRunner.swift 的两条旧分支；app/ios/PhoneRunner/PhoneRunnerUITests.swift；app/ios/PhoneSelfRunnerNative/
  - 必须留：app/ios/Runner/IOSPhoneICTRL.swift、app/ios/Runner/IOSPhoneICTRLRoute.swift、app/ios/Runner/IOSPhoneBridge.swift、app/ios/Runner/IOSPhoneTaskConsent.swift、app/ios/Runner/IOSPhoneRPCDispatch.swift；app/ios/PhoneRunner/PhoneRunnerObservation.swift、PhoneRunnerBootstrap.swift；app/ios/Runner/IOSPhoneCoreActions.swift 的 requestForeground；IOSPhoneContinuousTime；app/ios/Runner/IOSPhoneLink.swift 里跟 iCTRL 有关的部分
  - 没有逐行列出行号：要按引用关系删，不是按行删
- **理由：** 旧连接的 Swift 代码和 iCTRL 混在几个文件里，iCTRL 还在用其中一部分。
- **打算怎么改：** 按钮删完、用几天没问题，再在 Mac 上删，删完要真机编译跑一次。
- **代价：** 要在 Mac 上编译、真机跑。删错会影响 iCTRL，所以放在最后。
- **把握：** 中

## 第三批：点了没用的

### 11. ＋ › 更多 › 手机操控（删）

- **界面上：** 聊天页 ＋ › 更多 › 手机操控
- **位置：**
  - app/lib/ui/chat/widgets/plus_panel.dart:251-257, 514-534
- **理由：** 这是安卓的「确认方式」，iPhone 上选了也存不下来，会提示没改成。
- **打算怎么改：** iPhone 上不显示。
- **代价：** iPhone 上没有损失；安卓保留。
- **把握：** 高

### 12. 终端（修）

- **界面上：** ⋯ › 更多 › 终端，对话详情右上角，全部功能里的终端
- **位置：**
  - app/lib/ui/chat/bar/conversation_menu.dart:253
  - app/lib/ui/session/session_detail_page.dart:290, 300, 480
  - app/lib/ui/terminal/terminal_page.dart:230-256
- **理由：** iPhone 自己的引擎开不了终端，三个入口都一样。连着电脑时是能用的。
- **打算怎么改：** 用本机时不显示，连上电脑再出现。
- **代价：** 只用本机时看不到终端入口，要连上电脑才出现。
- **把握：** 高，要看手机上现在报什么

### 13. 安装 Agent（修）

- **界面上：** 设置 › Agent，切换主机 › Agent 引擎
- **位置：**
  - app/lib/ui/remote/agents_page.dart:237-261（更新和安装按钮）
  - runtime/agent-host/lib/agents/agent-install.js:38-47（runtime/bridge/dsh-go-bridge/lib/agents/ 里有一份相同的）
  - runtime/ohos/process/child-process.mjs:11-14（spawn 等全部不可用）
- **理由：** 本机上点「安装」装 Claude Code、Codex 这些不会成功，因为 iPhone 不允许 App 另外启动程序。
- **打算怎么改：** 用本机时不给安装按钮，写「连接电脑后可用」。连上电脑以后照旧。
- **代价：** 只用本机时少了安装按钮，要用一句话说明原因。
- **把握：** 高，提示文字要看手机

### 14. 系统操作（删）

- **界面上：** 设置 › 界面和语言 › 全部功能 › 系统操作
- **位置：**
  - app/lib/ui/features/feature_catalog.dart:465-491, 547
- **理由：** 这是鸿蒙的页面，iPhone 上打开也用不了。
- **打算怎么改：** 换成手机操控。如果同意第 20 条，那一组整个都没了，就不用单独改。
- **代价：** iPhone 上没有损失；鸿蒙保留。
- **把握：** 高

### 15. 记忆检索（删）

- **界面上：** 伙伴小屋 › 她 › 记忆检索
- **位置：**
  - app/lib/ui/companion/companion_page.dart:4560-4563
  - app/lib/companion/companion_memory_embeddings.dart:24（只认安卓）
- **理由：** 只有安卓能用，iPhone 永远显示不支持。
- **打算怎么改：** iPhone 上不显示。
- **代价：** iPhone 上没有损失；安卓保留。
- **把握：** 高

### 16. 诊断里的两样（删）

- **界面上：** 设置 › 本机引擎 › 诊断
- **位置：**
  - app/lib/ui/settings/diagnostics_page.dart:139-141
  - app/ios/Runner/DiagnosticsChannel.swift:20-22
- **理由：** 「系统输入法诊断」点了总是说不支持；「自动故障分析」打开后收不到任何东西。
- **打算怎么改：** iPhone 上不显示。复制诊断信息、让 AI 看诊断、导出都留着。
- **代价：** iPhone 上没有损失；安卓保留。
- **把握：** 高

### 17. 隐私里的「文字识别」（删）

- **界面上：** 设置 › 隐私
- **位置：**
  - app/lib/ui/settings/privacy_page.dart:72-85
- **理由：** 整段讲的是 Google 的识别组件，iPhone 版没用它。下面那行点进去也没有对应的开关。
- **打算怎么改：** iPhone 上不显示。
- **代价：** iPhone 上没有损失；安卓保留。
- **把握：** 高

### 18. 全部功能里的「语音输入」「引用文件和对话」（删）

- **界面上：** 设置 › 界面和语言 › 全部功能
- **位置：**
  - app/lib/ui/features/feature_catalog.dart:171, 291-296, 351-358
- **理由：** 点了只是回到聊天页，什么都不会打开。
- **打算怎么改：** 删掉。输入框里的麦克风和 @ 就是它们。
- **代价：** 从「全部功能」里搜不到这两个名字了。
- **把握：** 高

## 第四批：重复的

### 19. ⋯ 菜单里跟别处一样的几行（删）

- **界面上：** 聊天页 ⋯
- **位置：**
  - app/lib/ui/chat/bar/conversation_menu.dart:200-228, 228-278
  - app/lib/ui/chat/widgets/plus_panel.dart:232-248
- **理由：** 「思考深度」打开的就是输入框旁边那个选模型的面板；「权限」「计划模式」「Agent 预设」跟 ＋ › 更多里的一样；「主机」「本机引擎」打开的是设置里的全局页面。
- **打算怎么改：** 发消息时要用的留在 ＋ 里，全局的留在设置里，⋯ 只留跟这个对话有关的，比如工作区、插件、执行在哪台机器。
- **代价：** 习惯从 ⋯ 改权限、计划模式和思考深度的人，要改到 ＋ 或模型面板里去点。 ⋯ 菜单的底色在修复分支里已经改成实色，跟这条不冲突。
- **把握：** 高

### 20. 全部功能最后一组（删）

- **界面上：** 设置 › 界面和语言 › 全部功能 › 设置
- **位置：**
  - app/lib/ui/features/feature_catalog.dart:200, 429-460
- **理由：** 从设置点进来，里面又放了模型、权限、远程主机和全部设置，等于绕一圈回到原地。
- **打算怎么改：** 删掉这一组。
- **代价：** 「全部功能」里不再有设置入口，要回设置页。
- **把握：** 高

### 21. 宠物画中画（合并）

- **界面上：** 设置 › 手机操控，和设置 › 宠物 › App 外显示
- **位置：**
  - app/lib/ui/phone/ios_pet_pip_section.dart:39-130
  - app/lib/ui/pets/overlay_settings_tile.dart:63-88
- **理由：** 两处改的是同一个设置。
- **打算怎么改：** 只留在宠物页，先把报错、开始和停止也搬过去。
- **代价：** 手机操控页看不到画中画了。报错和开始、停止没搬完整之前不能删旧的。
- **把握：** 高

### 22. 移除素材出现两次（删一个）

- **界面上：** 伙伴小屋，她的菜单 › 更多，和伙伴列表的 ⋯
- **位置：**
  - app/lib/ui/companion/companion_page.dart:2427, 4582-4590
- **理由：** 两处做的是同一件事，名字还不一样。
- **打算怎么改：** 只留伙伴列表里的，名字统一叫「从手机上移除」。跟第 2 条一起做。
- **代价：** 从她的菜单里要多点一步，到伙伴列表里移除。
- **把握：** 高

### 23. 「默认找谁帮忙」出现两次（删一个）

- **界面上：** 伙伴小屋的陪伴设置，和蜂巢页
- **位置：**
  - app/lib/ui/companion/companion_page.dart:4462
  - app/lib/ui/companion/companion_hive_sheet.dart:354-357
- **理由：** 两处改的是同一个设置。
- **打算怎么改：** 只留蜂巢页的。
- **代价：** 陪伴设置里少一个入口。
- **把握：** 高

### 24. 创意工坊在同一页出现两次（合并）

- **界面上：** 伙伴小屋 › 她
- **位置：**
  - app/lib/ui/companion/companion_page.dart:2476-2478, 4491-4497
- **理由：** 同一页里两个按钮打开同一个创意工坊。
- **打算怎么改：** 只留伙伴列表旁边那个。
- **代价：** 她的页面里少一个入口。
- **把握：** 中，要看手机

### 25. 酒馆「上一回合发了什么」（删一个，名字统一）

- **界面上：** 舞台 › 本局 › 更多，舞台 › 本回合，长按消息
- **位置：**
  - app/lib/ui/tavern/tavern_stage_panel.dart:409, 1486
  - app/lib/ui/tavern/tavern_chat_page.dart:1752
  - app/lib/ui/tavern/tavern_inspector_page.dart:81
- **理由：** 三个入口打开同一页，加上页面标题一共四种叫法。
- **打算怎么改：** 删掉「更多」里的，剩下两个都叫「看看发了什么」。
- **代价：** 「更多」里少一个入口。
- **把握：** 高

### 26. 酒馆设置里的「启动时进入」（删）

- **界面上：** 酒馆 › 设置 › 启动时进入
- **位置：**
  - app/lib/ui/tavern/tavern_settings_page.dart:392-402
- **理由：** 点了只是跳到全局的「界面和语言」，那里本来就有。
- **打算怎么改：** 删掉这一行。
- **代价：** 酒馆设置里少一个跳转。
- **把握：** 高

### 27. 全部功能里的「论坛」（删）

- **界面上：** 设置 › 界面和语言 › 全部功能 › 论坛
- **位置：**
  - app/lib/ui/features/feature_catalog.dart:362-374
- **理由：** 旁边的「社区」点进去，第一张卡片就是论坛。
- **打算怎么改：** 删掉「论坛」，从「社区」进。
- **代价：** 去论坛要从社区多点一步。
- **把握：** 中高

### 28. 本机引擎右上角的地球（删）

- **界面上：** 设置 › 本机引擎，右上角
- **位置：**
  - app/lib/ui/engine/engine_screen.dart:106-112
- **理由：** 打开的是网页版，「界面和语言」里已经有「打开网页版」。
- **打算怎么改：** 删掉这个按钮，网页版从「界面和语言」进。
- **代价：** 连着电脑时，少一个打开本机网页版的办法。
- **把握：** 中

### 29. 两个加模型渠道的地方（合并）

- **界面上：** 设置 › 模型，和设置 › Agent › 模型渠道
- **位置：**
  - app/lib/ui/remote/agents_page.dart:300-316, 355
- **理由：** 「模型渠道」是给 Claude Code 这些用的，本机装不了它们，留着容易填错地方。
- **打算怎么改：** 用本机时不显示，跟第 13 条一起做。
- **代价：** 只用本机时看不到「模型渠道」；连上电脑再出现。
- **把握：** 中

### 30. 网页版的设置散在四处（合并）

- **界面上：** 设置 › 界面和语言，首页样式、网页版、网页版显示、网页版发送
- **位置：**
  - app/lib/ui/settings/interface_page.dart:98-119（首页样式）, 119-140（网页版）, 250（网页版显示）, 261（网页版发送）
- **理由：** 同一类设置散在四个地方，不好找。
- **打算怎么改：** 收进一个「网页版」页面。功能都在，只是挪位置。
- **代价：** 老位置变了，要重新找一次；设置里的跳转和搜索定位要一起改。
- **把握：** 中，不急

## 第五批：名字和说明不对的

### 31. 「清空对话」其实是开新对话（改名）

- **界面上：** 伙伴小屋 › 她的菜单
- **位置：**
  - app/lib/ui/companion/companion_page.dart:4576
  - app/lib/l10n/parts/companion_zh.arb:82
- **理由：** 它不会清掉旧聊天记录，做的是开新对话，名字会吓到人。
- **打算怎么改：** 叫「开始新对话」。
- **代价：** 只改名字，没有功能损失。
- **把握：** 高

### 32. 「她的声音」会改掉所有朗读的声音（改名）

- **界面上：** 通话设置
- **位置：**
  - app/lib/ui/speech/call/call_backdrop.dart:344-354
  - app/lib/l10n/parts/speech_zh.arb:125（speechCallVoice）
- **理由：** 改的是所有朗读的声音，不只是她的。
- **打算怎么改：** 叫「朗读的声音」。
- **代价：** 只改名字，没有功能损失。
- **把握：** 高

### 33. 「实时字幕」（改名）

- **界面上：** 设置 › 语音
- **位置：**
  - app/lib/ui/settings/voice_settings_page.dart:217-224
  - app/lib/l10n/parts/speech_zh.arb:56（speechLiveSection）
- **理由：** iPhone 上它管的是说话时边说边出字，不是通话字幕。
- **打算怎么改：** iPhone 上它管的是说话时边说边出字，叫「边说边出字」，放到语音输入下面。
- **代价：** 只改名字和位置。安卓和鸿蒙的叫法要分开，因为那边它确实管通话字幕。
- **把握：** 高，跟第 4 条一起做

### 34. 引擎、Agent、智能体三个词混着用（改名）

- **界面上：** 全 App 的文字
- **位置：**
  - app/lib/l10n/parts/agent_backends_zh.arb:2（agentBackendGroup）
  - app/lib/l10n/parts/bots_zh.arb:72（botsAgentTeam）
  - app/lib/l10n/parts/catalog_zh.arb:46（catalogAgentTeam）
  - app/lib/l10n/parts/plugins_zh.arb:44（pluginsNamespaceAgentTeam）
- **理由：** 三个词指的东西互相重叠，看不出区别。
- **打算怎么改：** 「引擎」只指本机引擎；「Agent 引擎」改成「Agent」；「智能体团队」改成「Agent 团队」。
- **代价：** 多处文字一起改，各语言都要跟着改。
- **把握：** 高，用词你可以换

### 35. 远程主机有三种叫法（改名）

- **界面上：** 全 App 的文字
- **位置：**
  - app/lib/l10n/parts/catalog_zh.arb:71（catalogRemoteSummary）
  - app/lib/l10n/parts/remote_zh.arb:582, 583（remoteConnectComputer、remoteManageHosts）
  - app/lib/l10n/parts/common_zh.arb:50（commonRemoteHost）
- **理由：** 同一样东西有三种叫法。
- **打算怎么改：** 「连接电脑或服务器」「管理远程主机」「远程主机」统一叫「远程主机」。
- **代价：** 多处文字一起改，各语言都要跟着改。
- **把握：** 中

### 36. 设置里的「伙伴小屋」（改名）

- **界面上：** 设置 › 伙伴小屋
- **位置：**
  - app/lib/ui/settings/settings_screen.dart:324-331
- **理由：** 点进去只有「节奏与隐私」。
- **打算怎么改：** 直接叫「伙伴节奏与隐私」。
- **代价：** 只改名字，没有功能损失。
- **把握：** 高

### 37. 伙伴小屋里指错路的文字（修）

- **界面上：** 伙伴小屋里的说明文字、日志和记忆页，还有省电/精简模式里的「桌宠」
- **位置：**
  - app/lib/l10n/parts/companion_zh.arb:478, 498（提到「菜单」的两句）, 225（companionMemoryEdit「更新现况」）, 66（「她看屏说的」）
  - app/lib/ui/companion/companion_memory_page.dart:214-217
  - app/lib/ui/companion/companion_log.dart:653, 1432
  - app/lib/l10n/parts/slim_zh.arb:12（slimPets「桌宠」）
  - app/lib/ui/settings/slim_mode_section.dart:27
- **理由：** 有几句让你去「菜单」里找，那个菜单已经没了；添加记忆的窗口标题写成了「更新现况」；日志里「她看屏说的」在 iPhone 上永远是空的；宠物有时叫桌宠。
- **打算怎么改：** 去掉或改对这几句：不再提那个「菜单」；窗口标题改成「添加记忆」和「编辑记忆」；iPhone 上不显示「她看屏说的」；统一叫宠物。
- **代价：** 只改文字，没有功能损失。「她看屏说的」只在 iPhone 上藏起来。
- **把握：** 高

### 38. 酒馆里写错的说明（修）

- **界面上：** 酒馆里的显示方式和角色编辑页
- **位置：**
  - app/lib/l10n/parts/tavern_zh.arb:1574（tavernCanvasSubtitle）, 344（tavernEditKeeps）, 266, 1196, 1569-1573（显示方式的几套叫法）
- **理由：** 「整页画布」说禁用项在上方，其实在下方的「安全」里；角色编辑页说世界书不能改，其实在「配置」里能改；卡片的显示方式有三套名字。
- **打算怎么改：** 改对，显示方式统一叫「文字 / 消息网页 / 整页画布」。
- **代价：** 只改文字，没有功能损失。
- **把握：** 高

### 39. 酒馆「让角色掷骰」关掉后，你自己也掷不了（修）

- **界面上：** 酒馆 › 工具设置，和舞台输入框上面的骰子
- **位置：**
  - app/lib/ui/tavern/tavern_chat_page.dart:3004-3007
  - packages/dsh_tavern/lib/src/store/tool_store.dart:1815
- **理由：** 关掉的本来只该是角色掷骰，现在连你自己的骰子也掷不了。
- **打算怎么改：** 这个开关只管角色，你自己的骰子照样能掷。
- **代价：** 开关的含义变窄，说明文字要一起改。
- **把握：** 高

### 40. 酒馆输入框上面的两种小按钮，点法是反的（修）

- **界面上：** 酒馆舞台，输入框上面
- **位置：**
  - app/lib/ui/tavern/tavern_chat_page.dart:1413（导演建议）, 1508, 1565（快速回复）, 2968-2990
- **理由：** 「导演建议」点一下是填进输入框，长按才发；「快速回复」点一下就发，长按才是填。
- **打算怎么改：** 都改成点一下填、长按发，免得误发。
- **代价：** 习惯「快速回复」点一下就发的人，要改成长按。
- **把握：** 中高，要看手机

### 41. 小提示里的「定时任务」（改名）

- **界面上：** 等待回复时的小提示
- **位置：**
  - app/lib/ui/chat/activity_copy.dart:217-256
  - app/lib/l10n/parts/activity_zh.arb:856（activityTipSchedules）
- **理由：** App 里这个功能叫「自动化任务」，小提示里叫「定时任务」。
- **打算怎么改：** App 里叫「自动化任务」，跟着改。
- **代价：** 只改文字，没有功能损失。
- **把握：** 高

## 第六批：看不见的旧代码

### 42. 没有入口的旧代码（删）

- **界面上：** 界面上看不到
- **位置：**
  - 只剩注释的空文件：app/lib/ui/shell/quick_panel.dart、app/lib/ui/settings/quick_panel_items_sheet.dart、app/lib/ui/session/conversation_panel.dart（文件里自己写着要删）
  - app/lib/ui/settings/search/settings_search_page.dart（360 行，界面里没有入口，测试还在引用）
  - app/lib/ui/companion/companion_section_nav.dart（236 行）、companion_tab_layer.dart（176 行）、companion_drawer_row.dart（148 行，测试还在引用）
  - app/lib/ui/shell/drawer/drawer_filter_bar.dart:22（DrawerFilterBar；桌面侧栏 app/lib/desktop/ui/desktop_sidebar.dart 还在用，不能整个文件删）
- **理由：** 旧的快捷面板、设置搜索页、侧栏筛选条、小屋旧的标签栏，还有大约 300 条没用到的中文文字。你看不到，留着只是让以后改起来更乱。
- **打算怎么改：** 前面都改完再删，删一批跑一次检查。
- **代价：** 删得越多，以后搬原版更新时冲突越多。你要是还想跟原版，这批可以不做。
- **把握：** 中。没用到的文字是按名字对出来的，删之前要再核一遍。

## 单独定：酒馆左滑

### 43. 酒馆里左滑最新一条回复，会马上重新生成

- **界面上：** 酒馆舞台，最新一条回复
- **位置：**
  - app/lib/ui/tavern/tavern_chat_page.dart:2673, 3046-3064
- **理由：** 滑一下就花一次模型的钱，而且跟从右边滑出舞台的手势很近，容易误触。 不过代码里写明是故意的，很多酒馆软件也这样，所以没有直接列进前面几批。
- **打算怎么改：** 左滑只在已有的几条回复之间切换，重新生成改用按钮。这条还没定。
- **代价：** 习惯左滑重新生成的人，要多点一次按钮。
- **把握：** 中，要看手机

## 查过，没问题的

首页、侧栏的搜索和对话列表、长按菜单、用量圆环、切换主机、远程主机、SSH、扫码、引擎的启动停止和重启、Linux 环境、权限、模型默认值、插件、自动化任务、网页模式、蜂巢、电脑操控、通知和后台运行。

## 没细查的

- 主题编辑和主题包、消息长按菜单、斜杠命令、性能页。
- iPad 和电脑的界面。
- 系统权限 › 通知里的「应用在运行时会提醒你」，可能过时了，要在手机上看一眼。
