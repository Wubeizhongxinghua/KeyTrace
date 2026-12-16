# Classical piano · 古典钢琴示例

Copy the entire [Classical](Classical/) folder to a writable location, then open `练习数据.keytrace` in KeyTrace. Keep the sibling `录音` folder with it. Select a take in Library to see the notes, velocities, pedals and tempo. For Winter Wind and the prelude, switch between MIDI playback and the rendered audio.

将 [Classical](Classical/) 整个文件夹复制到可写位置，用琴迹打开其中的 `练习数据.keytrace`。请保留同级的 `录音` 文件夹。在录音库选择曲目，查看音符、逐音力度、踏板和速度。《冬风》和巴赫前奏曲可以切换 MIDI 与合成音频对照听。

| MIDI | Composer · 作曲 | Arrangement · 演示改编 | Duration · 时长 |
|---|---|---|---|
| [Winter Wind · 冬风练习曲](Classical/录音/C0250011-0007-4000-8000-000000000007.mid) · [AAC](Classical/录音/C0250011-0007-4000-8000-000000000007.m4a) | Chopin · 肖邦 | Op. 25 No. 11, Lento introduction, sextuplets and a new cadence · 慢引子、快板六连音与改编收尾 | 0:49 |
| [Prelude in C · C 大调前奏曲](Classical/录音/BACA0846-0001-4000-8000-000000000001.mid) · [AAC](Classical/录音/BACA0846-0001-4000-8000-000000000001.m4a) | J. S. Bach · 巴赫 | BWV 846, opening with a short cadence · 开头琶音与缩编终止式 | 0:48 |
| [Moonlight Sonata III · 月光奏鸣曲第三乐章](Classical/录音/BEED0027-0005-4000-8000-000000000005.mid) | Beethoven · 贝多芬 | Op. 27 No. 2, ascending figures and accented chords · 开头的急速上行与重音和弦 | 0:23 |
| [Waterfall Étude · 瀑布练习曲](Classical/录音/C0010010-0006-4000-8000-000000000006.mid) | Chopin · 肖邦 | Op. 10 No. 1, wide arpeggios with condensed harmony · 大跨度琶音与缩编和声 | 0:28 |
| [Für Elise · 致爱丽丝](Classical/录音/BEED0059-0002-4000-8000-000000000002.mid) | Beethoven · 贝多芬 | WoO 59, opening theme and return · 主部主题与再现 | 0:40 |
| [Minuet in G · G 大调小步舞曲](Classical/录音/AE7C0114-0003-4000-8000-000000000003.mid) | Christian Petzold · 裴措尔德 | BWV Anh. 114, first strain with a new bass part · 第一段，重新编配低音 | 0:27 |
| [Twinkle, Twinkle, Little Star · 小星星](Classical/录音/ABCD0012-0004-4000-8000-000000000004.mid) | Traditional French melody · 法国传统旋律 | Theme with broken chords · 主题与分解和弦伴奏 | 0:33 |

These short adaptations of public-domain music were programmed by hand in [SampleMusic.swift](../Tools/SampleMusic.swift). Both hands, tempo changes, dynamics and pedal movements are scripted. Stereo AAC for Winter Wind and the prelude was synthesized offline with KeyTrace’s [Bounce](../Sources/Bounce.swift) and the macOS piano sound. Each track includes a 1.5-second release. All practice history is synthetic. No personal performances, microphone captures or third-party MIDI files are included.

七首选段均取材于公版音乐，双手声部、变速、力度与踏板均在 [SampleMusic.swift](../Tools/SampleMusic.swift) 中手工编写。《冬风》和前奏曲的立体声 AAC 由琴迹的 [Bounce](../Sources/Bounce.swift) 调用 macOS 钢琴音源离线合成，时长包含 1.5 秒尾音。练习历史全部为模拟数据，未使用个人演奏、麦克风录音或第三方 MIDI。

[Winter Wind score reference · 《冬风》核谱参考](https://www.chopin-piano.jp/free-sheetmusic/data/et25_11.pdf) · pp. 1–2. The written tempo map preserves six notes per beat in the Allegro. The subdivision selector stays on Auto. 快板每拍六音，速度变化直接写入速度轨，分拍选择保留为自动。

## Verification and generation · 验证与生成

Run these commands from the project root on macOS. Verification works on a temporary copy. Generation creates a new folder with 365 days of simulated activity and rest, ending on the day you run it. Existing folders are preserved.

在 macOS 上进入项目根目录运行下列命令。验证过程只操作临时副本。生成命令会新建文件夹，模拟截至运行当日的 365 天练习与休息，保留已有目录。

```sh
./sample.sh --verify
./sample.sh --output "$HOME/Music/KeyTrace-Classical"
```
