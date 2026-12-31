# 测试记录

2026-12-31，Linux x64 云端。没有 Mac，没有手机。

## 版本和命令

- Flutter 3.47.7 stable（`abaf9c5237`），Dart 3.13.5
- Node v22.24.0
- 中文字体用系统的 Noto CJK，路径从 `DSH_TEST_FONT_DIR` 传进去

```sh
cd app
flutter pub get
flutter analyze --no-pub

# 完整测试
DSH_TEST_FONT_DIR=/usr/share/fonts/opentype/noto \
  flutter test --no-pub -j 3 --file-reporter json:result.json

# 单个文件
flutter test --no-pub test/shell/shell_logic_test.dart

# 引擎记录（在仓库根目录）
node --test runtime/tests/ohos/lifecycle-journal-compact.test.mjs
```

## 改动前（`84d06dd`）

- 静态检查：0 个问题。
- 完整测试：1724 个文件，21368 条。19471 条通过，862 条跳过，**1035 条失败**，分在 133 个文件里。
- 1035 条里：
  - 1027 条是缺对比截图。仓库没放截图，所以必定失败。
  - 5 条也在截图测试里，但是在比图之前就出错了，找不到要点的东西：
    - `test/landscape/landscape_golden_test.dart`：phone_drawer (light)
    - `test/shell/shell_golden_test.dart`：settings_appearance (dark)、(light)，settings_appearance_large_text (dark)、(light)
  - 3 条跟截图无关：
    - `test/chat/conversation_bar_test.dart`：an agent's 用量 says 上下文 once and keeps the tokens spent; its to-do list has a row（等动画停下来时超时）
    - `test/remote/gateway_p2p_test.dart`：seamless relay -> p2p handover survives host closing old relay wire right before upgradeToP2p resolves
    - `test/remote/remote_bootstrap_test.dart`：environment overrides reach the scripts (live-test isolation)（可能跟云端环境有关，没查）

完整名单在最后。

## 改动后，跑过的

- 静态检查：8 条都改完后，0 个问题。
- 只跑了跟改动有关的测试，不是全部：

| 测试 | 结果 |
| --- | --- |
| `test/shell/shell_logic_test.dart` | 通过 |
| `test/state/session_list_disk_test.dart` | 通过 |
| `test/shell/drawer_engine_start_test.dart`（新增） | 通过 |
| `test/desktop/desktop_chrome_craft_test.dart` | 通过 |
| `test/chat/notice_clears_composer_test.dart`（新增） | 通过 |
| `test/chat/fork_toast_test.dart` | 只有 2 条截图对比失败，改动前也失败 |
| `test/modes/`、`test/feel/`、`test/hive/hive_key_test.dart` | 69 条全过 |
| `ios_feel_test`、`plus_panel_test`、`plus_panel_semantics_action_test`、`new_seams_test`、`native_v15_*`（5 个文件里具体跑了哪几个没记清，请重跑） | 只有 plus_panel 的截图对比失败，改动前也失败 |
| `test/chat/conversation_bar_test.dart` | 43 过，13 失败：12 条截图对比，加上上面那条「用量」。改动前都失败 |
| `test/chat/logo_after_conversation_test.dart`（新增） | 通过 |
| `incognito_widgets_test`、`incognito_page_test`、`conversation_back_test`、`chat_header_geometry_test` | 26 过，2 条截图对比失败 |
| `runtime/tests/ohos/lifecycle-journal-compact.test.mjs`（新增） | 4 条全过 |
| 引擎的 `lifecycle-forget-session` 测试 | 12 条全过 |
| `python3 tooling/check_docs_hygiene.py` | 通过 |

拿新测试去跑原来的代码，看它抓不抓得到问题：

- 首页标识、切换震动、底栏宽度：在原来的代码上会失败，说明抓得到。
- 「弹出面板时页面不动」和无痕动画：没有拿去跑原来的代码。

## 改动后，没跑的

- **完整测试没跑。** 所以没有和改动前的 1035 条逐条对比过。
- 这几个测试文件改过，但是没有留下逐个文件的结果，请当作没跑：
  - `test/chat/composer_insert_flow_test.dart`
  - `test/chat/composer_toast_test.dart`
  - `test/common/notice_queue_test.dart`
  - `test/drawer/drawer_folder_owner_test.dart`
  - `test/drawer/drawer_notice_geometry_test.dart`
- `runtime/tests/ohos/lifecycle-journal.test.mjs` 没跑，云端缺它要用的原生组件。
- `runtime/` 下的其他测试没跑，改动前也没跑。
- iOS 编译、`app/ios/RunnerTests`、模拟器和真机都没跑。
- 安卓编译没跑。

## 改动前的完整失败名单

1035 条，按文件排，括号里是这个文件失败的条数。路径从 `app/` 开始算。

```text
test/access/access_golden_test.dart  (20)
  - access_pick (dark)
  - access_pick (en)
  - access_pick (light)
  - access_pick_voice_metered (light)
  - access_summary (dark)
  - access_summary (en dark)
  - access_summary (en)
  - access_summary (light)
  - access_summary_finish_failed (dark)
  - access_summary_finish_failed (light)
  - access_walk (dark)
  - access_walk (light)
  - access_walk_restricted (dark)
  - access_walk_restricted (en)
  - access_walk_restricted (light)
  - access_walk_retry (light)
  - access_walk_vendor (dark)
  - access_walk_vendor (light)
  - system_access (dark)
  - system_access (light)
test/access/phone_mode_golden_test.dart  (6)
  - en_phone_mode_auto (dark)
  - en_phone_mode_auto (light)
  - phone_mode (dark)
  - phone_mode (light)
  - phone_mode_auto (dark)
  - phone_mode_auto (light)
test/account/account_golden_test.dart  (18)
  - account_signed_in (dark)
  - account_signed_in (light)
  - account_signed_out (dark)
  - account_signed_out (light)
  - account_signing_in (dark)
  - account_signing_in (light)
  - account_tile (dark)
  - account_tile (light)
  - connect_choose (dark)
  - connect_choose (light)
  - connect_failure (dark)
  - connect_failure (light)
  - connect_returned (dark)
  - connect_returned (light)
  - connect_starting (dark)
  - connect_starting (light)
  - connect_waiting (dark)
  - connect_waiting (light)
test/agents/lineage_test.dart  (6)
  - golden: child conversation (dark)
  - golden: child conversation (light)
  - golden: details tab (dark)
  - golden: details tab (light)
  - golden: header and sheet (dark)
  - golden: header and sheet (light)
test/agents/team_page_test.dart  (8)
  - team_members (dark)
  - team_members (light)
  - team_messages (dark)
  - team_messages (light)
  - team_off (dark)
  - team_off (light)
  - team_tasks (dark)
  - team_tasks (light)
test/agents/thinking_translate_test.dart  (4)
  - golden: offer (dark)
  - golden: offer (light)
  - golden: translated reasoning (dark)
  - golden: translated reasoning (light)
test/bots/bots_golden_test.dart  (16)
  - bot_chat (dark)
  - bot_chat (light)
  - bot_details (dark)
  - bot_details (light)
  - bots_home (dark)
  - bots_home (light)
  - bots_home_install (dark)
  - bots_home_install (light)
  - new_bot (dark)
  - new_bot (light)
  - new_room_sheet (dark)
  - new_room_sheet (light)
  - room_chat_mention (dark)
  - room_chat_mention (light)
  - room_details (dark)
  - room_details (light)
test/chat/activity_strip_golden_test.dart  (2)
  - goldens (dark) states
  - goldens (light) states
test/chat/artifact_golden_test.dart  (12)
  - Markdown preview (dark)
  - Markdown preview (light)
  - Office conversion wait (dark)
  - Office conversion wait (light)
  - PDF preview (dark)
  - PDF preview (light)
  - artifact actions sheet (dark)
  - artifact actions sheet (light)
  - artifact cards (dark)
  - artifact cards (light)
  - session artifacts page (dark)
  - session artifacts page (light)
test/chat/chat_components_golden_test.dart  (2)
  - chat components (dark)
  - chat components (light)
test/chat/chat_features_test.dart  (16)
  - goldens (dark) conversation with change cards
  - goldens (dark) diff page
  - goldens (dark) feature sheet
  - goldens (dark) low balance banner
  - goldens (dark) model sheet
  - goldens (dark) model sheet without a key
  - goldens (dark) slash palette
  - goldens (dark) usage sheet with balance
  - goldens (light) conversation with change cards
  - goldens (light) diff page
  - goldens (light) feature sheet
  - goldens (light) low balance banner
  - goldens (light) model sheet
  - goldens (light) model sheet without a key
  - goldens (light) slash palette
  - goldens (light) usage sheet with balance
test/chat/chat_golden_test.dart  (12)
  - auto-approve mode (dark)
  - auto-approve mode (light)
  - conversation with approval (dark)
  - conversation with approval (en)
  - conversation with approval (light)
  - conversation, full transcript (dark)
  - conversation, full transcript (light)
  - empty new chat (dark)
  - empty new chat (en)
  - empty new chat (light)
  - streaming answer (dark)
  - streaming answer (light)
test/chat/chat_shell_test.dart  (2)
  - send options sheet (dark)
  - send options sheet (light)
test/chat/composer_mention_picker_test.dart  (4)
  - golden: chips in the draft (dark)
  - golden: chips in the draft (light)
  - golden: picker over the chat (dark)
  - golden: picker over the chat (light)
test/chat/composer_mention_test.dart  (2)
  - golden: sent and sending bubbles (dark)
  - golden: sent and sending bubbles (light)
test/chat/composer_voice_test.dart  (2)
  - golden: mic, then dictating (dark)
  - golden: mic, then dictating (light)
test/chat/conversation_bar_test.dart  (13)
  - an agent's 用量 says 上下文 once and keeps the tokens spent; its to-do list has a row
  - goldens (dark) a very long title, running, nearly full
  - goldens (dark) an external agent, ⋯ open
  - goldens (dark) disconnected
  - goldens (dark) the bar
  - goldens (dark) ⋯ open, then 更多
  - goldens (dark) 用量
  - goldens (light) a very long title, running, nearly full
  - goldens (light) an external agent, ⋯ open
  - goldens (light) disconnected
  - goldens (light) the bar
  - goldens (light) ⋯ open, then 更多
  - goldens (light) 用量
test/chat/dock/dock_golden_test.dart  (16)
  - goldens (dark) Android folded glass over contrasting wallpaper
  - goldens (dark) deck: todo, goal, strip folded into one row, then spread
  - goldens (dark) goal sheet
  - goldens (dark) goal sheet, blocked
  - goldens (dark) stack, checklist open
  - goldens (dark) stack: todo, goal, strip, composer over the chat
  - goldens (dark) states
  - goldens (dark) 清除 confirmation
  - goldens (light) Android folded glass over contrasting wallpaper
  - goldens (light) deck: todo, goal, strip folded into one row, then spread
  - goldens (light) goal sheet
  - goldens (light) goal sheet, blocked
  - goldens (light) stack, checklist open
  - goldens (light) stack: todo, goal, strip, composer over the chat
  - goldens (light) states
  - goldens (light) 清除 confirmation
test/chat/dsh_ui/dsh_ui_app_golden_test.dart  (2)
  - dsh-app states (dark)
  - dsh-app states (light)
test/chat/dsh_ui/dsh_ui_charts4_golden_test.dart  (8)
  - dsh-ui charts4 flows (dark)
  - dsh-ui charts4 flows (light)
  - dsh-ui charts4 markets (dark)
  - dsh-ui charts4 markets (light)
  - dsh-ui charts4 plans (dark)
  - dsh-ui charts4 plans (light)
  - dsh-ui charts4 wide chart scrolled full screen (dark)
  - dsh-ui charts4 wide chart scrolled full screen (light)
test/chat/dsh_ui/dsh_ui_charts_golden_test.dart  (6)
  - dsh-ui charts grids (dark)
  - dsh-ui charts grids (light)
  - dsh-ui charts points (dark)
  - dsh-ui charts points (light)
  - dsh-ui charts stacks (dark)
  - dsh-ui charts stacks (light)
test/chat/dsh_ui/dsh_ui_dialect_golden_test.dart  (2)
  - genui dialect (dark)
  - genui dialect (light)
test/chat/dsh_ui/dsh_ui_fullscreen_golden_test.dart  (6)
  - expand keys on cards (dark)
  - expand keys on cards (light)
  - full-screen plot (dark)
  - full-screen plot (light)
  - full-screen table (dark)
  - full-screen table (light)
test/chat/dsh_ui/dsh_ui_golden_test.dart  (8)
  - dsh-ui answers (dark)
  - dsh-ui answers (light)
  - dsh-ui content (dark)
  - dsh-ui content (light)
  - dsh-ui display (dark)
  - dsh-ui display (light)
  - dsh-ui states (dark)
  - dsh-ui states (light)
test/chat/dsh_ui/dsh_ui_live_golden_test.dart  (6)
  - dsh-ui live more (dark)
  - dsh-ui live more (light)
  - dsh-ui live quiz (dark)
  - dsh-ui live quiz (light)
  - dsh-ui live tools (dark)
  - dsh-ui live tools (light)
test/chat/dsh_ui/dsh_ui_stream_golden_test.dart  (2)
  - dsh-ui streaming (dark)
  - dsh-ui streaming (light)
test/chat/dsh_ui/dsh_ui_tools_golden_test.dart  (2)
  - dsh-ui tools (dark)
  - dsh-ui tools (light)
test/chat/empty_actions_test.dart  (6)
  - goldens (dark) 360dp, large text
  - goldens (dark) connected, in a workspace
  - goldens (dark) engine unreachable
  - goldens (light) 360dp, large text
  - goldens (light) connected, in a workspace
  - goldens (light) engine unreachable
test/chat/fork_toast_test.dart  (2)
  - golden: fork toast (dark)
  - golden: fork toast (light)
test/chat/header_schedule_golden_test.dart  (4)
  - goldens (dark) one task: its sheet
  - goldens (dark) several tasks: the list
  - goldens (light) one task: its sheet
  - goldens (light) several tasks: the list
test/chat/home_composer_test.dart  (4)
  - pictures: the new chat page (dark)
  - pictures: the new chat page (light)
  - pictures: the ＋ card and 更多 (dark)
  - pictures: the ＋ card and 更多 (light)
test/chat/incognito_widgets_test.dart  (2)
  - ghost key, then the notice and ✕ (dark)
  - ghost key, then the notice and ✕ (light)
test/chat/markdown_golden_test.dart  (8)
  - a reply mid-stream (dark)
  - a reply mid-stream (light)
  - headings, lists, quotes and alerts (dark)
  - headings, lists, quotes and alerts (light)
  - reply with maths and images (dark)
  - reply with maths and images (light)
  - tables, code and the rest (dark)
  - tables, code and the rest (light)
test/chat/message_flow_test.dart  (4)
  - golden: a quoted question's bubble (dark)
  - golden: a quoted question's bubble (light)
  - golden: the last reply's row (dark)
  - golden: the last reply's row (light)
test/chat/message_menu_test.dart  (4)
  - golden: a picture's menu (dark)
  - golden: a picture's menu (light)
  - golden: a reply's menu (dark)
  - golden: a reply's menu (light)
test/chat/model_sheet_test.dart  (6)
  - goldens (dark) a model without efforts
  - goldens (dark) crowded channels
  - goldens (dark) two channels, effort shown
  - goldens (light) a model without efforts
  - goldens (light) crowded channels
  - goldens (light) two channels, effort shown
test/chat/plus_panel_test.dart  (8)
  - goldens card at 320 ×1.3 (dark)
  - goldens card at 320 ×1.3 (light)
  - goldens permission pill (dark)
  - goldens permission pill (light)
  - goldens 更多 with 本对话 and 手机操控 (dark)
  - goldens 更多 with 本对话 and 手机操控 (light)
  - goldens 本对话的权限 (dark)
  - goldens 本对话的权限 (light)
test/chat/quote_test.dart  (2)
  - golden: quote chip, then with attachments (dark)
  - golden: quote chip, then with attachments (light)
test/chat/run_info_golden_test.dart  (16)
  - goldens (dark) change page
  - goldens (dark) finished turn
  - goldens (dark) finished turn, process open
  - goldens (dark) running turn
  - goldens (dark) step detail: a command that waited for approval
  - goldens (dark) step detail: a model request
  - goldens (dark) trajectory sheet
  - goldens (dark) trajectory sheet, running
  - goldens (light) change page
  - goldens (light) finished turn
  - goldens (light) finished turn, process open
  - goldens (light) running turn
  - goldens (light) step detail: a command that waited for approval
  - goldens (light) step detail: a model request
  - goldens (light) trajectory sheet
  - goldens (light) trajectory sheet, running
test/chat/secret_mask_golden_test.dart  (2)
  - masked credentials (dark)
  - masked credentials (light)
test/chat/tool_images_test.dart  (4)
  - golden en_tool_images_dark
  - golden en_tool_images_light
  - golden tool_images_dark
  - golden tool_images_light
test/common/risk_notice_test.dart  (5)
  - goldens 320 wide, 2x text (light)
  - goldens high (dark)
  - goldens high (light)
  - goldens medium (dark)
  - goldens medium (light)
test/common/sheet_dismissal_test.dart  (4)
  - golden single affordance Brightness.dark SheetDismissal.button
  - golden single affordance Brightness.dark SheetDismissal.drag
  - golden single affordance Brightness.light SheetDismissal.button
  - golden single affordance Brightness.light SheetDismissal.drag
test/community/community_page_test.dart  (4)
  - group sheet golden (dark)
  - group sheet golden (light)
  - hub golden (dark)
  - hub golden (light)
test/cordis/cordis_page_test.dart  (6)
  - goldens cordis (dark)
  - goldens cordis (light)
  - goldens cordis_empty (dark)
  - goldens cordis_empty (light)
  - goldens cordis_sheet (dark)
  - goldens cordis_sheet (light)
test/diagnostics/diagnostics_export_ui_test.dart  (4)
  - diagnostics_export_busy (dark)
  - diagnostics_export_busy (light)
  - diagnostics_export_sheet (dark)
  - diagnostics_export_sheet (light)
test/drawer/drawer_golden_test.dart  (15)
  - drawer_archive_undo (dark)
  - drawer_archive_undo (light)
  - drawer_archive_undo_bulk (dark)
  - drawer_archive_undo_bulk (light)
  - drawer_g9_empty (dark)
  - drawer_g9_empty (light)
  - drawer_g9_folder_editor (dark)
  - drawer_g9_folder_editor (light)
  - drawer_g9_folders (dark)
  - drawer_g9_folders (en)
  - drawer_g9_folders (light)
  - drawer_g9_marks (dark)
  - drawer_g9_marks (light)
  - drawer_g9_select (dark)
  - drawer_g9_select (light)
test/engine_settings/engine_settings_golden_test.dart  (20)
  - agent_loop_locked (dark)
  - agent_loop_locked (light)
  - engine_settings_hub (dark)
  - engine_settings_hub (light)
  - general_settings (dark)
  - general_settings (light)
  - number_sheet (dark)
  - number_sheet (light)
  - plugin_inventory (dark)
  - plugin_inventory (light)
  - plugin_inventory_sheet (dark)
  - plugin_inventory_sheet (light)
  - plugin_settings_generated (dark)
  - plugin_settings_generated (light)
  - shell_settings (dark)
  - shell_settings (light)
  - subagent_settings (dark)
  - subagent_settings (light)
  - web_search_settings (dark)
  - web_search_settings (light)
test/features/features_pages_test.dart  (14)
  - goldens (dark) agent presets
  - goldens (dark) all features
  - goldens (dark) jobs
  - goldens (dark) permission
  - goldens (dark) schedule detail
  - goldens (dark) schedules
  - goldens (dark) skills
  - goldens (light) agent presets
  - goldens (light) all features
  - goldens (light) jobs
  - goldens (light) permission
  - goldens (light) schedule detail
  - goldens (light) schedules
  - goldens (light) skills
test/features/preset_editor_test.dart  (6)
  - goldens (dark) custom preset sheet
  - goldens (dark) new preset
  - goldens (dark) tool switches
  - goldens (light) custom preset sheet
  - goldens (light) new preset
  - goldens (light) tool switches
test/features/schedule_editor_test.dart  (6)
  - goldens (dark) edit, weekly in another zone
  - goldens (dark) new task
  - goldens (dark) time-zone sheet
  - goldens (light) edit, weekly in another zone
  - goldens (light) new task
  - goldens (light) time-zone sheet
test/features/session_export_test.dart  (2)
  - golden (dark)
  - golden (light)
test/features/skill_use_test.dart  (2)
  - golden: skill sheet (dark)
  - golden: skill sheet (light)
test/files/files_golden_test.dart  (18)
  - Markdown with front matter (dark)
  - Markdown with front matter (light)
  - ZIP (dark)
  - ZIP (light)
  - files page (dark)
  - files page (light)
  - files page in a folder (dark)
  - files page in a folder (light)
  - files search (dark)
  - files search (light)
  - large file (dark)
  - large file (light)
  - sound (dark)
  - sound (light)
  - table preview (dark)
  - table preview (light)
  - unsupported file (dark)
  - unsupported file (light)
test/forum/forum_golden_test.dart  (14)
  - forum_account (dark)
  - forum_account (light)
  - forum_composer (dark)
  - forum_composer (light)
  - forum_home (dark)
  - forum_home (light)
  - forum_home_signed_out (dark)
  - forum_home_signed_out (light)
  - forum_notifications (dark)
  - forum_notifications (light)
  - forum_sign_in (dark)
  - forum_sign_in (light)
  - forum_topic (dark)
  - forum_topic (light)
test/icons/app_icons_test.dart  (2)
  - glyph sheet (dark)
  - glyph sheet (light)
test/integration/wiring_test.dart  (10)
  - goldens all features, every group (dark)
  - goldens all features, every group (light)
  - goldens drawer_ds_bot (dark)
  - goldens drawer_ds_bot (light)
  - goldens lapsed sign-in row (dark)
  - goldens lapsed sign-in row (light)
  - goldens new chat in a workspace (dark)
  - goldens new chat in a workspace (light)
  - goldens one-shot child, read-only (dark)
  - goldens one-shot child, read-only (light)
test/landscape/landscape_golden_test.dart  (16)
  - phone_chat (dark)
  - phone_chat (light)
  - phone_chat_keyboard (light)
  - phone_chat_keyboard_draft (dark)
  - phone_chat_keyboard_draft (light)
  - phone_detail_page (light)
  - phone_drawer (light)
  - phone_settings (dark)
  - phone_settings (light)
  - phone_share_image (light)
  - phone_share_panel (light)
  - w1280_search (light)
  - w1280_terminal (light)
  - w600_chat (light)
  - w840_chat (dark)
  - w840_chat (light)
test/launch/launch_golden_test.dart  (20)
  - hand-over frame (dark)
  - hand-over frame (light)
  - the whale at 1120 ms (dark)
  - the whale at 1120 ms (light)
  - the whale at 120 ms (dark)
  - the whale at 120 ms (light)
  - the whale at 1480 ms (dark)
  - the whale at 1480 ms (light)
  - the whale at 1800 ms (dark)
  - the whale at 1800 ms (light)
  - the whale at 2080 ms (dark)
  - the whale at 2080 ms (light)
  - the whale at 3050 ms (dark)
  - the whale at 3050 ms (light)
  - the whale at 420 ms (dark)
  - the whale at 420 ms (light)
  - the whale at 4300 ms (dark)
  - the whale at 4300 ms (light)
  - the whale at 780 ms (dark)
  - the whale at 780 ms (light)
test/launch/launch_icon_test.dart  (6)
  - golden: frost at the hand-over (13+, its own splash theme)
  - golden: ink at the hand-over (13+, its own splash theme)
  - golden: mist at the hand-over (13+, its own splash theme)
  - golden: night at the hand-over (13+, its own splash theme)
  - golden: night, no system icon, coming in (dark)
  - golden: night, no system icon, coming in (light)
test/media/generate_mode_test.dart  (10)
  - goldens 320dp at 1.3×: capsule and sheet (dark)
  - goldens 320dp at 1.3×: capsule and sheet (light)
  - goldens capsule beside the permission ⚠ (dark)
  - goldens capsule beside the permission ⚠ (light)
  - goldens generation mode unavailable (dark)
  - goldens generation mode unavailable (light)
  - goldens parameter sheet, image (dark)
  - goldens parameter sheet, image (light)
  - goldens parameter sheet, video (dark)
  - goldens parameter sheet, video (light)
test/media/media_golden_test.dart  (12)
  - 320dp at 1.3× (dark)
  - 320dp at 1.3× (light)
  - a generation request in the chat (dark)
  - a generation request in the chat (light)
  - portrait batches n = 1–4 (dark)
  - portrait batches n = 1–4 (light)
  - running, refused, unauthorized, three of four (dark)
  - running, refused, unauthorized, three of four (light)
  - viewer (dark)
  - viewer (light)
  - wide batches n = 1–4, a video and a gone file (dark)
  - wide batches n = 1–4, a video and a gone file (light)
test/notify/background_net_test.dart  (4)
  - golden blocked (dark)
  - golden blocked (light)
  - golden intro (dark)
  - golden intro (light)
test/notify/notify_golden_test.dart  (12)
  - notify_banner_over_page (dark)
  - notify_banner_over_page (light)
  - notify_banners (dark)
  - notify_banners (light)
  - notify_settings (dark)
  - notify_settings (light)
  - notify_settings_blocked (dark)
  - notify_settings_blocked (light)
  - notify_settings_off (dark)
  - notify_settings_off (light)
  - notify_tile (dark)
  - notify_tile (light)
test/onboarding/local_chat_golden_test.dart  (4)
  - no runtime on this phone (dark)
  - no runtime on this phone (en)
  - no runtime on this phone (light)
  - stopped, auto start off (light)
test/onboarding/local_optional_golden_test.dart  (17)
  - drawer_missing (dark)
  - drawer_missing (light)
  - engine_missing (dark)
  - engine_missing (en)
  - engine_missing (light)
  - host_sheet_missing (dark)
  - host_sheet_missing (en)
  - host_sheet_missing (light)
  - install_confirm (dark)
  - install_confirm (en)
  - install_confirm (light)
  - runtime_choice (dark)
  - runtime_choice (en)
  - runtime_choice (light)
  - runtime_choice_full (light)
  - runtime_choice_small (light)
  - setup_failed_remote (light)
test/onboarding/parallel_setup_golden_test.dart  (22)
  - setup_appearance (dark)
  - setup_appearance (en)
  - setup_appearance (light)
  - setup_appearance_low_end (light)
  - setup_await_sign_in (dark)
  - setup_await_sign_in (light)
  - setup_capsule_failed (light)
  - setup_connect (dark)
  - setup_connect (light)
  - setup_slim (dark)
  - setup_slim (en)
  - setup_slim (light)
  - setup_slim_pick (dark)
  - setup_slim_pick (en)
  - setup_slim_pick (light)
  - setup_status_sheet (dark)
  - setup_status_sheet (light)
  - setup_status_sheet_failed (dark)
  - setup_status_sheet_failed (en)
  - setup_status_sheet_failed (light)
  - setup_waiting (dark)
  - setup_waiting (light)
test/performance/performance_golden_test.dart  (4)
  - performance dark en
  - performance dark zh
  - performance light en
  - performance light zh
test/pets/overlay/overlay_settings_tile_test.dart  (2)
  - golden: on, 有事时显示, snoozed (dark)
  - golden: on, 有事时显示, snoozed (light)
test/phone/dnd_mode_golden_test.dart  (44)
  - a11y_restore_offer_root_dark
  - a11y_restore_offer_root_light
  - a11y_restore_root_320_dark
  - a11y_restore_root_320_light
  - dnd_adb_pairing_320_dark
  - dnd_adb_pairing_320_light
  - dnd_adb_pairing_dark
  - dnd_adb_pairing_light
  - dnd_first_visit_320_dark
  - dnd_first_visit_320_light
  - dnd_first_visit_dark
  - dnd_first_visit_light
  - dnd_keep_adb_waiting_320_dark
  - dnd_keep_adb_waiting_320_light
  - dnd_keep_root_320_dark
  - dnd_keep_root_320_light
  - dnd_keep_root_dark
  - dnd_keep_root_light
  - dnd_keep_sui_failed_320_dark
  - dnd_keep_sui_failed_320_light
  - dnd_legacy_dark
  - dnd_legacy_light
  - dnd_root_lost_320_dark
  - dnd_root_lost_320_light
  - dnd_root_lost_dark
  - dnd_root_lost_light
  - dnd_root_notice_dark
  - dnd_root_notice_light
  - dnd_root_open_dark
  - dnd_root_open_light
  - dnd_root_waiting_dark
  - dnd_root_waiting_light
  - dnd_sui_grant_320_dark
  - dnd_sui_grant_320_light
  - dnd_sui_grant_dark
  - dnd_sui_grant_light
  - dnd_sui_in_use_320_dark
  - dnd_sui_in_use_320_light
  - dnd_sui_in_use_dark
  - dnd_sui_in_use_light
  - en_dnd_keep_root_320_dark
  - en_dnd_keep_root_320_light
  - en_dnd_sui_in_use_320_dark
  - en_dnd_sui_in_use_320_light
test/phone/phone_floating_bar_test.dart  (4)
  - golden en_phone_floating_bar (dark)
  - golden en_phone_floating_bar (light)
  - golden phone_floating_bar (dark)
  - golden phone_floating_bar (light)
test/phone/phone_golden_test.dart  (30)
  - a11y_restore (dark)
  - a11y_restore (light)
  - en_phone_unlock_confirm_full (dark)
  - en_phone_unlock_confirm_full (light)
  - en_phone_unlocks (dark)
  - en_phone_unlocks (light)
  - phone_app_rules (dark)
  - phone_app_rules (light)
  - phone_confirm_mode (dark)
  - phone_confirm_mode (light)
  - phone_disclosure (dark)
  - phone_disclosure (light)
  - phone_main (dark)
  - phone_main (light)
  - phone_off (dark)
  - phone_off (light)
  - phone_restricted_guide (dark)
  - phone_restricted_guide (light)
  - phone_unlock_confirm (dark)
  - phone_unlock_confirm (light)
  - phone_unlock_confirm_full (dark)
  - phone_unlock_confirm_full (light)
  - phone_unlock_holding (dark)
  - phone_unlock_holding (light)
  - phone_unlocked_main (dark)
  - phone_unlocked_main (light)
  - phone_unlocks (dark)
  - phone_unlocks (light)
  - phone_unlocks_on (dark)
  - phone_unlocks_on (light)
test/plugin_config/plugin_config_golden_test.dart  (20)
  - plugin_config_advanced (dark)
  - plugin_config_advanced (light)
  - plugin_config_bundle_sheet (dark)
  - plugin_config_bundle_sheet (light)
  - plugin_config_failed (dark)
  - plugin_config_failed (light)
  - plugin_config_fixed (dark)
  - plugin_config_fixed (light)
  - plugin_config_hub_r7 (dark)
  - plugin_config_hub_r7 (light)
  - plugin_config_reloading (dark)
  - plugin_config_reloading (light)
  - plugin_config_search (dark)
  - plugin_config_search (light)
  - plugin_config_staged (dark)
  - plugin_config_staged (light)
  - plugin_config_voice (dark)
  - plugin_config_voice (light)
  - plugin_config_web (dark)
  - plugin_config_web (light)
test/plugins/market_official_golden_test.dart  (4)
  - official detail dark
  - official detail light
  - official market sections dark
  - official market sections light
test/plugins/native/chat_plugins_sheet_test.dart  (2)
  - sheet golden dark
  - sheet golden light
test/plugins/native/native_files_golden_test.dart  (8)
  - files entry at 320dp and 2x text (en_dark_ready)
  - files entry at 320dp and 2x text (en_dark_unavailable)
  - files entry at 320dp and 2x text (en_light_ready)
  - files entry at 320dp and 2x text (en_light_unavailable)
  - files entry at 320dp and 2x text (zh_dark_ready)
  - files entry at 320dp and 2x text (zh_dark_unavailable)
  - files entry at 320dp and 2x text (zh_light_ready)
  - files entry at 320dp and 2x text (zh_light_unavailable)
test/plugins/native/native_slots_golden_test.dart  (20)
  - a native panel page (en_dark)
  - a native panel page (en_light)
  - a native panel page (zh_dark)
  - a native panel page (zh_light)
  - a reply menu with a plugin group (en_dark)
  - a reply menu with a plugin group (en_light)
  - a reply menu with a plugin group (zh_dark)
  - a reply menu with a plugin group (zh_light)
  - the bar above the composer (en_dark)
  - the bar above the composer (en_light)
  - the bar above the composer (zh_dark)
  - the bar above the composer (zh_light)
  - the plugin native settings (en_dark)
  - the plugin native settings (en_light)
  - the plugin native settings (zh_dark)
  - the plugin native settings (zh_light)
  - 对话详情 › 插件 with one native panel (en_dark)
  - 对话详情 › 插件 with one native panel (en_light)
  - 对话详情 › 插件 with one native panel (zh_dark)
  - 对话详情 › 插件 with one native panel (zh_light)
test/plugins/plugin_load_status_widget_test.dart  (4)
  - golden load diagnostics (en_dark)
  - golden load diagnostics (en_light)
  - golden load diagnostics (zh_dark)
  - golden load diagnostics (zh_light)
test/plugins/plugin_reload_widget_test.dart  (4)
  - golden local reload confirmation (en_dark)
  - golden local reload confirmation (en_light)
  - golden local reload confirmation (zh_dark)
  - golden local reload confirmation (zh_light)
test/plugins/plugins_golden_test.dart  (8)
  - goldens (dark) detail sheet
  - goldens (dark) installed
  - goldens (dark) market
  - goldens (dark) uninstall undo
  - goldens (light) detail sheet
  - goldens (light) installed
  - goldens (light) market
  - goldens (light) uninstall undo
test/plugins/seats/plugin_web_places_test.dart  (2)
  - section golden (dark)
  - section golden (light)
test/plugins/seats/seats_pages_test.dart  (14)
  - goldens Cordis: the interactive region over the actions (dark)
  - goldens Cordis: the interactive region over the actions (light)
  - goldens a plugin page that only opens in DSH Web (dark)
  - goldens a plugin page that only opens in DSH Web (light)
  - goldens a plugin page with its island (dark)
  - goldens a plugin page with its island (light)
  - goldens plugin detail: config only in DSH Web (dark)
  - goldens plugin detail: config only in DSH Web (light)
  - goldens settings hub: the plugins' sections under 插件 (dark)
  - goldens settings hub: the plugins' sections under 插件 (light)
  - goldens 全部功能: plugin panels in 插件 (dark)
  - goldens 全部功能: plugin panels in 插件 (light)
  - goldens 对话详情: the 插件 tab (dark)
  - goldens 对话详情: the 插件 tab (light)
test/plugins/view/plugin_card_fold_test.dart  (2)
  - folded turns with a plugin card (dark)
  - folded turns with a plugin card (light)
test/plugins/view/plugin_controls_golden_test.dart  (5)
  - v2 controls inputs dark
  - v2 controls inputs light
  - v2 controls structure dark
  - v2 controls structure light
  - v2 narrow large text
test/plugins/view/plugin_view_app_accent_test.dart  (2)
  - golden follows 黛青 (dark)
  - golden follows 黛青 (light)
test/plugins/view/plugin_view_figures_test.dart  (5)
  - golden empty dark
  - golden empty light
  - golden figures 320 at 2× text
  - golden figures dark
  - golden figures light
test/plugins/view/plugin_view_golden_test.dart  (10)
  - plugin view blocks (dark)
  - plugin view blocks (light)
  - plugin view panel (dark)
  - plugin view panel (light)
  - plugin view states (dark)
  - plugin view states (light)
  - plugin views (en)
  - tool card (en)
  - tool cards (dark)
  - tool cards (light)
test/plugins/view/plugin_view_styles_golden_test.dart  (4)
  - v2 style gallery dark narrow_large
  - v2 style gallery dark phone
  - v2 style gallery light narrow_large
  - v2 style gallery light phone
test/providers/provider_model_test.dart  (3)
  - golden provider_model (dark)
  - golden provider_model (en)
  - golden provider_model (light)
test/providers/providers_golden_test.dart  (24)
  - provider_detail (dark)
  - provider_detail (light)
  - provider_detail_missing_key (dark)
  - provider_detail_missing_key (light)
  - provider_form_errors (dark)
  - provider_form_errors (light)
  - provider_form_filled (dark)
  - provider_form_filled (light)
  - provider_picker (dark)
  - provider_picker (light)
  - providers_list (dark)
  - providers_list (light)
  - providers_list_empty (dark)
  - providers_list_empty (light)
  - subscription_page (dark)
  - subscription_page (light)
  - subscription_page_models_failed (dark)
  - subscription_page_models_failed (light)
  - subscription_sheet_device (dark)
  - subscription_sheet_device (light)
  - subscription_sheet_open (dark)
  - subscription_sheet_open (light)
  - subscription_sheet_prompt (dark)
  - subscription_sheet_prompt (light)
test/remote/gateway_p2p_test.dart  (1)
  - GatewayRoad + ComputerLink seamless relay -> p2p handover survives host closing old relay wire right before upgradeToP2p resolves
test/remote/remote_bootstrap_test.dart  (1)
  - scripts against /bin/sh environment overrides reach the scripts (live-test isolation)
test/remote/remote_golden_test.dart  (26)
  - drawer_ssh (dark)
  - drawer_ssh (light)
  - drawer_ssh_reconnecting (dark)
  - drawer_ssh_reconnecting (light)
  - host_key_dialog (dark)
  - host_key_dialog (light)
  - host_sheet (dark)
  - host_sheet (light)
  - remote_connected_lan (dark)
  - remote_connected_lan (light)
  - remote_key_mismatch (dark)
  - remote_key_mismatch (light)
  - remote_network_details (dark)
  - remote_network_details (light)
  - remote_relay_pending (dark)
  - remote_relay_pending (light)
  - remote_signed_in (dark)
  - remote_signed_in (light)
  - remote_signed_out (dark)
  - remote_signed_out (light)
  - ssh_form_failed (dark)
  - ssh_form_failed (light)
  - ssh_form_new (dark)
  - ssh_form_new (light)
  - ssh_form_testing (dark)
  - ssh_form_testing (light)
test/replay/replay_page_test.dart  (4)
  - finished replay golden (dark)
  - finished replay golden (light)
  - playing replay golden (dark)
  - playing replay golden (light)
test/safe_mode/safe_mode_widgets_test.dart  (6)
  - goldens banner_safe_mode (dark)
  - goldens banner_safe_mode (light)
  - goldens engine_failed (dark)
  - goldens engine_failed (light)
  - goldens engine_safe_mode (dark)
  - goldens engine_safe_mode (light)
test/search/session_search_golden_test.dart  (4)
  - session_search_empty (dark)
  - session_search_empty (light)
  - session_search_results (dark)
  - session_search_results (light)
test/session/session_detail_test.dart  (10)
  - goldens (dark) 上下文
  - goldens (dark) 改动
  - goldens (dark) 文件
  - goldens (dark) 轨迹
  - goldens (dark) 进度
  - goldens (light) 上下文
  - goldens (light) 改动
  - goldens (light) 文件
  - goldens (light) 轨迹
  - goldens (light) 进度
test/settings/app_icon_picker_test.dart  (2)
  - app_icon_picker (dark)
  - app_icon_picker (light)
test/settings/appearance_page_test.dart  (5)
  - golden appearance (dark)
  - golden appearance (en)
  - golden appearance (light)
  - golden appearance_custom (dark)
  - golden appearance_custom (light)
test/settings/background_guide_test.dart  (2)
  - background_guide_vivo (dark)
  - background_guide_vivo (light)
test/settings/icon_shortcut_sheet_test.dart  (2)
  - sheet golden (dark)
  - sheet golden (light)
test/settings/launch_screen_section_test.dart  (6)
  - golden: custom center (dark)
  - golden: custom center (light)
  - golden: custom fill (dark)
  - golden: custom fill (light)
  - golden: default (dark)
  - golden: default (light)
test/settings/search/settings_search_golden_test.dart  (8)
  - settings_search_empty (dark)
  - settings_search_empty (light)
  - settings_search_idle (dark)
  - settings_search_idle (light)
  - settings_search_results (dark)
  - settings_search_results (light)
  - settings_search_results_large_text (light)
  - settings_search_results_narrow (light)
test/settings/settings_ia_golden_test.dart  (10)
  - about (dark)
  - about (light)
  - interface (dark)
  - interface (light)
  - personalization (dark)
  - personalization (light)
  - privacy (dark)
  - privacy (light)
  - settings_hub_full (dark)
  - settings_hub_full (light)
test/settings/settings_overview_remote_test.dart  (2)
  - settings_remote_only (dark)
  - settings_remote_only (light)
test/settings/settings_pages_golden_test.dart  (7)
  - background_guide (dark)
  - background_guide (light)
  - diagnostics (dark)
  - diagnostics (light)
  - settings_signed_in (dark)
  - settings_signed_in (en)
  - settings_signed_in (light)
test/settings/voice_model_card_test.dart  (9)
  - voice_model_absent (dark)
  - voice_model_absent (light)
  - voice_model_downloading (dark)
  - voice_model_downloading (light)
  - voice_model_failed (dark)
  - voice_model_failed (light)
  - voice_model_ready (dark)
  - voice_model_ready (en)
  - voice_model_ready (light)
test/settings/wallpaper_section_test.dart  (4)
  - goldens custom (dark)
  - goldens custom (light)
  - goldens default (dark)
  - goldens default (light)
test/share/share_card_golden_test.dart  (15)
  - file card with its first lines
  - follows the accent colour (card, dusk)
  - follows the accent colour (glass, turquoise)
  - pictures that cannot be had are quiet tiles, no words
  - pictures: more than four leave 「+N」 on the fourth (dark)
  - pictures: the prompt's above its bubble, the reply's where they stand
  - plugin card
  - plugin card with its own landing link: too long to scan, no QR code (card)
  - plugin card with its own landing link: too long to scan, no QR code (light)
  - reply card (card)
  - reply card (dark)
  - reply card (glass)
  - reply card (light)
  - reply card (paper)
  - several exchanges make a chat-style long image
test/share/share_panel_test.dart  (7)
  - golden: the first page (dark)
  - golden: the first page (en)
  - golden: the first page (light)
  - golden: 图片 (dark)
  - golden: 图片 (light)
  - golden: 文件
  - golden: 链接 before and after it is made
test/share/share_picker_test.dart  (2)
  - picker golden (dark)
  - picker golden (light)
test/share_code/reply_prefs_test.dart  (4)
  - reply_prefs_empty (dark)
  - reply_prefs_empty (light)
  - reply_prefs_filled (dark)
  - reply_prefs_filled (light)
test/share_code/share_code_golden_test.dart  (16)
  - import_plugin (dark)
  - import_plugin (light)
  - import_profile (dark)
  - import_profile (light)
  - import_profile_done (dark)
  - import_profile_done (light)
  - share_plugin (dark)
  - share_plugin (light)
  - share_plugin_qr (dark)
  - share_plugin_qr (light)
  - share_profile_checklist (dark)
  - share_profile_checklist (light)
  - share_profile_file (dark)
  - share_profile_file (light)
  - share_profile_preview (dark)
  - share_profile_preview (light)
test/share_hosted/hosted_links_page_test.dart  (2)
  - golden (dark)
  - golden (light)
test/shell/adaptive/adaptive_home_test.dart  (8)
  - goldens (dark) medium_sheet
  - goldens (dark) medium_sheet_full
  - goldens (dark) wide_panel
  - goldens (dark) wide_sidebar
  - goldens (light) medium_sheet
  - goldens (light) medium_sheet_full
  - goldens (light) wide_panel
  - goldens (light) wide_sidebar
test/shell/brand_mark_test.dart  (2)
  - sheet (dark)
  - sheet (light)
test/shell/common_golden_test.dart  (10)
  - empty_view (dark)
  - empty_view (light)
  - page_hero (dark)
  - page_hero (light)
  - page_hero_scrolled (dark)
  - page_hero_scrolled (light)
  - page_large_title (dark)
  - page_large_title (light)
  - sheet_header (dark)
  - sheet_header (light)
test/shell/shell_golden_test.dart  (26)
  - api_key (dark)
  - api_key (light)
  - drawer (dark)
  - drawer (light)
  - drawer_stopped (dark)
  - drawer_stopped (light)
  - engine (dark)
  - engine (light)
  - remote (dark)
  - remote (light)
  - settings (dark)
  - settings (light)
  - settings_appearance (dark)
  - settings_appearance (light)
  - settings_appearance_large_text (dark)
  - settings_appearance_large_text (light)
  - settings_bottom (dark)
  - settings_bottom (light)
  - setup_40 (dark)
  - setup_40 (light)
  - setup_error (dark)
  - setup_error (light)
  - web_offline (dark)
  - web_offline (light)
  - welcome (dark)
  - welcome (light)
test/system_entry/launcher_icons_golden_test.dart  (2)
  - launcher icons (dark)
  - launcher icons (light)
test/system_entry/share_landed_golden_test.dart  (2)
  - share landed in the new-chat composer (dark)
  - share landed in the new-chat composer (light)
test/terminal/terminal_golden_test.dart  (14)
  - terminal_actions (dark)
  - terminal_actions (light)
  - terminal_live (dark)
  - terminal_live (light)
  - terminal_missing (dark)
  - terminal_missing (light)
  - terminal_modifiers (dark)
  - terminal_modifiers (light)
  - terminal_selection (dark)
  - terminal_selection (light)
  - terminal_tabs_ended (dark)
  - terminal_tabs_ended (light)
  - terminal_unsupported (dark)
  - terminal_unsupported (light)
test/tiles/feature_tile_test.dart  (6)
  - goldens (dark) every accent
  - goldens (dark) every identity hue
  - goldens (dark) three styles at card, compact and empty-state sizes
  - goldens (light) every accent
  - goldens (light) every identity hue
  - goldens (light) three styles at card, compact and empty-state sizes
test/tiles/tile_style_picker_test.dart  (2)
  - golden (dark)
  - golden (light)
test/ui_config/widgets_test.dart  (6)
  - ui_config_issues_sheet (dark)
  - ui_config_issues_sheet (light)
  - ui_config_override_sheet (dark)
  - ui_config_override_sheet (light)
  - ui_config_rows (dark)
  - ui_config_rows (light)
test/update/update_golden_test.dart  (10)
  - settings_about_update (dark)
  - settings_about_update (light)
  - update_sheet (dark)
  - update_sheet (light)
  - update_sheet_downloading (dark)
  - update_sheet_downloading (light)
  - update_sheet_signature (dark)
  - update_sheet_signature (light)
  - update_sheet_star (dark)
  - update_sheet_star (light)
test/usage/usage_ui_test.dart  (1)
  - welcome, in English (light)
test/usage/usage_upgrade_notice_test.dart  (2)
  - the toast (dark)
  - the toast (light)
test/wallpaper/wallpaper_contrast_test.dart  (4)
  - golden: preview, bright picture (dark)
  - golden: preview, bright picture (light)
  - golden: preview, dark picture (dark)
  - golden: preview, dark picture (light)
test/wallpaper/wallpaper_editor_test.dart  (1)
  - the keys sit 12 from the sides, the hint centred; golden
test/wallpaper/wallpaper_screens_test.dart  (8)
  - golden: conversation on the bright picture (dark)
  - golden: conversation on the bright picture (light)
  - golden: conversation on the dark picture (dark)
  - golden: conversation on the dark picture (light)
  - golden: the drawer over the wallpaper (dark)
  - golden: the drawer over the wallpaper (light)
  - golden: 首页 (a new chat) on the bright picture (light)
  - golden: 首页 (a new chat) on the dark picture (dark)
test/web/web_mode_test.dart  (1)
  - the conversation follows across modes the handle sheet (en)
test/whale_island/whale_island_golden_test.dart  (6)
  - 360° stage chrome, claimed
  - 360° stage chrome, unclaimed
  - 360° stage, still building the room
  - collector poster, claimed
  - collector poster, claimed, on night paper in English
  - collector poster, preview
test/workspace/workspace_golden_test.dart  (14)
  - directory_browser (dark)
  - directory_browser (light)
  - directory_locations (dark)
  - directory_locations (light)
  - drawer_workspace (dark)
  - drawer_workspace (light)
  - workspace_actions (dark)
  - workspace_actions (light)
  - workspace_sheet (dark)
  - workspace_sheet (light)
  - workspaces_page (dark)
  - workspaces_page (light)
  - workspaces_page_empty (dark)
  - workspaces_page_empty (light)
```
