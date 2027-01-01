# 品牌与吉祥物素材

DSH iPhone 是 [DSH Go](https://github.com/ccch1mneyyy/dsh-go) 的非官方修改版。源码以 AGPL-3.0 发布（见 [LICENSE](LICENSE)）。

DSH Go 原来的品牌和美术素材**不在 AGPL-3.0 授权范围内**，版权归 ccch1mneyyy（DSH-TUI）所有，保留所有权利。原作者要求以修改版身份再发布时换掉它们，所以本版本移除了下面这些：

| 素材 | 原来的位置 | 现在 |
|---|---|---|
| DSH Go 品牌标识（鱼尾与气泡）和启动图标 | `app/assets/brand/` 与各平台的图标目录 | 换成本版本自己的图标 |
| Deepy 小鲸鱼、小粉鱼、鲸娘（桌宠） | `app/assets/pets/`、`app/tool/pet_src/` | 移除。宠物功能保留，自己导入或从创意工坊下载 |
| 鲸娘像素小图（桌面小组件） | `app/android/app/src/main/res/drawable-nodpi/`、`app/ohos/entry/src/main/resources/base/media/` 的 `companion_widget_*` | 换成 Phosphor 图标（MIT） |
| 求 Star 弹窗的贴纸 | `app/assets/star/` | 移除，弹窗也不再出现 |
| 鲸鱼尾巴图形（其中一个是 DeepSeek 官方图标，版权和商标归 DeepSeek） | `app/assets/whale/`、`app/tool/whale_src/` | 移除，换成 App 里已有的思考图标 |
| 首页展示图和官网 | `docs/assets/`、`site/home/`、`site/share/` 的图标 | 移除 |

移除不改变归属：这些素材的权利仍属于原作者和相应权利人。

本版本的鲸鱼图标（蓝色线条、咬着自己尾巴的鲸鱼）由 Inksdx 制作，由 `app/tool/make_whale_art.py` 生成，和源码一样按 AGPL-3.0 发布。DSH iPhone 和 DSH Go、DeepSeek 都没有隶属关系，也不代表它们。

伙伴小屋的 Live2D 素材不在这个仓库和安装包里：Cubism Core（Live2D 专有许可）、Cubism Web Framework（Live2D Open Software License）和角色模型都打成单独的素材包，用时才放进手机，见 [docs/design/companion.md](docs/design/companion.md)。模型的作者和授权写在素材包的 `character.json` 里，App 菜单底部原样显示。

第三方的代码、字体、图标和运行时组件见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

README 里的梗图 `docs/readme/meme.png` 是漫画截图，权利属于原漫画作者，不在 AGPL-3.0 授权范围内。`docs/readme/*-before.jpg` 是原版 DSH Go 的界面截图，只用来对比，里面的图标和形象归原作者。

## 端上语音模型

语音通话的判停模型放在 `app/android/app/src/main/assets/speech/`，随 APK 打包，按各自的许可证使用，不受上面的品牌素材限制。
要重新下载并校验，运行 `python3 app/tool/fetch_speech_models.py`。

| 文件 / 版本 | 固定来源 | SHA256 | 许可 |
|---|---|---|---|
| `silero_vad.onnx` / Silero VAD v6.2 | [snakers4/silero-vad, be95df9](https://raw.githubusercontent.com/snakers4/silero-vad/be95df9152c0d7618fa1edfeb296fc3dae32376f/src/silero_vad/data/silero_vad.onnx) | `1a153a22f4509e292a94e67d6f9b85e8deb25b4988682b7e174c65279d8788e3` | MIT；同目录 `silero-LICENSE.txt` |
| `smart-turn-v3.2-cpu.onnx` / smart-turn v3.2 int8 | [pipecat-ai/smart-turn-v3, f766f81](https://huggingface.co/pipecat-ai/smart-turn-v3/resolve/f766f81d3cfdf7737ac64aad813d91bbfd56bf93/smart-turn-v3.2-cpu.onnx) | `2bb026316b14a660486a75b1733cd3fbab8c2fd0314dc9af7be49f8cca967e4f` | BSD-2-Clause；同目录 `smart-turn-LICENSE.txt` |

前端按 [smart-turn 的官方推理示例](https://github.com/pipecat-ai/smart-turn/blob/main/inference.py)
使用 Whisper 8 秒特征，含补齐后的波形标准化 `do_normalize=True`。
Android / JVM 的 ONNX Runtime 均固定 1.27.0（MIT）。
