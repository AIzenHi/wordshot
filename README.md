# WORD SHOT（台词射击）— 英语电影台词填空 · 第一人称 3D 射击靶场

> Godot 4.8（Forward+）· 1280×720 · 全程序化场景/UI/粒子 · 脚本在 `scripts/*.gd`，`main.tscn` 仅根节点。
> GLB、头像、WAV/OGG、TTF 全部运行时加载（`GLTFDocument.append_from_file` + `AudioStreamWAV.load_from_file` / `AudioStreamOggVorbis.load_from_file`），不需要编辑器导入。
> 制作方法：`--selftest` headless 逻辑自测 + `--shots` SwiftShader Vulkan 截图驱动；重活（Blender 建模/渲染、TTS 配音、numpy 合成音频、Godot 运行）可在构建机上完成（可选）。

> **运行环境**：Godot **4.8-stable**（标准版，Windows）。克隆仓库后 `.godot/` 编辑器缓存不会随仓库分发，首次打开会自动重新导入；Godot 运行时本体不入库（见 `.gitignore`），请自备 `Godot_v4.8-stable_win64.exe`。
> **音频说明**：`audio/voice/` 的人声为游戏用合成配音，仅供本机个人游玩，请勿单独对外分发或商用。
> **License**：MIT（见 `LICENSE`）；字体为 OFL（见 `fonts/OFL-*.txt`）。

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
