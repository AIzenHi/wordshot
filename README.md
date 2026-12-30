# WORD SHOT（台词射击）— 英语电影台词填空 · 第一人称 3D 射击靶场

> Godot 4.8（Forward+）· 1280×720 · 全程序化场景/UI/粒子 · 脚本在 `scripts/*.gd`，`main.tscn` 仅根节点。
> GLB、头像、WAV/OGG、TTF 全部运行时加载（`GLTFDocument.append_from_file` + `AudioStreamWAV.load_from_file` / `AudioStreamOggVorbis.load_from_file`），不需要编辑器导入。
> 制作方法：`--selftest` headless 逻辑自测 + `--shots` SwiftShader Vulkan 截图驱动；重活（Blender 建模/渲染、TTS 配音、numpy 合成音频、Godot 运行）可在构建机上完成（可选）。

> **运行环境**：Godot **4.8-stable**（标准版，Windows）。克隆仓库后 `.godot/` 编辑器缓存不会随仓库分发，首次打开会自动重新导入；Godot 运行时本体不入库（见 `.gitignore`），请自备 `Godot_v4.8-stable_win64.exe`。
> **音频说明**：`audio/voice/` 的人声为游戏用合成配音，仅供本机个人游玩，请勿单独对外分发或商用。
> **License**：MIT（见 `LICENSE`）；字体为 OFL（见 `fonts/OFL-*.txt`）。

> **▶ 在线试玩（网页版）**：<https://aizenhi.github.io/wordshot/> —— 同一份源码的 Godot Web 导出（WebGL2 / Compatibility 渲染），打开即玩；首次加载需下载约 80 MB 资源，请稍候。网页版由 `gh-pages` 分支托管（只含 `build/web/` 导出产物；源码在 `main`）。网页版不含电影剧照（`assets/stills/` 版权物不入库）与 6 个角色的专属台词朗读（已排除以控制包体，命中时回退通用朗读）。

---

## 1. 玩法与按键

你是站在霓虹靶场里的第一人称射手。屏幕上方给出**一句英语电影台词**，中间空着一个 `___`：

> `May the ___ be with you.`

远处发光的**词门**里飞出 3～5 个单词面板（1 个正确 + 若干干扰），迎面飞向你。鼠标瞄准、**左键开火**打中正确单词，空格会被填上、展示完整英文句 + 中文翻译 + 角色语音；如果让**正确单词**飞到眼前（危险面 z ≥ 0），就会被它撞到扣血。

- 每局 **8 回合**；HP 归零提前结束，8 回合用完正常结算。
- 简单 3 词 / 标准 4 词 / 极限 5 词；难度越高词飞得越快（0.78× / 1.0× / 1.3×）。
- 打错词不扣血，但 −25 分、清空连击，且本回合不再算 PERFECT；空枪只扣弹药、本回合不算 PERFECT。
- 命中正确词：+100，无空枪无错射再 +40（PERFECT），连击 +10 × combo，最后乘角色 `score_mul` 取整。
- 弹匣打空自动换弹（耗时 `reload_time`），也可以按 `R` 主动换弹；换弹中不能开火。

### 按键

| 输入 | 作用 |
|---|---|
| 鼠标移动 | 瞄准（准星固定在屏幕中心，视角带平滑跟随并限制在 ±20° 水平 / ±12° 垂直内） |
| 鼠标左键 | 开火（射线从相机中心沿视线方向）；RESOLVED 反馈阶段点击 = 跳过 |
| `R` | 主动换弹 |
| `Esc` | PLAY 中暂停；暂停中再按 = 继续；选角台取消；图鉴返回；结算返回标题 |
| `Enter` / 空格 | 标题开始；选角确认；PLAY 反馈阶段跳过；暂停继续；结算再来一局 |
| `A` / `D` / `←` / `→` | 选角台切换角色；标题页切换难度；图鉴翻页 |
| `C` | 标题 → 选角台 |
| `G` | 标题 → 台词图鉴（图鉴内再按 = 返回） |
| `D`（标题页） | 循环切换难度（轻松 → 标准 → 极限），立即写盘 |
| `F`（图鉴内） | 切换「只看已学会」 |
| 暂停菜单 | 继续 (Enter/Esc) · 重新开始 (R) · 返回标题 (Q) |

> 标题页 / 选角台 / 图鉴 / 暂停 / 结算的按钮都可鼠标点击。鼠标在 PLAY 中会被捕获（`Input.MOUSE_MODE_CAPTURED`），暂停或离开时释放。

---

## 2. 规则表

### 2.1 计分与评级

| 事件 | 分数（乘 `score_mul` 前） | 其他效果 |
|---|---|---|
| 命中正确词 | `+100` | 回合 SUCCESS，`combo+1`，`correct_rounds+1`，学会计入 `learned` |
| 本回合无空枪且无错射 | `+40`（PERFECT） | 回合记为 PERFECT，`perfect_rounds+1` |
| 连击奖励 | `+10 × combo`（命中前已连续成功次数） | `combo_max` 更新 |
| 命中错误词 | `−25`（不低于 0） | `wrong_shots+1`，`combo=0`，回合继续，正确词仍会飞来 |
| 空枪（没打中任何词） | 0 | `missed_shots+1`，弹药已扣，回合不再 PERFECT，连击**不立即断** |
| 正确词飞到危险面（z ≥ 0） | `−100`（不低于 0） | `combo=0`；有护盾先 −1 护盾（`shield_breaks+1`，不扣血），否则 `hp−1`；回合 HIT |
| 错误词飞到玩家 | 0 | 穿过 / 消散，无害 |

公式：`round_points = int(round((100 + (perfect ? 40 : 0) + 10 × combo_before) × hero.score_mul))`，Godot 的 `round()` 为四舍五入（.5 向上），因此 blaze（×1.25）8 回合全 PERFECT 总分为 `1752`，其他角色为 `1400`。

**评级**（阈值按角色得分倍率缩放：S ≥ `1200×mul`，A ≥ `900×`，B ≥ `550×`，C 其余；另：8 回合全对且全部 PERFECT 直接 S）：

| 角色 | S 线 | A 线 | B 线 |
|---|---|---|---|
| nova / mira / luna / volt / echo (×1.0) | 1200（或全对全 PERFECT） | 900 | 550 |
| blaze (×1.25) | 1500 | 1125 | 688 |

**结算界面**：大评级（S/A/B/C 配色）、得分、最佳纪录 / 新纪录提示、答对回合 x/8、命中率（射中次数 / 开火数）、最大连击、开火/命中、错射/空枪、护盾吸收次数、本局台词回顾列表（每回合带答案高亮句 + 中文翻译 + ✓/✗ + 得分）。按难度分别保存最佳分。

### 2.2 难度

| id | 中文 | 单词数 | diff_speed | 等级权重 (Lv1/Lv2/Lv3) | 最佳分存档键 |
|---|---|---|---|---|---|
| easy | 轻松 EASY | 3（1 正确 + 2 干扰） | 0.78 | 5 / 2 / 1 | `best_easy` |
| normal | 标准 NORMAL | 4（1 + 3） | 1.00 | 3 / 3 / 2 | `best_normal` |
| hard | 极限 HARD | 5（1 + 4） | 1.30 | 1 / 2.5 / 5 | `best_hard` |

单词飞行速度：`v = (4.2 + 0.45 × round_index) × diff_speed × hero.slow_mul` m/s（`round_index` 0..7），从 `z = -30` 向 `+z` 飞。生成槽位 `x ∈ [-3.84, 3.84]`、`y ∈ [0.45, 2.55]`，相邻列高差 ≥ 1.0 m（> 2×0.42），两两面板（半宽 `0.35 + 0.11×词长`，半高 0.42）不重叠。

### 2.3 角色与 mods（被动）

| id | 中文 / 英文 | 称号 | 声线 | hp | 弹匣 | 换弹 | score_mul | slow_mul | shield | 特性 |
|---|---|---|---|---|---|---|---|---|---|---|
| nova | 诺瓦 NOVA | 万能助手 | gw_gpt | 5 | 6 | 1.00 s | 1.00 | 1.00 | 0 | 均衡基线 |
| mira | 米拉 MIRA | 猫系语料官 | gw_gemini | 5 | 6 | **0.60 s** | 1.00 | 1.00 | 0 | 换弹快 |
| blaze | 布雷兹 BLAZE | 烈焰声优 | gw_ds | **4** | 6 | 1.00 s | **1.25** | 1.00 | 0 | 高分脆皮 |
| luna | 露娜 LUNA | 星月绘师 | gw_kimi | 5 | 6 | 1.00 s | 1.00 | **0.86** | 0 | 词速慢 14% |
| volt | 伏特 VOLT | 算力闪电 | gw_glm | 5 | **9** | **0.85 s** | 1.00 | 1.00 | 0 | 大弹匣 |
| echo | 艾可 ECHO | 声波歌姬 | gw_claude | 5 | 6 | 1.00 s | 1.00 | 1.00 | **2** | 声波护盾：前 2 次受击由护盾吸收（仍 −100 分、清连击） |

6 名角色都是「AI 拟人娘」萌系少女（chibi 约 1:2.2 头身）：Blender 程序化建模的二次元大眼少女——橙长发的诺瓦（星环/耳麦/青色发饰）、薄荷双马尾猫耳耳机的米拉、红橙短发火焰发冠的布雷兹、紫色长发月牙额饰+星星披风的露娜、金色双马尾闪电头饰+电池背包的伏特、绿色侧马尾大耳麦+音符的艾可。每个角色：`assets/heroes/{id}.glb`（脚底 y=0、正面 +Z、高 1.52–1.60 m）+ `ui/portraits/{id}.png`（256×256 头肩像）。GLB 缺失时 `player_rig.gd` / `muse_rig` 回退到胶囊占位，不崩。

### 2.4 回合流程（PLAY 内的阶段枚举 `RoundPhase`：INTRO / FLYING / RESOLVED）

1. **INTRO**（1.0 s）：上方台词卡显示带 `___` 的句子、电影名；选角娘在画面左侧近景给出念题字幕/语音；词门处出现 1 正确 + N 干扰词（此阶段不能开火、词不动）。
2. **FLYING**：单词以 `v` 向玩家飞来，轻微上下浮动；鼠标瞄准、左键开火。弹匣空自动换弹，`R` 主动换弹。错误词穿过无害；正确词到 z ≥ 0 触发 HIT。
3. **RESOLVED**（1.8 s，若播放原声台词会自动延长到刚好播完，最长约 4.5 s；Enter/点击可跳过）：句子填上高亮答案 + 中文翻译 + PERFECT/命中/被击中的横幅与提示音；答对后还会播放 1.5 s 左右的英文整句朗读字幕（`audio/voice/quotes/{id}.wav`，同一局同一句只播一次）。
4. 下一回合 INTRO；8 回合用尽或 `hp ≤ 0` → **RESULT**。

### 2.5 总状态机

`enum GameState { TITLE, PLAY, PAUSED, RESULT, SELECT, COLLECTION }`

- **TITLE**：标题、当前角色卡、各难度最佳分、台词图鉴进度、难度三档按钮；Enter/空格/点击开始，C 选角，D 切难度，G 图鉴，A/← 反向切难度。
- **SELECT**：左/右或 A/D 切换、点击 6 张卡片预览；3D 实时预览（大号模型 + 光环 + 脚下霓虹环）+ 左侧详情面板（称号、特性、被动摘要、4 维条 反应/精准/弹药/续航 + 评级 S/A/B/C）；Enter 确认写盘，Esc 取消回滚。
- **COLLECTION**：36 条台词卡网格（每页 12，4×3），已学会的显示完整句（答案高亮）+ 中文翻译 + ✓；未学会的显示 `???` 占位与「答对后解锁」；A/D 或 ←/→ 翻页，F 只看已学会，Esc 返回。
- **PAUSED**：继续 / 重新开始 / 返回标题；暂停时 BGM 与语音 `stream_paused`，游戏逻辑完全静止。
- **RESULT**：见 2.1；Enter 再来一局，Esc 回标题。

**存档**（`ConfigFile`，默认 `user://word_shooter_save.cfg`；自测用 `user://word_shooter_selftest_save.cfg`，截图用 `user://word_shooter_shots_save.cfg`，两者结束时删除）：

```
[progress]
hero="nova"            # 当前角色 id
difficulty="normal"    # easy / normal / hard
best_easy=0  best_normal=0  best_hard=0   # 各难度最佳分
best_combo=0           # 历史最大连击
learned="id1,id2,..."  # 已学会的台词 id（答对即学会）
```

损坏/旧版本存档会回退到默认值（非法的 hero/difficulty/负分/未知 id 都会被清洗）。

---

## 3. 台词库（36 条 · 31 部电影）

`scripts/quotes_data.gd` 的 `QUOTES` 数组。每条：`id / movie_en / movie_cn / year / line（恰一个 ___，≤ 90 字符）/ answer（单个英文单词）/ distractors（恰 4 个互不相同且≠answer 的单个英文单词）/ translation / level（1 热词基础 2 中等 3 难词）`。
抽样：每局 8 回合按等级权重**不放回**加权抽样（同一局不重复），固定种子可复现；干扰项只从该题的 4 个 `distractors` 里抽。

| # | id | 电影（年份） | 台词 | 答案 | 中文翻译 | 难度 |
|---|---|---|---|---|---|---|
| 1 | wizard_oz_kansas | 《绿野仙踪》 The Wizard of Oz (1939) | Toto, I've a feeling we're not in ___ anymore. | **Kansas** | 托托，我有种感觉，我们再也不在堪萨斯了。 | 1 |
| 2 | wizard_oz_home | 《绿野仙踪》 The Wizard of Oz (1939) | There's no place like ___. | **home** | 没有哪里比得上家。 | 1 |
| 3 | casablanca_kid | 《卡萨布兰卡》 Casablanca (1942) | Here's looking at you, ___. | **kid** | 敬你一杯，孩子。 | 1 |
| 4 | casablanca_paris | 《卡萨布兰卡》 Casablanca (1942) | We'll always have ___. | **Paris** | 我们永远拥有巴黎。 | 1 |
| 5 | star_wars_force | 《星球大战》 Star Wars (1977) | May the ___ be with you. | **Force** | 愿原力与你同在。 | 1 |
| 6 | star_wars_father | 《星球大战》 Star Wars (1977) | I am your ___. | **father** | 我是你的父亲。 | 1 |
| 7 | godfather_refuse | 《教父》 The Godfather (1972) | I'm gonna make him an offer he can't ___. | **refuse** | 我会给他开一个他无法拒绝的条件。 | 3 |
| 8 | gone_wind_day | 《乱世佳人》 Gone with the Wind (1939) | After all, tomorrow is another ___. | **day** | 毕竟，明天又是新的一天。 | 1 |
| 9 | titanic_world | 《泰坦尼克号》 Titanic (1997) | I'm the king of the ___! | **world** | 我是世界之王！ | 1 |
| 10 | gump_chocolates | 《阿甘正传》 Forrest Gump (1994) | Life is like a box of ___. | **chocolates** | 生活就像一盒巧克力。 | 1 |
| 11 | gump_does | 《阿甘正传》 Forrest Gump (1994) | Stupid is as stupid ___. | **does** | 傻人有傻样。 | 3 |
| 12 | terminator_back | 《终结者》 The Terminator (1984) | I'll be ___. | **back** | 我会回来的。 | 1 |
| 13 | toy_story_beyond | 《玩具总动员》 Toy Story (1995) | To infinity and ___! | **beyond** | 飞向宇宙，浩瀚无垠！ | 2 |
| 14 | apollo13_problem | 《阿波罗13号》 Apollo 13 (1995) | Houston, we have a ___. | **problem** | 休斯顿，我们有麻烦了。 | 1 |
| 15 | jaws_boat | 《大白鲨》 Jaws (1975) | You're gonna need a bigger ___. | **boat** | 你需要一艘更大的船。 | 1 |
| 16 | matrix_spoon | 《黑客帝国》 The Matrix (1999) | There is no ___. | **spoon** | 勺子并不存在。 | 1 |
| 17 | nemo_swimming | 《海底总动员》 Finding Nemo (2003) | Just keep ___. | **swimming** | 只要一直游下去。 | 1 |
| 18 | nemo_food | 《海底总动员》 Finding Nemo (2003) | Fish are friends, not ___. | **food** | 鱼是朋友，不是食物。 | 1 |
| 19 | lion_king_hurt | 《狮子王》 The Lion King (1994) | The past can ___. | **hurt** | 过去是会让人受伤的。 | 2 |
| 20 | bttf_roads | 《回到未来》 Back to the Future (1985) | Where we're going, we don't need ___. | **roads** | 我们要去的地方，不需要路。 | 2 |
| 21 | dark_knight_serious | 《蝙蝠侠：黑暗骑士》 The Dark Knight (2008) | Why so ___? | **serious** | 为什么这么严肃？ | 2 |
| 22 | spiderman_responsibility | 《蜘蛛侠》 Spider-Man (2002) | With great power comes great ___. | **responsibility** | 能力越大，责任越大。 | 3 |
| 23 | kungfu_panda_ingredient | 《功夫熊猫》 Kung Fu Panda (2008) | There is no secret ___. | **ingredient** | 根本没有什么秘方配料。 | 3 |
| 24 | et_home | 《E.T. 外星人》 E.T. the Extra-Terrestrial (1982) | E.T. phone ___. | **home** | E.T. 打电话回家。 | 1 |
| 25 | ratatouille_cook | 《美食总动员》 Ratatouille (2007) | Anyone can ___. | **cook** | 人人都能烹饪。 | 1 |
| 26 | frozen_go | 《冰雪奇缘》 Frozen (2013) | Let it ___. | **go** | 随它去吧。 | 1 |
| 27 | zootopia_hustle | 《疯狂动物城》 Zootopia (2016) | It's called a ___, sweetheart. | **hustle** | 亲爱的，这叫拼搏。 | 3 |
| 28 | beauty_beast_time | 《美女与野兽》 Beauty and the Beast (1991) | Tale as old as ___. | **time** | 古老如时光的故事。 | 1 |
| 29 | cinderella_makes | 《灰姑娘》 Cinderella (1950) | A dream is a wish your heart ___. | **makes** | 梦想是你心之所愿。 | 2 |
| 30 | sixth_sense_dead | 《第六感》 The Sixth Sense (1999) | I see ___ people. | **dead** | 我能看见死人。 | 1 |
| 31 | shawshank_hope | 《肖申克的救赎》 The Shawshank Redemption (1994) | ___ is a good thing, maybe the best of things. | **Hope** | 希望是件好东西，也许是世上最好的东西。 | 1 |
| 32 | truman_morning | 《楚门的世界》 The Truman Show (1998) | Good ___, and in case I don't see ya... | **morning** | 早上好！假如再也见不到你…… | 1 |
| 33 | lotr_walk | 《指环王：护戒使者》 The Lord of the Rings: The Fellowship of the Ring (2001) | One does not simply ___ into Mordor. | **walk** | 可不是说进魔多就能进魔多的。 | 2 |
| 34 | hunger_games_odds | 《饥饿游戏》 The Hunger Games (2012) | May the ___ be ever in your favor. | **odds** | 愿好运永远站在你这边。 | 3 |
| 35 | top_gun_speed | 《壮志凌云》 Top Gun (1986) | I feel the need... the need for ___! | **speed** | 我感到一股渴望……对速度的渴望！ | 2 |
| 36 | jurassic_way | 《侏罗纪公园》 Jurassic Park (1993) | Life finds a ___. | **way** | 生命总会找到出路。 | 1 |

---

## 4. 视听实现

### 4.1 3D 场景（全程序化）
- **天空**：`shaders/sky.gdshader` —— 深靛→紫的夜空渐变、青/品红地平线光晕、hash 星点、左侧大月亮与柔光。
- **舞台**：深色反光地面 + 青/品红发光跑道线、橙色中心虚线、两侧低矮护栏 + 霓虹顶条、每 5 m 的紫色横线做纵深提示。
- **装饰**：两侧 6 组霓虹灯柱（发光竖条 + 3 层光环 + 底座光碟）、5 道横跨舞台的拱梁（带发光条 + 3 个悬吊光球）、词门后方 11 栋带亮窗和天线的城市剪影。
- **词门**：`z = -31.5` 的巨型传送门——3 层同心发光圆环（外 3.25–3.62 m）+ 半透明发光膜 + 12 条旋转辐条 + 底座 + 两根发光立柱 + 6 个环绕箭头；整体绕 Z 缓慢旋转，外环呼吸脉动。
- **粒子**：44 颗加法混合的星尘光点漂移在舞台体积里（`_update_dust`）；命中/错误/受击时 `_spawn_burst` 生成 8–30 颗按颜色喷射的粒子（正确=青、错误=红、受击=红橙、消散=紫），0.55–0.7 s 淡出销毁。
- **3D 单词面板**：每个词一个 `Node3D`——半透明深色底 + 加法辉光背板 + 4 条霓虹边框 + 4 个角块 + 顶部高光线 + `Label3D` 白字粗体带深蓝描边（Orbitron）。`Label3D.pixel_size` 按词长自动缩放使文字既不超过 0.56 m 高也不超过面板宽度，因此最长词（responsibility 等）也清晰可读且不溢出边框。随距离靠近略微向相机偏转（±0.3 rad）并轻微浮动。
- **第一人称枪**：右下角相机子节点的程序化霓虹能量手枪（枪身/上盖/枪管罩/枪口/发光环/两侧发光条/橙色顶部光条/前后准星/握把/扳机/弹匣井），开火时枪口 0.09 s 星形闪光 + 点光源 + 屏幕中心射出的加法轨迹线；开火有后坐力（相机上抬 + 枪身偏移），换弹时枪身下压旋转。
- **选角娘**：`scripts/player_rig.gd`（muse_rig）加载 GLB 在场景中实时展示——标题页右侧吉祥物、选角台右侧大模型实时预览、对局左侧近景（略侧身面向镜头），带脚下霓虹环、背后光环、加法辉光、专属补光；说话时（语音回调）光环脉动；结算胜利时会开心地跳。GLB 缺失回退胶囊占位。

### 4.2 UI（`scripts/ui.gd`，1280×720 全代码构建）
- 字体：`fonts/ZCOOLKuaiLe-Regular.ttf`（中文）+ `fonts/Orbitron.ttf`（英文/数字），均 OFL，附授权文本；`scripts/fonts.gd` 带 SystemFont 回退。
- **标题**：左上当前角色卡（头像+中英文名+称号+特性）、右上最佳纪录卡（三档最佳分 + 图鉴进度 + 最高连击）、中央 WORD SHOT + 台词射击 + 副标题、难度三档药丸按钮、开始/选角/图鉴按钮、底部操作提示条。
- **选角台**：左侧详情面板（头像、名字、称号、特性、被动摘要、4 条 5 格属性条 + 评级字母）、底部 6 张角色卡（头像+英文名+中文称号+一句话卖点）、右上返回/确认按钮。
- **HUD**：左上得分/最佳/连击药丸；顶部中央台词卡（回合药丸、电影名、带 `___` 的空格 BBCode 高亮）；右上 HP（红格）+ 护盾（青格，仅 echo）+ AMMO 数字 + 弹匣格 + 换弹进度条 + 难度/词数；左下角色小卡；屏幕中心自绘准星（开火后扩张回弹）；中下 toast；底中语音字幕条（说话人 + 中文台词）；全屏受击红闪 / 护盾蓝闪。
- **暂停 / 结算 / 图鉴**：见第 2 节。

### 4.3 音频（全部由脚本生成，48 kHz / 立体声 / 16-bit WAV，峰值 −1.5 dBFS；BGM 为 OGG Vorbis）
- **BGM 3 首**（`tools/audio/synth_bgm.py`，numpy 合成 + ffmpeg libvorbis 编码，尾音回卷保证无缝循环）：
  `bgm_title.ogg`（96 BPM 合成器波，20.0 s）、`bgm_play.ogg`（132 BPM 驱动电子，29.1 s）、`bgm_result.ogg`（108 BPM 温暖胜利，17.8 s）。标题/选角/图鉴用 title，对局用 play，结算用 result；切换 0.6 s 淡入，暂停时 `stream_paused`。
- **音效 14 个**（`tools/audio/synth_sfx.py`）：`shot / hit_correct / wrong / damage / reload / round_start / combo / perfect / record / ui_move / ui_confirm / game_over / shield_break / word_whoosh`。
- **角色语音 48 条**（6 角色 × 8 事件：`select / round_start / correct / perfect / wrong / hit / finish_win / finish_lose`）：`audio/voice/{hero}/{event}.wav`。本地 TTS 服务（默认 `http://127.0.0.1:8080`，可用环境变量 `TTS_ENDPOINT` 覆盖；声线 `gw_gpt/gw_gemini/gw_ds/gw_kimi/gw_glm/gw_claude`）合成 → `finalize_voice.py` 去首尾静音、2× 升采样 48 kHz、归一化到 −1.5 dBFS。台词稿见 `tools/audio/voice_bank.json` 与 `scripts/game_config.gd` 的 `VOICE_LINES`（字幕与语音一致）。时长 1.36–5.50 s。
- **英文整句朗读 36 条（P1，已完成）**（`tools/audio/gen_quotes.py`）：`audio/voice/quotes/{quote_id}.wav`，用 `gw_gpt` 读完整英文台词（答案填好的整句）。答对时先播角色反应词，0.55 s 后切入原声台词并显示「原声台词 QUOTE」字幕，同时把本回合反馈时长延长到刚好播完；同一句在一局游戏内只播一次。36/36 全部生成，时长 0.80–3.52 s。
- **混音**：`Music / Sfx / Voice` 三条总线 + Master `AudioEffectLimiter`；`voice_mgr.gd` 单通道语音导演——优先级（hit/finish 4 > perfect/correct 3 > wrong/round_start 2 > select 1）、同事件冷却、说话时 Music 总线 duck −8 dB（0.10 s 压入 / 0.25 s 恢复）、字幕条时长跟随音频。
- **已知小瑕疵**：`finalize_voice.py` 的 `bad` 里列了 `echo/finish_win`（5.175 s）与 `luna/round_start`（5.500 s）两条，原因是超出脚本自定的 5.0 s 上限被截掉尾部余韵（文件正常可播、峰值 −1.5 dBFS），以及 `nemo_swimming`（0.795 s）等 3 条整句朗读略短于 0.8 s。

---

## 5. 文件结构

```
wordshot/
├─ project.godot / main.tscn          # Godot 4.8 工程（1280×720 Forward+，main.tscn 仅根节点）
├─ 开始游戏.cmd                        # 本机双击启动（依次找本目录 tools\godot\ → 上一级 ..\tools\godot\ → PATH 里的 godot）
├─ run_shots.cmd                      # SwiftShader Vulkan 截图脚本（可选，相对路径；需 Godot console 版）
├─ scripts/
│  ├─ game_config.gd                  # 常量、ROSTER、DIFFICULTY、HERO_GLB、计分/命中/瞄准公式、语音台词表
│  ├─ quotes_data.gd                  # QUOTES 36 条 + 取题/洗牌/生成槽位/校验函数
│  ├─ fonts.gd                        # Orbitron + ZCOOL KuaiLe 加载
│  ├─ main.gd                         # 场景搭建、状态机、回合流程、瞄准/开火/命中判定、存档、音频、调试钩子
│  ├─ player_rig.gd                   # 选角娘模型/光环/脚下霓虹环/说话脉动/GLB 缺失胶囊回退
│  ├─ voice_mgr.gd                    # 语音优先级/冷却/BGM duck/字幕
│  ├─ ui.gd                           # 标题/选角台/图鉴/HUD/暂停/结算/字幕条
│  ├─ selftest.gd                     # --selftest headless 逻辑自测（343 条断言）
│  └─ shots.gd                        # --shots 截图驱动（12 张 1280×720 PNG）
├─ shaders/sky.gdshader               # 夜空天空盒
├─ fonts/                             # Orbitron.ttf / ZCOOLKuaiLe-Regular.ttf + OFL 文本
├─ ui/portraits/{id}.png              # 6 张 256×256 头像（Blender Cycles）
├─ assets/heroes/{id}.glb             # 6 个萌系少女 GLB（Blender 程序化建模）+ roster_report.json
├─ audio/music/*.ogg                  # 3 首 BGM
├─ audio/sfx/*.wav                    # 14 个音效
├─ audio/voice/{hero}/{event}.wav     # 48 条角色语音
├─ audio/voice/quotes/{quote_id}.wav  # 36 条英文整句朗读（P1）
├─ tools/blender/                     # build_roster.py / render_roster.py / bl_common.py / lineup.png
├─ tools/audio/                       # gen_voice.py / gen_quotes.py / finalize_voice.py / synth_bgm.py / synth_sfx.py / voice_bank.json
├─ tools/godot/                       # 可选：自备 Godot 4.8 运行时放这里（159 MB，不入库，见 .gitignore）
├─ shots/                             # 12 张验收截图
├─ logs/                              # voice_report.json / quote_voice_report.json / sfx_report.json（*.log 运行日志不入库）
├─ LICENSE                            # MIT
└─ README.md
```

构建机（可选）上的目录结构相同；没有 `tools\godot` 里的 exe 时，用 PATH 里的 `godot`（或 console 版同版本运行时）即可。

---

## 6. 本机启动 与 自测/截图命令

**本机（双击 `开始游戏.cmd`）**：在仓库根目录双击 `开始游戏.cmd` 即可（依次找本目录 `tools\godot\` → 上一级 `..\tools\godot\` → PATH 里的 `godot`；若 Vulkan 启动失败会提示 `--rendering-driver opengl3 --rendering-method gl_compatibility` 兼容模式）。

**headless 自测**（在仓库根目录执行；`godot` 指 PATH 里的 Godot 4.8 console 版）：
```sh
godot --headless --path . -- --selftest > selftest.log 2>&1
```
（日志尾部先打印 `SELFTEST SUMMARY: PASS=n FAIL=0`、`SELFTEST RESULT: PASS`，再 `quit(0)`；有 FAIL 则退出码 1。无显示会话的服务环境里，Godot 退出后进程句柄可能未立即释放导致重定向命令挂住，可改为先落盘再读取日志。）

**截图**（在仓库根目录执行）：
```bat
call run_shots.cmd
```
`run_shots.cmd` 在 `tools\godot\` 下能找到 `vk_swiftshader_icd.json` 时会把它设为 `VK_ICD_FILENAMES`（找不到就不设），用 SwiftShader Vulkan + `--audio-driver Dummy` + `--resolution 1280x720` 跑 `-- --shots`，日志写 `shot_run.log`（支持 `--shot-only=N` 单张调试）。注意：若上一次 Godot 进程尚未完全退出（Windows 文件占用），`run_shots.cmd` 会在启动阶段直接返回 EXITCODE=1，后台 `taskkill /IM Godot_v4.8-stable_win64_console.exe /F` 后重试即可。

**资源重建（可选，已完成并落盘，仅作记录）**（在仓库根目录执行；需要 PATH 里有 `blender` / `python`，python 需装 numpy，BGM 编码需 ffmpeg）：
```sh
# 1) 建模 + 头像 + 合影
blender --background --factory-startup --python tools/blender/build_roster.py -- assets/heroes
blender --background --factory-startup --python tools/blender/render_roster.py -- portraits assets/heroes ui/portraits
blender --background --factory-startup --python tools/blender/render_roster.py -- lineup assets/heroes tools/blender/lineup.png
# 2) 48 条角色语音（raw 到临时目录 _raw/voice，再 finalize；需要本地 TTS 服务）
python -X utf8 tools/audio/gen_voice.py --raw _raw/voice --workers 3
python -X utf8 tools/audio/finalize_voice.py --raw _raw/voice --out audio/voice --report logs/voice_report.json
# 3) 36 条英文整句朗读（raw 到 _raw/voice/quotes）
python -X utf8 tools/audio/finalize_voice.py --raw _raw/voice --out audio/voice --report logs/quote_voice_report.json
# 4) BGM / SFX
python -X utf8 tools/audio/synth_bgm.py --out audio/music --raw _raw/bgm
python -X utf8 tools/audio/synth_sfx.py --out audio/sfx --report logs/sfx_report.json
```

---

## 7. 自测与截图结果

### 7.1 `--selftest`（`logs/selftest.log`，headless，退出码 0，日志中 `SCRIPT ERROR` / `ERROR` / `WARNING` / 泄漏告警均为 0）

```
SELFTEST SUMMARY: PASS=343 FAIL=0
SELFTEST RESULT: PASS
BOT SUMMARY: nova:OK score=1400 grade=S correct=8 perfect=8 hits=0 | mira:OK score=1400 grade=S correct=8 perfect=8 hits=0 | blaze:OK score=1752 grade=S correct=8 perfect=8 hits=0 | luna:OK score=1400 grade=S correct=8 perfect=8 hits=0 | volt:OK score=1400 grade=S correct=8 perfect=8 hits=0 | echo:OK score=1400 grade=S correct=8 perfect=8 hits=0
```

343 条断言按 `[section]` 分组：

| 分组 | 覆盖内容 | PASS 数（合计 343） |
|---|---|---|
| quotes | 36 条 ≥30、31 部电影 ≥15、id 唯一、每条恰 1 个 `___`、行 ≤90 字符、答案非功能词、干扰项恰 4 个且互异且≠answer、翻译/电影/年份/level 齐全；出题 8 题不重复、固定种子可复现、20 个种子无重复、3 档词数 3/4/5、词只来自该题、槽位不重叠且在边界内 | 23 |
| roster | 6 人字段齐全、GLB 路径 6 个互异、mods 表精确（nova 基线、mira 0.6、blaze 1.25/4、luna 0.86、volt 9/0.85、echo shield 2）、48 条语音行存在、字体自载 | 17 |
| assets | 6 GLB 可加载可实例化、6 头像存在且 256×256、缺失回退胶囊、3 首 BGM OGG 可载、14 个 SFX 均可载、48 个角色语音文件 + 36 条整句朗读文件 + WAV 可载、总线存在、语音优先级/抢占/冷却/duck/恢复、BGM 切换 | 27 |
| select | C 进选角、→/D/A/← 切换与回绕、点击卡片预览、Esc 回滚不写盘、Enter 确认写盘、标题角色卡同步、重启回读、D 切难度持久化、G 图鉴开/翻页/关 | 28 |
| rules | 速度公式（0 回合 4.2、7 回合 4.2+0.45×7、0.78/1.3/0.86 与组合）、半宽公式、瞄准方向与 ±20°/±12° 钳制、射线-面板判交（中心/上下沿/角度/背后/命中框边界）、`aim_at_point` 往返、连击/PERFECT/倍率/扣分下限、评级 S/A/B/C 及 blaze 缩放阈值、nova 8 连 PERFECT=1400 | 34 |
| gameplay | INTRO 4 词停在词门且不能开火、1 s 后进入 FLYING、0.5 s 飞行 4.2×0.5 m、空枪扣弹计 missed、错词 −25/清连击/不结束回合/不扣血、正确词 SUCCESS 填空 + 分数 + 连击 + 历史 + 学会、非 PERFECT 判定、PERFECT +40+10×combo、英文整句朗读排队/播放/字幕/反馈延长、Enter 跳过反馈、弹匣空自动换弹 + 换弹中禁射 + 1.0 s 后满匣、R 主动换弹/满匣忽略、正确词撞线 HIT（hp−1/−100/清连击/HIT 反馈/震屏）、错词撞线无害、HP 归零提前结束、8 回合整局结算数据与评级一致、结算 UI 行数、最佳分按难度分存、learned 写盘、三档难度词数与速度实测、固定种子重开可复现 | 106 |
| mods | mira 自动/手动换弹 0.6 s；blaze hp4 与 PERFECT 175/188 分；luna 4.2×0.86 实测慢 14%；volt 9 发打空后 0.85 s 满匣；echo 护盾吸收前 2 次、第 3 次扣血、HUD 护盾格 | 25 |
| flow | 暂停冻结/继续恢复/位置不变、暂停 R 重开清零、暂停 Q 回标题并清空词节点、UI 信号回调、6 次暂停-重开循环无词节点泄漏、结算 Enter/Esc、标题 Enter/空格开始、鼠标相对瞄准与钳制、相机平滑收敛、场景节点存在（词门/星尘 ≥30/相机/枪）、爆炸粒子 1 s 内清理 | 26 |
| save | 默认值、easy/hard 最佳分写盘、cfg 含全部 7 个键、learned 非空、blaze 高分更新最佳并显示新纪录、低分不覆盖最佳、清内存后从盘回读、图鉴计数、损坏存档回退默认 | 20 |
| bot | 6 角色各一局全自动通关（按正确词当前位置瞄准、等换弹、自然飞入可瞄窗再开火）：8 回合全对全 PERFECT、0 受击、满血、得分 1400（blaze 1752）、S 评级、结算一致；nova 在 easy/hard 也满分；echo 吃 3 次撞击（护盾吸收 2 次、第 3 次扣 1 血）仍打完 8 回合 5 对；nova 同场景 hp=2 无护盾 | 37 |

> 说明：自测在无声卡的远程会话（headless）里完成，Godot 用 Dummy 音频驱动，自测验证的是音频资源可加载、总线/duck/优先级状态机与不报错，不验证实际出声（本机运行时才有声）。
>
> 自测退出码 0、`logs/selftest.log` 中无 `SCRIPT ERROR` / `ERROR` / `WARNING` / `ObjectDB leaked`；截图为 SwiftShader 渲染，`logs/shot_run.log` 中同样无 `SCRIPT ERROR` / `ERROR` / `WARNING` / 泄漏告警（曾出现 OGG BGM 播放对象在退出时残留 1 个泄漏告警，原因是截图 08 暂停 BGM 后后续状态机未恢复、退出时 `stop()` 前仍为 paused；已在 `_shutdown_audio()` 先 `stream_paused=false` 再 `stop()`、shots 模式不启动 BGM 并修复同曲目重启路径，最终 12/12 干净退出）。

### 7.2 `--shots`（`logs/shot_run.log`，SwiftShader Vulkan，1280×720，`--audio-driver Dummy`）

```
SHOTS SUMMARY: saved=12/12 elapsed_ms=53759
SHOTS RESULT: PASS
```

无 `SCRIPT ERROR` / `ERROR`。12 张截图已逐张审看（仓库内 `shots/`）：

| # | 文件 | 内容 | 目检结论 |
|---|---|---|---|
| 1 | `01_title.png` | 标题页：角色卡（诺瓦头像+姓名+特性）、最佳纪录（轻松 1150 / 标准 1260 / 极限 —）、难度三档、开始/选角/图鉴、右下诺瓦 3D 立绘 + 霓虹环 | 文字清晰不溢出，角色是橙发萌系少女 |
| 2 | `02_select.png` | 选角台：左侧米拉详情（特性、被动、4 条 5 格属性条 + S/A/B/B）、右侧米拉 3D 实时预览、底部 6 张角色卡、底部字幕「米拉登场！换弹超快的喵！」 | 布局完整、预览模型清楚 |
| 3 | `03_play_intro.png` | INTRO：上方 `May the ___ be with you.` + 电影名，左侧诺瓦近景与字幕，远处词门 + 4 词（Destiny/Power/Light/Force）在门口，右下枪 | 清晰可读，构图正确 |
| 4 | `04_play_flying.png` | FLYING：4 词迎面飞来，屏幕中心准星，左上 SCORE 330 / COMBO ×2，右上 HP 5 格 / AMMO 4/6 + 弹匣格 + 难度，左下角色小卡 | 单词清晰，准星落在 Power 上 |
| 5 | `05_play_perfect_hit.png` | PERFECT：`We'll always have Paris.`（Paris 金色高亮）、`PERFECT! +160` 横幅、能量爆发粒子、COMBO ×3、字幕「完美！一枪命中，干净利落。」 | 填满 + 粒子 + 翻译反馈到位 |
| 6 | `06_play_wrong.png` | 打错词：`ship` 被击碎红色碎片、toast「✗ 打错了：ship −25」、COMBO 清零、正确词 ocean/world 仍在飞、回合继续 | 反馈清楚 |
| 7 | `07_play_hit.png` | 被击中：`There is no spoon.` 填上 spoon、红色横幅「被击中了…」、toast「被 spoon 撞到了！ −100」、红色受击闪屏、爆炸粒子、HP 掉 1 格、字幕「被单词撞到了啦！」 | 受击反馈完整 |
| 8 | `08_pause.png` | 暂停面板：继续 / 重新开始 / 返回标题 + 当前进度，背后压暗 HUD | 完整 |
| 9 | `09_result.png` | 结算：A 评级、得分 990、答对 7/8、命中率 100%、最大连击 ×5、开火/命中 7/7、错射/空枪 0/0、护盾 0 次、最佳纪录 1000；右侧 8 行台词回顾（7 行 ✓ 带答案高亮+翻译、1 行 ✗ 红色 -100） | 完整，长电影名自动截断 |
| 10 | `10_collection.png` | 台词图鉴：已学会 8/36，第一页 12 张卡——已学会的绿框 ✓ 带高亮答案 + 翻译，未解锁显示 `???` 与「答对这句台词后解锁答案与翻译」，分页 1/3，筛选按钮 | 完整，无重叠 |
| 11 | `11_play_hard.png` | 极限难度 volt：5 词（accept/decline/resist/ignore/refuse）迎面，AMMO 7/9、9 格弹匣、极限 HARD · 5 词，金发双马尾伏特在左 | 5 词清晰可读 |
| 12 | `12_play_echo.png` | echo 对局：HP 红格 + 护盾 2 青格，4 词（breaks/makes/holds/takes），绿发艾可在左，字幕条隐藏的干净态 | 护盾 HUD 可见，角色正确 |

### 7.3 资源清单

- **模型**：`assets/heroes/{nova,mira,blaze,luna,volt,echo}.glb`，每个 0.68–0.85 MB、2.2–2.8 万三角面、17–20 个材质（含发光发丝/眼睛/饰物）；`assets/heroes/roster_report.json` 记录尺寸/三角面/检查项（高 1.45–1.75、脚底 y=0、正面 +z、有发光材质全部 true）。`tools/blender/lineup.png` 为 6 人合影。
- **头像**：`ui/portraits/*.png` 6 张 256×256 RGBA（Blender Cycles CPU）。
- **BGM**：`audio/music/` 3 个 OGG（20.0 s / 29.1 s / 17.8 s）。
- **SFX**：`audio/sfx/` 14 个 WAV（0.11–1.7 s，峰值 −1.5 dBFS）。
- **角色语音**：`audio/voice/<hero>/<event>.wav` 48 条（1.36–5.50 s，48 kHz 立体声，`logs/voice_report.json`）。
- **英文整句朗读**：`audio/voice/quotes/<quote_id>.wav` 36 条（0.80–3.52 s，`logs/quote_voice_report.json`，bad=0）。
- **工具脚本**：`tools/blender/{bl_common,build_roster,render_roster}.py`、`tools/audio/{gen_voice,finalize_voice,gen_quotes,synth_bgm,synth_sfx}.py`、`voice_bank.json`；日志在 `logs/`。
- **文件校验**：本机与构建机两端，除 `tools/godot/` 的 Godot 运行时（159 MB，自备、不入库）外，全部 **160 个交付文件**（9 个脚本 / sky 着色器 / project.godot / main.tscn / 2 个 cmd / 6 GLB + roster_report.json / 6 头像 / 3 BGM / 14 SFX / 48 角色语音 / 36 英文整句朗读 / Blender 脚本+lineup / 音频工具+voice_bank / 12 张截图 / 5 份日志 / README）逐一 SHA-256 比对**完全一致**（160/160）。

---

## 8. 与设计的偏差 / 已知限制

1. **无真人声卡验证**：开发期的 Godot 运行都在无声卡环境（headless / SwiftShader + `--audio-driver Dummy`）下完成，自测覆盖资源加载与混音状态机，但「实际听感」（语音语速、BGM 响度平衡、duck 幅度）需在本机试玩确认；`开始游戏.cmd` 也建议双击实测一次。
2. **瞄准上限与边缘列**：按设计视角限制 ±20° / ±12°，单词在最外侧列（x = ±3.84）时，只有在距相机约 10.5 m 以内（yaw = atan(3.84/10.5) ≈ 20.1°）才进入瞄准范围；面板会继续飞到 z = 0，玩家越晚开枪窗口越大，但最外侧列单词可瞄准时间比中间列短。这是规格内行为（自动通关 bot 通过在安全距离「等待」验证了每回合可解），如果手感偏紧可以把 `AIM_YAW_MAX_RAD` 提到 24° 或把 `SLOT_X` 外列收到 ±3.5。
3. **结算反馈时长**：基础 1.8 s（1.5–2.0 s）；答对且本局首次听到该句英文朗读时会自动延长到刚好播完（实测 2.6–4.2 s，上限 4.5 s），Enter/点击仍可跳过。这是超出「1.5–2.0 s」的一处有意偏差（为 P1 整句朗读让路）。
4. **两条长语音**：`echo/finish_win`（5.18 s）与 `luna/round_start`（5.50 s）在 `finalize_voice.py` 的 5.0 s 上限处被截尾（`voice_report.json` bad 列表），听感上是句尾余韵略短；`nemo_swimming` 等 3 条整句朗读短于 0.8 s 提示线但内容完整。README 如实列出。
5. **英文整句朗读「每局只播一次」**：为了不拖慢连续游玩，同一句在一局游戏内只播第一次答对；重开一局会重置。36 条均已生成可用。
6. **没有完整音量面板**：只做了固定合理电平（BGM −7 dB、duck −8 dB、语音 0 dB、SFX 各自基准）+ Master 限幅器，不提供音乐/音效/语音开关；与规格允许的「简化为固定合理电平」一致。
7. **选角娘是静态模型**：GLB 为单网格无骨骼，动画靠 `player_rig.gd` 对整模型做呼吸起伏、轻微摇摆、说话光环脉动、结算欢呼跳和脚下光环旋转；没有肢体骨骼动画。
8. **3D 模型观感**：程序化建模的 chibi 少女（大眼睛、腮红、发型/发饰/裙装/袜子鞋子等按人设区分），风格偏圆润 Q 版而非精细二次元立绘；在游戏内（小尺寸、有辉光）观感可以，特写时头发/五官细节有限。`tools/blender/lineup.png` 可先睹为快。
9. **截图来源**：12 张截图均为 SwiftShader 软件渲染（1280×720）；构建环境无真实 GPU，真机 Vulkan 下辉光/AA 可能略有差异。
10. **进程残留**：开发过程中曾出现 Godot 在 Windows 服务会话中退出后句柄未释放导致后续运行报「另一个程序正在使用此文件」，可先 `taskkill /IM Godot_v4.8-stable_win64_console.exe /F` 结束残留进程再重试；最终交付文件与本机文件同名同 SHA256（见 7.3 文件校验）。

---

## 9. 下一轮建议

1. 真机试玩后调手感：瞄准角度上限/灵敏度（`MOUSE_SENS`）、飞行速度基数（4.2）、最外列 x（±3.84 → ±3.5）、PERFECT 窗口。
2. 给 6 个角色增加骨骼/变形动画（眨眼、说话口型、挥手、受击表情），或改为带骨骼的 GLB。
3. 台词库扩充到 60–80 条（每部电影 2–3 条），增加「台词连击主题包」（按电影/年代筛选题包）；图鉴增加按难度/电影筛选与滚动。
4. 语音面板与字幕开关键；继续打磨 BGM 编曲层次。
5. 为选角娘做中英双语台词朗读（在念题时用 TTS 声线读英文句子），并给每回合加上「电影原声」氛围音。
6. 打包 Windows 可执行文件（export preset + rcedit 图标），或保留 `开始游戏.cmd` 作为免安装便携版。


---

# M2 / v2 更新（2026-12-29）：第一人称 · 打击感 · 六人大招 · 电影时刻 · 台词配音优先

> 本段为 v2 增量说明，与上文 v1 章节冲突处以本段为准（v1 原文保留作历史记录）。
> v2 只改程序侧：`scripts/**`（新增 `first_person_rig.gd`）、`shaders/ult_filter.gdshader`、`shots/**`、`logs/selftest.log`、`logs/shot_run.log`、本 README；`main.tscn` / `project.godot` 未改。
> v2 资源：音频（`audio/sfx/*` 40 条、`audio/voice/{hero}/ult.wav` 6 条、`audio/voice/quotes/{hero}/*.wav` 6×36 可选角色版、BGM 重编）、美术（`assets/heroes/*.glb`、`ui/portraits/*.png` Max 512、`ui/cutins/{hero}.png`）、剧照（`assets/stills/{quote_id}.jpg` 36 张）。程序在所有资源缺失时均有回退，不崩。

## 10.1 操作（v2）

| 输入 | 作用 |
|---|---|
| 鼠标移动 | 瞄准（视角平滑跟随；范围 ±32° 水平 / ±20° 垂直；灵敏度 `MOUSE_SENS=0.0030`）。准星悬停到单词 → 单词金色高亮 + 准星角括号锁定框 |
| 鼠标左键 | FLYING 阶段开火（射线取相机**真实**前向 `-camera.global_transform.basis.z`）。RESOLVED 阶段**不再**跳过/打断台词朗读 |
| `F` / 鼠标右键 | 释放当前角色大招（能量 100%，仅 PLAY + FLYING；`ult_ready` 满能量提示） |
| `R` | 主动换弹（三连音 `reload_out → reload_in → reload_rack` + 换弹动画；volt 大招期间无需换弹） |
| `Enter` / 空格 | 标题开始；选角确认；RESOLVED 跳过（会停止台词朗读并清理剧照/字幕再进入下一回合）；暂停继续；结算再来一局 |
| `Esc` | PLAY 中暂停（冻结单词、大招计时、剧照动画；不产生任何计时泄漏）；暂停中再按 = 继续；选角取消；图鉴返回；结算返回标题 |
| `A`/`D`/`←`/`→`、`C`、`G`、图鉴内 `F`、暂停菜单 `R`/`Q` | 同 v1 |

**相机修正（修复「鼠标/枪和射线指向相反」）**：Godot 相机绕 Y 正角向左转，而 `Cfg.aim_dir()` 的 `+yaw` 指向右，v1 的 `camera.rotation = Vector3(cam_pitch + kick, cam_yaw, 0)` 用反了符号。v2 改为 `camera.rotation = Vector3(cam_pitch + kick*0.035, -cam_yaw, roll)`，开火射线直接取相机真实前向（含 `HIT_TOLERANCE=0.06 m` 容差），`aim_dir/aim_angles` 的数学符号不变（+yaw 右、+pitch 上）。selftest 用 9 组 yaw/pitch 断言 `-camera.basis.z · aim_dir ≈ 1`，并断言 `aim_move(+x)` 后相机前向 x 为正。

## 10.2 第一人称（`scripts/first_person_rig.gd`）

- 对局中**不再显示全身 muse 模型**（`muse_rig.visible=false`）；标题 / 选角台 / 结算仍显示全身 3D 立绘。
- 相机子节点 `FirstPersonRig`（`Node3D`，全程序化几何体 + StandardMaterial3D，无新 GLB）：右下角**手臂 + 手套 + 专属涂装枪**（左手托枪、右手握把，手套/袖口/枪身/发光条随角色 `color/accent` 重着色）。
  - nova：橙白青能量手枪（能量轨、能量线圈、数据芯片）；mira：薄荷猫爪弹射枪（猫耳、肉垫、爪环）；blaze：红焰爆能枪（三片火焰鳍、扩口焰口）；luna：紫金星月枪（月牙+星、银线）；volt：金蓝电弧枪（三重电弧线圈、闪电纹、电池包）；echo：绿声波枪（声波环、喇叭口、麦克风栅）。
- 动画全程序驱动：待机呼吸浮动、瞄准摆动滞后（`aim_yaw/aim_pitch` 带动枪身倾斜）、开火后坐力弹簧 `fire(recoil)` + 枪口星形加色闪光/点光 + 烟圈 + 抛壳（小弹壳弧线飞出落地消失）+ 相机 FOV 脉冲；换弹 `reload(dur)`：枪下沉+侧倾 → 弹匣滑出/装回 → 拉栓 → 回位（时序随 `dur` 缩放：mira 0.6 s、普通 1.0 s，mira 大招 0.15 s）；`set_ult_active(true)` 发光条/枪口光改角色色强化；`show_ult_cast(hero, dur)` 举枪转枪姿态；`flash_hit(kind)` 命中时枪口脉冲环 + 轻微下震。
- 公开接口（selftest 使用）：`setup(camera, hero)`、`set_hero(hero)`、`update(dt, aim_yaw, aim_pitch, state_info)`、`fire(recoil)`、`reload(dur)`、`set_ult_active(on)`、`show_ult_cast(hero, dur)`、`flash_hit(kind)`、属性 `visible`；`gun_root` 现指向 `fp_rig.gun`。
- HUD 常驻当前角色头像（左下角色卡 60px 头像 + 名称/称号；大图见 `ui/portraits/{id}.png`）。selftest 断言 `fp_rig` 为 camera 子节点、对局可见、`muse_rig` 隐藏、接口调用有状态变化、6 角色枪身材质色互不相同。

## 10.3 打击感与动效

- **开火**：枪口闪光/光晕/烟圈、抛壳、后坐力（枪身后坐+上跳+回弹弹簧、相机 kick + FOV 冲击）、**加粗渐变激光弹道**（角色色，从枪口到命中点，双层加法光束 `ShotTracer` + `ShotTracerGlow`，volt 大招时变金色电弧）、开火音 `shot_{hero}`（缺失回退 `shot`）、屏幕微震。
- **命中正确词**：
  - **顿帧** `hitstop_t = 0.07 s`（70 ms，真实时间计时）：期间**冻结全部游戏逻辑推进**（单词位移、阶段计时、回合推进不走），但飘字 / 碎片 / 粒子 / 相机 kick 仍按真实时间动画。
  - FOV 冲击脉冲（+`FOV_PULSE*1.6` 后回落）、镜头微震+微滚、准星 **X 命中标记**（正确=青 / PERFECT=金 / 错误·被撞=红，0.18 s）、屏幕空间飘字（`+150` / `PERFECT!` / `COMBO ×n` 跟随命中点向上飘散渐隐）、冲击波环（`ShockRing`）、单词炸成**带字 3D 碎片**（`Label3D` 字母向各方向飞散+旋转+缩小+淡出）、角色色火花粒子、命中白闪 `hit_flash` 短闪。
  - PERFECT 命中触发 **0.25× 子弹时间 0.3 s**（用自管 `time_scale_mul` 倍率缩放游戏逻辑 dt，真实时间计时；**不改 `Engine.time_scale`**，避免影响物理/暂停/退出；暂停/重开/退出恢复 1.0，selftest 结尾断言 `Engine.time_scale == 1.0` 且 `time_scale_mul == 1.0`）。
- **错词**：`wrong_buzz`（缺失回退 `wrong`）+ 红色 X、屏幕边缘红闪、COMBO 清零动效（COMBO 药丸抖动变红）、`−25` toast、红/橙碎片。
- **被撞**：红晕暗角（`HurtVignette`）+ 红闪 + 屏幕抖动 + 短顿帧 + `damage`/`hit_impact`；有护盾时蓝色护盾碎环（`shield_break` + 准星蓝环扩散/碎片）+ 扣护盾不扣血。
- **换弹**：`reload_out → reload_in → reload_rack` 三连音按进度 0% / 55% / 86% 分布（缺失回退 `reload`）+ 换弹动画 + HUD 弹匣条；换弹时长按 hero 被动与大招倍率动态（`reload_time_current()`）。
- **连击升级**：`combo_up`（缺失回退 `combo`）+ COMBO 数字弹跳；满能量 `ult_ready` + 能量卡金色闪烁 + `READY` 提示。
- 所有临时节点（飘字 / 碎片 / 冲击环 / 爆点 / 弹壳 / 烟圈）在寿命到期、换回合、重开、回标题时 `free()` 回收；`--selftest` 无 `ObjectDB leaked` / 孤儿节点告警。

## 10.4 六个大招（能量 0–100）

能量规则：每次**正确命中**（correct 或 perfect）+25（上限 100）；满 100 才能释放（`F` 或鼠标右键，仅 `PLAY + FLYING`，非顿帧、非施放锁）；释放后清零并进入 `ULT_CAST_LOCK = 0.6 s` 施放锁（游戏逻辑时间；期间不能再次释放）；换弹中也可释放（会取消换弹并补满对应弹匣）；能量在 RESOLVED / 回合切换间保留；`start_run` / 回标题清零；暂停冻结大招计时与施放锁。每局约 2 次（8 回合 × +25 = 200）。数值常量在 `game_config.gd`（`ULT_*`），`ROSTER` 每人均含 `ult_name/ult_desc/ult_dur`（选角台详情面板显示技能名/时长/说明）。

| 角色 | 大招名 | 时长 | 效果（v2 实现值） |
|---|---|---|---|
| nova | 全知检索 | 6 s | 所有飞行词速度 ×0.60；正确词显示**金色锁定框**（`locked` 标志，边框金色脉动）；弹匣立即补满并取消换弹。 |
| mira | 猫步连闪 | 8 s | 立即 +2 护盾（本次开局的 `shield_max` 永久 +2，护盾值补 +2 不超过上限；同一局重复释放不再叠加上限）；弹匣补满；8 s 内换弹时间 ×0.25（0.6→0.15 s、1.0→0.25 s、0.85→0.2125 s）。 |
| blaze | 烈焰爆裂 | 瞬发（本回合） | 立即焚尽本回合所有仍在飞的干扰词（正确词继续飞）；本回合得分 ×1.5。计分公式 `int(round(raw × hero.score_mul × 1.5))`，`raw = 100 + (perfect?40:0) + 10×combo`；例：blaze PERFECT combo0 → `round(140×1.25×1.5)=round(262.5)=263`，PERFECT combo4 → `round(180×1.875)=338`，SUCCESS combo0 → `round(100×1.875)=188`。 |
| luna | 星月时停 | 8 s | 所有单词速度 ×0.15（与 luna 被动 `slow_mul=0.86` 叠乘）；生效期间全屏**星空滤镜**（`shaders/ult_filter.gdshader`：漂浮星点+紫霞带+边缘暗角，SwiftShader 可渲染）。 |
| volt | 超频速射 | 8 s | 不耗弹药、无需换弹（弹匣数不减、打空也不触发换弹、始终可开火、手动换弹被忽略）；弹道变**金色电弧**（`ult_bolt_gold`，HUD 弹匣显示 `∞/9`）；枪/粒子金色强化。 |
| echo | 声波冲击 | 4 s | 所有飞行词 `z = max(z − 10, SPAWN_Z=-30)`；4 s 内速度 ×0.6；本局 hp +2（≤ hp_max）；+1 护盾（`shield_max` +1，护盾值 +1 不超过上限）。 |

- 速度倍率叠加：`v = (4.2 + 0.45×round) × diff_speed × hero.slow_mul × ult_slow_mul`；`_apply_ult_speed()` 在大招开始/结束时即时重算（`word["speed"] = base_speed × ult_slow_mul`）。大招计时器只在游戏逻辑时间推进（顿帧/暂停不流逝，子弹时间用缩放后的 dt）。
- 大招演出：全屏 Cut-in `ui/cutins/{id}.png`（无图时回退：头像放大 + 角色色块）从右侧滑入 + 过冲回弹 + 左侧滑出淡出、径向速度线、角色色扫色条、大字技能名 + 台词字幕、专属 `ult_{hero}` 音效（音效由构建机生成）+ `ult` 语音（`VOICE_LINES[hero]["ult"]`，Voice 总线；字幕条同显）+ 角色色粒子 + 持续状态滤镜（nova 金锁定框 / luna 星空 / volt 金弹道 / mira 换弹飞快 / blaze 火焰粒子 / echo 声波环）。HUD 左下大招卡显示能量槽 / 满能量 READY / 发动中剩余时间条。
- 清理：暂停仅冻结；`restart_run` / `quit_to_title` / `_finish_run` 清空能量、激活态、计时器、cut-in、滤镜、枪光、`time_scale`。
- 全自动 bot 通关路径**不释放大招**（与 v1 期望一致：nova 1400、blaze 1752）；另有直接调用 `use_ult()` 的单元断言逐人覆盖全部效果。

## 10.5 台词配音（修复「成功时几乎听不到配音」）

- 命中正确词**同一帧**（进入 RESOLVED 时）立即播放所选角色的英文整句朗读：优先 `res://audio/voice/quotes/{hero}/{quote_id}.wav`（`FileAccess.file_exists` 且 `Cfg.QUOTE_VOICE_FALLBACK[hero]` 不为 true），否则通用 `res://audio/voice/quotes/{quote_id}.wav`；走 `Voice` 总线（BGM duck 整段台词）。`quote_player` 为独立 `AudioStreamPlayer` 但同一 `Voice` 总线。
- **优先级**：台词最高（`VOICE_PRIO["quote"]=5`）。`voice_mgr.set_quote_hold(dur)` 在台词期间持有麦克风：任何中文角色事件（`correct/perfect/wrong/hit/round_start`）被丢弃（`stats_blocked_quote` 计数），不会打断/停止台词；台词播放期间 Voice 总线上只有台词在响。
- **完整播完**：`phase_dur = max(原反馈时长 1.8 s, quote_len + 0.3 s)`，`phase_t` 从播放起点计；**鼠标左键不再跳过/停止朗读**（RESOLVED 期间左键无效果）；只有 `Enter` / 空格 可跳过（跳到 `_after_resolve()` 并停台词、清字幕/剧照/锁）。同一句重复命中每次都播（去掉 v1 `_quote_played_once` 限制）；去掉 0.55 s 延迟与先播中文 correct/perfect 反应。
- 字幕：命中后字幕显示 `原声台词 QUOTE` + 完整英文台词（`line.replace("___", answer)`）；剧照时刻同时显示完整英文句（答案高亮角色色）+ 中文翻译。
- 回退：`QUOTE_VOICE_FALLBACK` 常量（`game_config.gd`，默认 `{}`；6 声线 probe 全部 ok、无需 fallback）或角色文件缺失/解码失败 → 自动用通用版，不报错。当前快照（P2 集成）：通用 36/36 在盘，6 角色目录各 36 条共 **216 条角色版全部在盘**（`hero_quote_voices=216`），6 角色实际命中选择角色版路径；selftest 的 `hero_{id}_quote_path_is_hero_voice` 按实际文件判定并断言为角色版路径。

## 10.6 电影剧照「电影时刻」

- 正确命中（correct / PERFECT）进入 RESOLVED 后显示 `res://assets/stills/{quote_id}.jpg`：16:9 画框 760×427.5（约屏宽 59%，居中偏上 y=168，不挡大字幕/翻译/字幕条）；**Ken Burns** 缓推（1.06→1.16 缓慢放大 + 轻微平移）；左右**胶片齿孔**边条 + 上下黑色遮幅 + 暖色 Grade/Vignette；入场白闪→缩放弹入（1.12→1.0）+ `still_pop` 音效（缺失回退 `ui_confirm`，每回合一次）；画框下方：`《电影中文名》 Movie EN · Year`、完整英文台词（打中的答案词用角色色高亮）、中文翻译。
- 用 `Image.load_from_file` + `ImageTexture.create_from_image` 运行时加载（与 v1 头像同一套，无编辑器导入依赖；SwiftShader 正常）。
- 缺失剧照：优雅回退 v1 文字卡（画框内显示整句英文 + 角色色边框，不显示空白框、不报错、不播 still_pop）。`Cfg.STILL_MODE` 可总开关。
- 生命周期：暂停冻结（`advance` 不被调用 + Control `PROCESS_MODE_PAUSABLE`）；Enter/空格 skip、回合自然结束、`_after_resolve`、重开、回标题、结算、`clear_transient` 全部清理；intro/FLYING HUD 只显示挖空句子，不剧透图像。
- 图鉴：已学会卡片显示 16:9 剧照缩略图（96×54，卡片左侧；右侧为高亮句+翻译），未学会不显示图（`???` + 未解锁）；剧照缺失时缩略图位置显示「无剧照」文字占位；4×3 分页、翻页、`F` 已学会筛选、`Esc` 返回保持可用，1280×720 不溢出。
- 结算 RESULT 台词回顾每行左侧加 88×50 剧照缩略图（未答对/缺失显示占位）。
- 版权：剧照版权归原影片方所有，仅用于本地个人学习/游玩展示，不再分发、不上传公网（来源记录见 `assets/stills/SOURCES.md`）。

## 10.7 音效 / 语音清单（程序侧加载，v2）

- `_setup_audio` 加载 `SFX_BASE_VOLUME_DB` 中全部 **40** 条（v1 既有 14 + v2 新 26）：`shot, hit_correct, wrong, damage, reload, round_start, combo, perfect, record, ui_move, ui_confirm, game_over, shield_break, word_whoosh` + `shot_nova, shot_mira, shot_blaze, shot_luna, shot_volt, shot_echo, hitmarker, hitmarker_crit, wrong_buzz, hit_impact, reload_out, reload_in, reload_rack, combo_up, ult_ready, ult_nova, ult_mira, ult_blaze, ult_luna, ult_volt, ult_echo, still_pop, unlock, countdown_tick, freeze_in, freeze_out`。v2 新名在文件缺失时 `play_sfx_alt()` 自动回退旧音（并如实记入 `sfx_calls`）；加载失败只打印 `missing_sfx` 不报错。
- 语音：`VOICE_EVENTS` 9 个（新增 `ult`），6×9=54 条 `audio/voice/{hero}/*.wav`；`VOICE_PRIO` 新增 `ult=5, quote=5`；`VOICE_COOLDOWN["ult"]=0.5`；`VOICE_LINES[hero]["ult"]` 与 `tools/audio/voice_bank.json` 一致（nova「全知检索，答案已锁定！」/ mira「猫步连闪，护盾展开喵！」/ blaze「烈焰爆裂，燃尽杂音！」/ luna「星月时停，时间慢下来吧。」/ volt「超频速射，火力全开！」/ echo「声波冲击，退后！」）。
- BGM 3 首 OGG 文件名不变（由 `tools/audio/synth_bgm.py` 重编）。

## 10.8 selftest（v2：`logs/selftest.log`，headless + Dummy 音频驱动）

```
AUDIO_SELFCHECK driver=Dummy bgm_streams=3 sfx=40/40 voices_ready=54 quote_voices=36 hero_quote_voices=216 cutins=6 stills=36 bus=4 missing_sfx=[]
SELFTEST SUMMARY: PASS=757 FAIL=0
SELFTEST RESULT: PASS
BOT SUMMARY: nova:OK score=1400 ... blaze:OK score=1752 ... (6 人全对全 PERFECT，bot 不放 ult)
```

- 退出码 0；日志中 `SCRIPT ERROR` / `ERROR` / `WARNING` / `ObjectDB leaked` 均为 0。
- 断言总数 757（v1 343 条中冲突项按新设计更新 + 新增；P2 集成追加 6 角色×角色版台词路径、选角面板 6 人布局与遮挡、剧照遮字幕/隐藏枪、Cut-in 与字幕条不重叠等断言）。新增分组：`camera`（相机 yaw 取反、9 组相机真实前向·aim_dir 点积≈1、aim_move 符号、±32°/±20° 极限、MOUSE_SENS、fire_shot 走相机真实前向命中/空枪、最外列 x=±3.84 在 6.5 m 内可瞄、悬停高亮）、`fp`（first_person_rig 节点/接口/后坐力/闪光/抛壳/换弹弹匣滑出/举枪/命中环/瞄准摆动/6 角色配色与装饰/对局可见+muse 隐藏+标题选角恢复）、`feel`（顿帧冻结 word.z 与 phase_t 且到期恢复、FOV 脉冲回落、hitmarker/floater/碎片生成与回收、子弹时间 0.25× 真实 0.3 s 恢复且 `Engine.time_scale==1.0`、错词 buzz+红闪+COMBO 断裂、被撞红晕+顿帧、护盾碎蓝环、换弹三连音+动画时长、连击音效、角色专属枪声与角色色弹道）、`quote_voice`（命中同帧开播、角色版优先否则通用、时长=流长、`phase_dur ≥ quote_len+0.3`、左键不跳过不停播、中文 correct/perfect 被挡、Enter/空格跳过并停播、重复命中仍播、缺失/回退标记走通用、36 通用文件逐条在盘、6 角色目录 0–36 计数）、`ult`（能量 +25/上限 100/未满无效/满清零/0.6 s 施放锁/暂停冻结/重开回标题清空/右键与 F 释放、6 人大招数值逐项与到期恢复、blaze ×1.5 取整、mira 上限规则、echo 回退 clamp、volt 不耗弹/金弹道、HUD 满能量提示、Cut-in 与滤镜状态）、`still`（36 张 1280×720 全可加载、命中即显示+quote_id+纹理+still_pop 一次、画框 16:9≈59%、Ken Burns 变化、暂停冻结、skip/回合结束/重开清理、intro 不显示、缺失回退文字卡、图鉴 learned 缩略图/未解锁无图、结算回顾缩略图、剧照期间隐藏字幕条与第一人称枪、三行字幕在屏内留边）、`layout`（选角详情面板 6 人：大招名+说明 2–3 行不溢出/不压属性条/各区块无重叠；默认选中诺瓦显示「全知检索」）、`audio_v2`（VOICE_PRIO/COOLDOWN/EVENTS、6 条 ult.wav 可在盘加载、40 SFX 在盘、cut-in 与头像清单、quote hold duck）、末尾 `final_*` 不变量（time_scale=1.0、无 FX 残留、无剧照/大招激活、台词播放器空闲）。
- 与音频/美术同步相关的清单：`audio/voice/quotes/{hero}/` 6 角色 × 36 = **216 条角色版已全部同步**（6 声线 probe 全部 ok、无 fallback，`QUOTE_VOICE_FALLBACK={}`；新增断言 6 角色各真实命中一次且 `quote_path_used` 为 `res://audio/voice/quotes/{hero}/{quote_id}.wav`）；`ui/cutins/` 6 张已同步（含 6 人 `cutin_*_loads` 断言）；`audio/voice/{hero}/ult.wav` 6 条、SFX 40 条、BGM 3 首均在盘。

## 10.9 shots（v2：`logs/shot_run.log`，SwiftShader Vulkan，1280×720，Dummy 音频）

```
SHOTS SUMMARY: saved=22/22 elapsed_ms=87578
SHOTS RESULT: PASS
```

保留 v1 的 `01..12` 文件名（内容按 v2 界面更新：第一人称手臂+枪、HUD 头像/能量卡、剧照时刻、图鉴缩略图），新增 `13..22`：

| # | 文件 | 内容 |
|---|---|---|
| 1 | `01_title.png` | 标题页（v2 诺瓦 3D、提示条含 F/右键大招、v2.0） |
| 2 | `02_select.png` | 选角台米拉预览 + 详情面板底部大招信息（属性行压缩上移，大招 2 行完整显示不重叠） |
| 3 | `03_play_intro.png` | INTRO：挖空句子 + 词门 + 第一人称手臂/枪 |
| 4 | `04_play_flying.png` | FLYING：4 词迎面、准星悬停高亮锁定框、HUD 头像/能量槽 |
| 5 | `05_play_perfect_hit.png` | PERFECT 命中瞬间的 POV 打击帧：准星金色 X 命中标记 + `PERFECT! +160` 飘字 + 字母碎片 + 角色色弹道 + 枪口闪光/烟圈/抛壳（同回合的「电影时刻」剧照见 14） |
| 6 | `06_play_wrong.png` | 错词：船/船碎片、红色 toast、COMBO 清零 |
| 7 | `07_play_hit.png` | 被撞：红晕暗角 + 红色 X + 被 spoon 撞到 −100 |
| 8 | `08_pause.png` | 暂停面板（含大招能量） |
| 9 | `09_result.png` | 结算：A 评级 + 台词回顾带剧照缩略图 |
| 10 | `10_collection.png` | 台词图鉴：已学会卡片带剧照缩略图 |
| 11 | `11_play_hard.png` | 极限难度 volt 5 词，第一人称金蓝电弧枪 |
| 12 | `12_play_echo.png` | echo 对局（护盾 HUD），绿色声波枪 |
| 13 | `13_pov_fire.png` | POV 开火瞬间：枪口闪光/光晕、角色色弹道、X 命中标记、+分飘字、字母碎片、冲击环 |
| 14 | `14_pov_still_moment.png` | 剧照「电影时刻」：16:9 画框 + 齿孔 + 电影名/年份 + 英文台词（答案角色色高亮）+ 中文翻译（整体上移 6px，屏内留边） |
| 15 | `15_pov_ult_cutin.png` | 诺瓦大招 Cut-in：`ui/cutins/nova.png` 滑入 + 速度线 + 带底标签 ULTIMATE + 技能名上移至 y≈486 + 台词行 y≈572（不压底部字幕条） |
| 16 | `16_ult_active_luna.png` | 露娜星月时停生效：星空滤镜 + 剩余时间条（5.4s）+ 减速中的词 + 字幕 |
| 17 | `17_select_nova_v2.png` | 选角台明确选中 v2 诺瓦（卡片高亮 NOVA、左栏诺瓦）+ 大招「全知检索（6s）」2 行说明完整显示 |
| 18 | `18_pov_reload.png` | 换弹中：HUD 换弹条 2/6 · 换弹中 0.5s |
| 19 | `19_pov_hit_marker.png` | 命中瞬间：PERFECT X 标记 + 字母碎片 + 飘字 + 枪口环 |
| 20 | `20_collection_stills.png` | 图鉴 12 张已学会卡片带剧照缩略图 |
| 21 | `21_pov_hit_impact.png` | 被撞：红色暗角/闪屏 + 红色 X + HP 掉格 + −100 |
| 22 | `22_ult_cutin_mira.png` | 米拉（v2 新角色）大招「猫步连闪」Cut-in：`ui/cutins/mira.png` 橙青→薄荷色滑入 + 速度线 + ULTIMATE 标签 + 技能名 + 台词字幕（薄荷色滤镜生效） |

## 10.10 v2 集成与 UI 细节修正（P2）+ 已知限制

**P2 集成复跑（音频与剧照全部同步后）**
- `AUDIO_SELFCHECK`：`sfx=40/40 voices_ready=54 quote_voices=36 hero_quote_voices=216 cutins=6 stills=36 missing_sfx=[]`。
- 台词配音：`audio/voice/quotes/{nova,mira,blaze,luna,volt,echo}/` 各 36 条 = **216 条角色版全部同步**；6 声线 `logs/quote_voice_voices_probe.json` 全部 ok，**无 fallback**（`QUOTE_VOICE_FALLBACK = {}`）。selftest 新增「6 角色 × 真实命中 1 次 → `quote_path_used == res://audio/voice/quotes/{hero}/{quote_id}.wav`、`quote_is_hero_voice=true`、`phase_dur ≥ quote_len+0.3`」，6/6 PASS；`_count_hero_quote_files() == 216`。
- 选角台详情面板重排（`ui.gd` `_build_select`）：面板 432×448；特性 y=160 h=42（14px）、被动摘要 y=206 h=22（12px）、4 行属性行 y=234 起步进 33（条 40×18、等级字 24px）、大招说明 `_sel_ult` y=366 h=74（12px 自动换行 2–3 行，line_spacing=1）。6 个角色均不溢出、不压属性条、不碰下方卡片（y=538）；selftest `layout` 组逐人断言（含最长的 echo 三行）。`shots.gd` 17 号镜头改用 `select_hero_at("nova")` 明确选中诺瓦（原 `select_step(0)` 在已选米拉时不切换）并打印校验行。
- 「电影时刻」叠字修正：剧照可见（`is_still_active()`）期间底部字幕条 `_sub_panel` 不显示（`show_subtitle` 检测到 still 激活即只更新 `last_subtitle_text` 不显示；`show_still` 亦主动隐藏），第一人称枪 `fp_rig.visible=false`（`_start_still` 隐藏、`_clear_still` 在 PLAY/PAUSED 恢复，`refresh_visuals` 以 `not still_active` 守卫）；剧照画框上移 `STILL_FRAME_Y=162`，三行说明 y=605（电影名 16px）/633（英文 32px）/677（中文 19px，底 705）屏内留边，无叠字。skip / 回合结束 / 重开 / 回标题 / 结算均清理并恢复枪。
- 大招 Cut-in（`ui.gd`）：技能名 `_ult_name_lbl` y=486（66px）、台词行 `_ult_sub_lbl` y=572（24px），底部字幕条在 cut-in 期间隐藏（cut-in 自带台词行）；`ULTIMATE` 标签加半透明圆角底（`_ult_tag_bg`）避免压在顶部台词卡文字上。
- 复跑结果：`SELFTEST SUMMARY: PASS=757 FAIL=0`（退出码 0，无 SCRIPT ERROR / ERROR / WARNING / leaked）；`run_shots.cmd` `saved=22/22 PASS`（`elapsed_ms=87578`，无 ERROR/WARNING/leaked）。23 张目检时发现 05 原先拍的也是剧照时刻（与 14 重复、看不到打击帧），已改回「PERFECT 命中瞬间的 POV 打击帧（命中 X 标记/飘字/碎片/弹道/枪口闪光）」；另新增 22 米拉大招 Cut-in 展示 v2 新角色。`02/05/14/15/17` 均已拉回本地目检：02 米拉面板大招两行完整不压属性条；17 选中诺瓦、左栏诺瓦 +「全知检索（6s）」两行；05/14 剧照三行清晰，无字幕条叠字、无枪遮挡；15 ULTIMATE 带底、技能名与台词行不压字幕条。

**已知限制 / 待同步项**
1. 音频（40 SFX / 54 角色语音含 6 条 ult / 216 条角色版台词朗读 / 3 首 BGM）与美术（6 GLB v2、6 张 512 头像、6 张 Cut-in）、剧照 36 张均已同步并在构建机加载（`hero_quote_voices=216, cutins=6, stills=36`）。无待同步项。
2. 本工程未在真实声卡/真 GPU 上人工试玩：顿帧、子弹时间、大招计时与音效触发由 selftest 直接调用逻辑步进验证；SwiftShader 截图为软件渲染；音频实际听感（角色版台词音色/语速）需本机试听确认。
3. 镜头/枪模型是程序化方块几何体（无骨骼），风格偏赛博粗像素；贴图/骨骼动画建议后续迭代。
4. 子弹时间用自管 `time_scale_mul`（仅缩放游戏逻辑 dt，不缩放引擎 `Engine.time_scale`），`--selftest` 结尾断言引擎值保持 1.0。
5. `Cfg.QUOTE_VOICE_FALLBACK` 保持 `{}`（6 声线均合格）；如后续个别角色改为不合格，只需在 `game_config.gd` 填入 `{"hero": true}` 即自动回退通用版，无需改 main。
6. 剧照期间字幕条与第一人称枪隐藏属有意设计（让电影时刻画面干净、台词由剧照下方三行承担）；RESOLVED 有剧照时 `is_subtitle_visible()` 为 false。

## 10.11 v2 内容清单补全（美术 v2 · 音频 v2 · 剧照 · 版权）

> 本节补齐 10.1–10.10 未列的 v2 资产清单，按磁盘实测写入。

### 10.11.1 六名角色 v2 模型（Blender 程序化，构建机生成）

- 全部 6 人同一套 pipeline：`tools/blender/make_roster_textures.py`（PIL 程序化贴图）→ `build_roster_v2.py`（Blender 建模导出 GLB）→ `render_roster_v2.py`（Cycles CPU 渲染三视图/头像/Cut-in）→ `stitch_v2.py`（拼图）。P0 诺瓦用 `make_nova_textures.py`；其余 5 人走 `make_roster_textures.py`。
- 规格：脚底 y=0、正面 +Z、高 1.46–1.50 m、单网格多材质、内嵌 7 张 PNG 贴图；运行时 `GLTFDocument` 直载，无编辑器导入依赖。

| 角色 | GLB | 三角面 | 材质 | 识别特征（v2） | 头像 / Cut-in |
|---|---|---|---|---|---|
| nova 诺瓦 · 万能助手 | `assets/heroes/nova.glb` 1.21 MB | 33,910 | 19 | 橙色长发 + 星环发带/耳麦 + 橙白青助手制服 + 悬浮数据精灵（P0 样板） | 512×512 / 1024×512 |
| mira 米拉 · 猫系语料官 | `assets/heroes/mira.glb` 1.58 MB | 46,848 | 23 | 薄荷绿双马尾（卷束）+ 大猫耳耳机 + 猫尾/猫爪徽记 + 粉绿白制服 | 512×512 / 1024×512 |
| blaze 布雷兹 · 烈焰声优 | `assets/heroes/blaze.glb` 1.46 MB | 43,258 | 23 | 红橙短发 + 火焰王冠发饰 + 红白橙金制服 + 耳麦 + 星形胸饰 | 512×512 / 1024×512 |
| luna 露娜 · 星月绘师 | `assets/heroes/luna.glb` 1.66 MB | 51,436 | 22 | 紫色长发 + 月牙额饰/星星发卡 + 星空半透明披风 + 星月法杖 | 512×512 / 1024×512 |
| volt 伏特 · 算力闪电 | `assets/heroes/volt.glb` 1.51 MB | 44,292 | 22 | 金色双马尾 + 闪电发饰/护目镜 + 电池背包 + 黄蓝科技制服 + 闪电长袜 | 512×512 / 1024×512 |
| echo 艾可 · 声波歌姬 | `assets/heroes/echo.glb` 1.58 MB | 46,972 | 23 | 绿色侧马尾 + 大耳麦/麦克风 + 音符头饰 + 声波环 + 绿白歌姬制服 | 512×512 / 1024×512 |

- 评审材料（不进公开上传）：`tools/blender/lineup_v2.png`（6 人合影 2400×962）、`reports/m2-p1/{hero}_v2_turnaround.png`（1680×760 三视图 ×5）、`reports/m2-p1/contact_sheet.png`、`reports/m2-p0/`（诺瓦 v1→v2 对比、选角台实机）、结构核对 `assets/heroes/roster_report_v2.json`、源贴图 `tools/blender/textures/{hero}/*.png`。
- 已知不足（与 P0 一致，如实记录）：发片为实体 ribbon（特写边缘偏硬）、无骨骼动画/眨眼、手为连指手套式、服装贴图是程序图案；Cut-in 为静态半身渲染（游戏内用滑入/速度线/扫色做动态演出）。
- 备选 B 方案（AI 跑酷现成 6 模型 + toon 着色器）未启用：按需求 P0/P1/P2 全做，v2 六人已全部产出并接入。

### 10.11.2 音频 v2

- **SFX 40 条**（`audio/sfx/*.wav`，48 kHz 立体声 16-bit，全部峰值 −1.5 dBFS，`logs/sfx_report_v2.json`）：v1 14 条同名重做（`shot, hit_correct, wrong, damage, reload, round_start, combo, perfect, record, ui_move, ui_confirm, game_over, shield_break, word_whoosh`，其中 shield_break/shot/wrong/damage 重做更强）+ 26 条新增：
  - 角色枪声 6 条：`shot_nova`（能量激光脉冲琶音+扫频 0.34 s）、`shot_mira`（猫爪弹射弹跳+paw pop 0.31 s）、`shot_blaze`（火焰爆燃低频 boom+噼啪 0.44 s）、`shot_luna`（星铃钟琴+闪亮 0.43 s）、`shot_volt`（电弧锯齿 zap+颤动 0.29 s）、`shot_echo`（声波 wub 调制+回声 0.44 s）
  - 命中/打击：`hitmarker`（0.16 s）、`hitmarker_crit`（0.34 s）、`hit_impact`（0.33 s）、`wrong_buzz`（0.32 s）
  - 换弹三连：`reload_out`（0.24 s）/ `reload_in`（0.24 s）/ `reload_rack`（0.28 s）
  - 连击/大招：`combo_up`（0.48 s）、`ult_ready`（0.80 s）、`ult_nova`（1.45 s 数据扫频）、`ult_mira`（1.05 s 轻快琶音）、`ult_blaze`（1.45 s boom+火焰）、`ult_luna`（1.55 s 钟琴下行+停止）、`ult_volt`（1.25 s 电流连续）、`ult_echo`（1.35 s 声波隆隆）
  - 演出/杂项：`still_pop`（0.38 s）、`unlock`（0.62 s）、`countdown_tick`（0.09 s）、`freeze_in`（0.55 s）、`freeze_out`（0.48 s）
  - 生成脚本：`tools/audio/synth_sfx_v2.py`（numpy；旧 `synth_sfx.py` 保留可重生成 v1）。
- **BGM 3 首重编**（`audio/music/*.ogg`，OGG Vorbis 44.1 kHz 立体声，`logs/bgm_report_v2.json`，`tools/audio/synth_bgm.py` 改版；全部 16–32 s、循环回绕无缝、≤1.5 MB）：
  - `bgm_title.ogg` 20.0 s / 8 层 / 480 KB（轻松：pad、bass、epiano_arp、sparkle_arp、bell_melody、drums、fx、reverb+delay）
  - `bgm_play.ogg` 29.09 s / 11 层 / 713 KB（driving：kick、snare+clap+tom_fill、hats+crash+shaker、sub_bass、rolling_bass、pad、offbeat_stabs、16th_arp、brass_lead_melody、fx_risers、reverb+delay）
  - `bgm_result.ogg` 17.78 s / 12 层 / 438 KB（暖亮：kick+clap+snare+toms、shaker+hats+crash、sub_bass、walking_bass、string_pad、epiano_comp、8th_arp、soft_lead_melody、bell_harmony、high_chimes、fx_risers、reverb+delay）
- **大招语音 6 条**（`audio/voice/{hero}/ult.wav`，48 kHz 立体声 −1.5 dBFS，`logs/voice_ult_report.json`）：nova 2.45 s、mira 2.61 s、blaze 2.69 s、luna 2.72 s、volt 2.15 s、echo 2.03 s；字幕稿见 `game_config.gd` `VOICE_LINES[hero]["ult"]` 与 `tools/audio/voice_bank.json`（两边逐字一致）。
- **角色英文台词朗读 6×36 = 216 条**（`audio/voice/quotes/{hero}/{quote_id}.wav`，48 kHz 立体声 −1.5 dBFS；`tools/audio/gen_quotes_v2.py` + `probe_quote_voices.py` + `build_quote_voice_report.py`；报告 `logs/quote_voice_voices_probe.json`、`logs/quote_voice_hero_report.json`、`logs/quote_voice_hero_finalize.json`）。每声线先试读 `star_wars_force`（"May the Force be with you."），按时长/能量/静音比/活跃比/频谱质心判定：**6 声线全部通过、无 fallback**（nova=gw_gpt、mira=gw_gemini、blaze=gw_ds、luna=gw_kimi、volt=gw_glm、echo=gw_claude）；216/216 完成、失败 0，各角色目录 36 条，最终时长 0.605–4.235 s、与通用版比值 0.501–1.717。通用兜底 36 条 `audio/voice/quotes/{quote_id}.wav` 与 v1 中文 48 条 `audio/voice/{hero}/{event}.wav` 保留不动。
  - 如实记录：`echo/terminator_back` 经 10 次 TTS 均过短/低能量，最终用同声线最佳 take 做保持音高的 ffmpeg `atempo=0.70` 处理到 0.97 s 才通过（报告注明 attempt 11 / seed 185）；其余 14 条为换 seed/指令重试后通过。全部判定基于统计数据（时长/能量/静音比/频谱质心），未经人耳试听；实际听感请在游戏内确认。

### 10.11.3 电影剧照（36 条 · 仅本地）

- `assets/stills/{quote_id}.jpg` 36/36，1280×720 JPG（q88，≤300 KB，平均 147 KB），与 `scripts/quotes_data.gd` 的 id 一一对应（31 部电影）。来源为 TMDB 剧照页 `image.tmdb.org/t/p/w1280/<hash>.jpg`（经无头浏览器读取页面再直接下载；逐片候选缩略拼图目检选最贴合台词的画面）。
- 来源与选图理由逐条记录在 `assets/stills/SOURCES.md`（37 行表：quote_id / 电影 / TMDB 页面 / 原图 URL / 一句话选择理由 / 版权声明）；总览图 `reports/m2-stills/contact_sheet.jpg`（不进公开上传）。个别台词以最贴近的经典场景替代并已注明：`star_wars_father`（维达）、`matrix_spoon`（红蓝药丸）、`lion_king_hurt`（云中木法沙）、`lotr_walk`（远征队雪中剪影）、`cinderella_makes`（仙女教母）、`sixth_sense_dead`（楼梯场景）。
- **版权**：剧照版权归原片方所有，仅本地个人游玩/学习展示使用；**不上传任何公网服务、不再分发**；`assets/stills/` 与 `reports/` 已写入 `.gitignore`，不进入版本库/上传范围。
- 游戏内用途见 10.6：命中弹出「电影时刻」（16:9 画框 + Ken Burns + 齿孔 + 电影名/年份 + 英文句答案高亮 + 中文翻译），图鉴已学会卡片与结算台词回顾显示缩略图；intro/HUD 不剧透图像。

## 11. M3 续作：AI 跑酷成品模型、六套终极演出与稳定性

### 11.1 模型与身份映射

M3 替换了六名角色的 `assets/heroes/{id}.glb`。身份沿用现有配音与 216 条角色台词，不为迁就模型重新配音；头像、选角舞台、HUD 头像、大招页和 3D 模型因此仍指向同一角色。

| 游戏角色 | AI 跑酷源角色 | 源角色名 | 保留声线 | 交付 GLB | 打包前 → 打包后 |
|---|---|---|---|---:|---:|
| nova | chatgpt | ChatGPT | `gw_gpt` | `assets/heroes/nova.glb` | 4,167,444 → 3,842,936 B |
| mira | gemini | Gemini | `gw_gemini` | `assets/heroes/mira.glb` | 4,247,660 → 3,812,296 B |
| blaze | deepseek | DeepSeek | `gw_ds` | `assets/heroes/blaze.glb` | 8,989,016 → 4,074,048 B |
| luna | kimi | Kimi | `gw_kimi` | `assets/heroes/luna.glb` | 4,527,500 → 4,101,684 B |
| volt | glm | GLM | `gw_glm` | `assets/heroes/volt.glb` | 4,121,344 → 3,758,460 B |
| echo | claude | Claude | `gw_claude` | `assets/heroes/echo.glb` | 9,130,172 → 4,173,472 B |

六个成品模型原始合计 35,183,136 B；重新打包嵌入贴图后为 **23,762,896 B（22.66 MiB）**。脚本 `tools/art/compress_m3_glb_textures.py` 只改图像 buffer：DeepSeek/Claude 的 2048² 不透明图集改为 JPEG q92（约 0.95 MB/张，glTF 标明 `image/jpeg`），其余四张 2048×1024 RGBA 图集缩为 1536×768 无损 PNG 并保留 alpha。网格、骨骼、节点、accessor 数据逐字节不变；各文件的结构化记录在 `assets/heroes/roster_report_m3.json`。模型原始正面为本地 `+Z`，舞台中保持正缩放和直立；`player_rig.gd` 以 `1.36` 倍匹配旧的 1.50 m 舞台占位高度。源 GLB 的 `COLOR_0` 是辅助数据，通用 glTF 材质会把它乘入底色并把 Echo 的橙色误染为紫色；运行时材质改为只读成品底色图集、关闭顶点色乘色与场景灯染色，保留原有描边/AO 图集与正确角色配色。M3 自测同时用世界空间朝向、上方向和相机位置检查标题/选角，保存六张实机选角截图供目检。

### 11.2 六名角色的 M3 头像与大招 CG

- `tools/art/make_m3_roster_assets.py` 从 AI 跑酷成品正面渲染重新生成 512×512 头像和 **1536×768** 大招页。正面渲染不再包含旧 v2 的程序化角色；大招页以对应角色的颜色绘制舞台背景并放入完整正面角色。
- `ui/cutins/{id}.png` 六张均为独立文件；`ui/portraits/{id}.png` 六张与 GLB 身份一致。截图 `23`–`28` 覆盖六张大招 CG，`29`–`34` 覆盖六个实机模型。标题/选角正面朝向点积分别为 **0.862 / 0.908**，竖直上方向为 **0.999**。
- 大招页中间的 1024×500 卡片与底部技能名/台词行完全分离（卡片 y=54..554，技能名 y=558..626，台词 y=646..684），不再让文字压住立绘。镜头进入、过冲、停留与淡出沿用原有时序；无图时仍回退为放大头像 + 角色色块。

### 11.3 大招音效、保护语音与触发时序

六条专属音效仍在 `audio/sfx/ult_{id}.wav`，六条语音仍在 `audio/voice/{id}/ult.wav`，全部 48 kHz 立体声 16-bit、峰值 −1.5 dBFS。

| 角色 | 专属音效 | 语音 | 语音文本 |
|---|---:|---:|---|
| nova | 1.450 s | 2.450 s | 全知检索，答案已锁定！ |
| mira | 1.050 s | 2.610 s | 猫步连闪，护盾展开喵！ |
| blaze | 1.450 s | 2.690 s | 烈焰爆裂，烧尽杂音！ |
| luna | 1.550 s | 2.715 s | 星月时停，时间慢下来吧。 |
| volt | 1.250 s | 2.145 s | 超频速射，火力全开！ |
| echo | 1.350 s | 2.030 s | 声波冲击，退后！ |

54 条常驻角色事件 WAV 在启动时一次解码，避免第一次发动大招时读取/解码磁盘造成音画错帧。`use_ult()` 同帧调用专属 SFX、保护语音和 Cut-in，并在 `ult_trigger_log` 记录音频帧、微秒时间、播放器状态与时长；selftest 逐角色断言帧号相同、启动差小于 5 ms、文件时长、播放器正在播出。大招语音优先级为 5，播放期间会拒绝普通或强制中文反馈抢占；英文原声台词启用时会保留大招语音全量播放，并将新开的台词播放器降到 −4 dB。M3 还断言 1.25 s 的 CG 关闭后语音仍继续，直到自然结束。文件缺失仍安全回退，但当前交付六套均存在。

### 11.4 操控、相机与反馈

- 鼠标 `+x → cam_yaw>0 → 射线 +x`、鼠标上移 `→ pitch>0`、±32°/±20° 限制以及相机真实 `−Z` 前向与射线一致，继续由重复断言覆盖。
- 相机平滑的极小尾差会收敛到精确目标；静止后再推进 120 帧，偏航/俯仰变化为 0，且 `camera_forward()` 与 `aim_dir()` 点积大于 0.99999。
- 开火输入缓冲 0.18 s，覆盖换弹尾段和顿帧；大招输入缓冲 0.14 s，覆盖顿帧或施放锁尾段。能量、冷却和 RESOLVED 禁发规则不变。
- 开火 FOV 冲击上限 5°，命中上限 8°并快速衰减；70 ms 顿帧、0.25×子弹时间、受击和大招输入均有独立回归。暂停时释放鼠标捕获标志，返回标题/选角同样释放。

### 11.5 热路径与资源控制

- 粒子改为常驻对象池：8 个单次 `CPUParticles3D` 爆发器、12 个冲击环、64 个字母碎片、28 个闪片；每次命中不再创建一组材质、网格和节点。
- 24 轮突发压力（爆发 + 冲击环 + 碎片）前后，粒子根下节点数保持 **156 → 156 → 156**；清场后 `fx_list=0`，爆发器停止并隐藏。连续多局回归由既有完整 bot 通关和 M3 压力段共同覆盖。
- 40 个 SFX 播放器、背景音乐播放器与 54 条角色事件音频预热；大招不再在首次触发热路径读盘。仍保留逐音效播放器复用、节点清理和资源缓存。
- 字体子集化脚本 `tools/fonts/subset_m3_noto.py` 保留 name/license 表、排版特性和 hinting，覆盖源码/README 用字、GB2312 一级汉字 3,755 字、ASCII、CJK 标点与界面符号。`NotoSansSC-Regular.otf` 8,331,336 → **1,026,672 B**，`NotoSansSC-Bold.otf` 8,543,168 → **1,038,900 B**，合计减少 14.81 MB；OFL 文本未修改，ZCOOL 与 Orbitron 回退保持不变。

### 11.6 验收结果与 Web 包体

- 逻辑自测：`SELFTEST SUMMARY: PASS=779 FAIL=0`，`SELFTEST RESULT: PASS`，无 `ERROR`、`WARNING` 或 `leaked`。
- 同步校验：6 个成品 GLB、2 个子集字体、6 张头像、6 张大招页与 34 张最终截图共 **54/54** 个二进制文件的构建端/本地 SHA-256 全部一致（清单：`reports/manifest_m3_cloud.txt`）。
- 截图：`shots_m3` 全量 **34/34 PASS**，耗时 95,045 ms；无错误、警告或泄漏。关键图：`shots/23_m3_ult_cutin_nova.png` 至 `shots/28_m3_ult_cutin_echo.png`、`shots/29_m3_model_nova.png` 至 `shots/34_m3_model_echo.png`，以及更新后的 `01_title.png`、`02_select.png`、`15_pov_ult_cutin.png`、`17_select_nova_v2.png`、`22_ult_cutin_mira.png`。
- Web 导出沿用原排除规则：本地版权剧照、六目录专属英文台词、报告与工具不进网页版。重新导出后的 `build/web/index.pck` 为 **85,945,012 B（81.96 MiB）**，SHA-256 `e56b9b96e9a63309b24fc55c24e5778c12e1cc89cf4a864d9cb9d33eb169467f`，低于 100,000,000 B 上限。
- 已知限制：AI 跑酷 GLB 只有蒙皮与静态姿态，没有骨骼动画剪辑；WordShot 沿用整节点呼吸、跳跃和倾斜，不做肢体动画。大招 CG 是成品正面渲染加角色色舞台版式，不另生成新姿态。Web 版仍不包含本地版权剧照与六目录专属英文台词，缺失时按既有规则回退。
