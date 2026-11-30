# TVBox 直播播放机制与可用性校验说明

## 1. 机制依据（源码核对）

核对仓库：`FongMi/TV`（分支 `fongmi`，10,858 stars，2026-11-29 仍活跃）。源码已存档于 `sources/github_research/`。

### 1.1 直播配置加载 `api/config/LiveConfig.java`
- 顶层是 JSON 对象时：有 `msg` 直接报错；有 `urls` 视为“仓库/depot”，取第一个子配置递归加载；否则解析 `lives` 数组，并加载全局 `headers` / `proxy` / `rules` / `hosts` / `ads` / `spider`。
- 顶层不是 JSON 对象时：把整个 URL 当成一条直播列表（`Live(url, name)`），走文本解析。
- `ensureLoaded()` → `LiveApi.parse(home)` → `LiveParser.start()`。

### 1.2 列表解析 `api/parser/LiveParser.java`
- 判定规则：某行含 `#EXTM3U` 且不含 `#genre#` → m3u；否则按 txt 解析。
- **txt**：按第一个 `,` 切成「频道名 / 地址段」；`#genre#` 行开始新分组；地址段按 `#` 拆成多条线路；地址后 `|...` 内可带 `header=`、`ua=`、`referer=`、`origin=`、`parse=` 等参数；`ua` / `referer` / `header` 等独立行对后续频道生效。
- **m3u**：`#EXTINF:,频道名` 取名称，`#EXTVLCOPT:http-user-agent=`、`#KODIPROP:*` 取 UA/DRM；非 `#` 且含 `://` 的行是地址，同样支持 `|` 附加参数。
- **JSON**：数组元素中的 `lives` / `channels` 等可继续展开。
- 频道名重复时合并到同一个 `Channel`，地址追加为多条线路。

### 1.3 频道与线路 `bean/Channel.java`
- 同一频道的多个地址用 `$` 附加线路标签；`getCurrent()` 取 `split("\\$")[0]` 作为真实播放地址。
- `switchLine()` 在播放出错时切换线路；`LivePlaybackController.fallbackAfterError()` 在 `channel.isLast()` 为假时自动切下一条线路。

### 1.4 最终播放 `api/LiveApi.java` → `player/extractor/Source.java` → `player/exo/*`
- `http/https` 地址没有内置 extractor，直接交给播放器（ExoPlayer / IJK / MPV）。
- 请求头由 `MediaItem.RequestMetadata.extras` 注入：`User-Agent` / `Referer` / `Origin` / `Cookie`，经 `OkHttpDataSource` 发出。
- `ContentTypeResolvingMediaSource` 先读取首字节探测内容类型，再决定 HLS / DASH / 渐进式（TS、FLV、MP4）解析。

## 2. 本次处理流程

1. **展开到最终媒体地址**（`scripts/pipeline/resolve_live_final.ps1`）
   - 从 `output/tvbox_live.json` 读取全部 `lives`。
   - 按 TVBox 的列表判定规则识别 `.txt` / `.m3u` / `.json` / `.php?id=` / `/api/` 等入口，用 `curl` 并行抓取正文（跟随跳转、忽略过期证书、重试）。
   - 按 UTF-8 / GB18030 解码，按 `#genre#` / `#EXTINF` / `#`（多线路）/ `|`（请求头）解析；返回二进制 TS/FLV/MP4 的入口按其自身保留。
   - 全局按 URL 去重 → `sources/live_final.json`（含 `ua` 字段）。

2. **按播放机制校验视频流**（`scripts/pipeline/check_live_streams.ps1`）
   - 阶段 1：对每个最终 URL 发 `Range: 0-16383` 请求，记录 HTTP 状态码与响应头。
   - 内容判定：TS 同步字节 `0x47`、FLV 头、MP4 `ftyp` → 可用；`#EXTM3U` → 进入 HLS 二次校验；HTML / JSON 错误体 / 空响应 / 非 2xx → 不可用。
   - 阶段 2（HLS）：从 manifest 取首个媒体分片 URL，实际请求分片并检查是否返回真实媒体字节（TS/MP4/足够长的数据）。
   - 阶段 3（多级播放列表）：若首个地址是 `#EXT-X-STREAM-INF` 变体，再取变体清单的首个分片校验。

3. **超时复检**（`scripts/pipeline/recheck_timeouts.ps1`）：首轮 80 并发下超时 6188 条，改用 25 并发、18 秒超时复检，救回 588 条，其余 5600 条判为不可达。
4. **输出**：`sources/live_verified.json`（7512 条初筛通过）、`sources/stream_check.tsv`（逐条状态）、`verify_result.txt`（汇总报告）、`sources/recheck_recovered.tsv`（复检救回）。

## 2.1 实测结果

| 项目 | 数量 |
|---|---:|
| 原始 `lives` | 14741 |
| 列表入口 | 1332 |
| 抓取到正文的入口 | 975 |
| 返回二进制流、按自身保留的入口 | 41 |
| 从列表新展开频道 | 8199 |
| 最终唯一媒体地址 | 21647 |
| 首轮可用（HLS 分片 4233 + 变体 322 + 二进制 2903 + 其他 54） | 7512 |
| 复检救回 | 588 |
| **最终可用** | **8100**（6971 个同名频道） |

主要失败原因：超时 5600、HLS 分片 404 1705、HTTP 404 1297、HTTP 403 996、空响应 775、短响应 936、HLS 分片空 700 等。

最终产物（在 `output/`）：

- `tvbox_config_verified.json` — 3534 点播 + 8100 实测可用直播，全局字段完整保留
- `tvbox_live_verified.json` — 仅 8100 实测可用直播
- `live_verified.txt` / `live_verified_byname.txt` — 逐条版与 `#` 同名合并版
- `live_verified_byline.txt` — **换行版**：同名频道写成多行（每行一个地址），按 `央视 / 卫视 / 港澳台 / 中文其他 / 国际` 分组（`中文其他` 含大量其他中文视频），每组在组名前加类型前缀 `[直播]` / `[文件]` / `[未分类]`（类型在菜单最前面），用 `组名,#genre#` 标记组边界，无密码；`Group.find()` 会把同名行合并为一条频道的多条线路。
- `sources/live_type.json` — 直播/文件分类结果：`stream` 为两次抓取确认分片滑动的真串流，`file` 为清单静止或分片带 `range=` 的可拖放文件回放，`unknown` 为探测无结果，或清单静止但无 `ENDLIST`、无法确认是否直播。由 `scripts/pipeline/classify_live_type.ps1` 生成，每周 Actions 自动刷新。
- `tvbox_config_verified_byline.json` / `tvbox_live_verified_byline.json` — 指向换行版 txt 的指针配置（URL 默认 `https://YOUR_HOST/live_verified_byline.txt`），用 `scripts/pipeline/export_verified_byline.ps1 -Url <真实地址>` 替换。

换行版兼容性提示：FongMi/TV 及派生版可行；部分旧版 TVBox 客户端不做同名合并，会把每行显示成独立频道，此时请改用 `#` 版。

本机未安装 ffmpeg，因此采用 curl 首字节探测 + HLS 分片实抓，等价于播放器的内容探测阶段；未做完整解码验证。

## 3. 判定边界
- 校验模拟的是“播放器首次打开时能否取到媒体字节”，不等于 7×24 持续可用；直播流可能随时中断。
- 需要特殊鉴权（Cookie/token/DRM）或 `rtmp(s)` 的地址无法用普通 HTTP 探测，单独标记。
- `#EXT-X-KEY` 加密 HLS 的分片为密文，只要能取到足够字节即视为可获取。
- 该结果是某一时刻的快照，建议定期重跑。
