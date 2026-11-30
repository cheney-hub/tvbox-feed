# TVBox 订阅整合项目

> **免责声明 / Disclaimer**
>
> - 本项目所有配置、地址与数据均由 **AI 搜索、抓取、解析和整理**得来，**仅供技术研究与学习使用**；本项目不托管、不提供、不传播任何影视或直播内容，也不是直播/点播服务。
> - 所有地址均指向第三方公开来源，其可用性、内容合法性与地域限制由源站决定，本项目不作任何保证。
> - **订阅者、调用者及使用者应自行确认当地法律法规与内容授权情况。因使用本项目数据产生的任何法律责任、版权纠纷、损失或后果，均由订阅者和调用者自行承担，与本项目作者、维护者及贡献者无关。**
> - 如需稳定、合规的收看体验，请通过官方授权渠道获取内容。

把公开收集到的 TVBox 点播配置与直播列表解析、去重、展开到最终媒体地址，并实测校验后产出可直接使用的配置与 txt。

## 推荐使用

| 场景 | 文件 |
|---|---|
| 完整配置（点播 3534 + 实测可用直播 8100） | `output/tvbox_config_verified.json` |
| 仅直播 | `output/tvbox_live_verified.json` |
| 直播 txt（`#` 多线路，兼容性最好） | `output/live_verified_byname.txt` |
| 直播 txt（同名频道换行，FongMi/TV 系可合并为多条线路） | `output/live_verified_byline.txt` |
| 指向换行版 txt 的指针配置 | `output/tvbox_config_verified_byline.json` |
| 港澳台源（带 tvg-id，可配 EPG） | `output/live_hmt.m3u` |
| 全球直播流（iptv-org 326 国，带 tvg-id/group-title） | `output/global_tv.m3u` |
| 全球实测可用直播流（带元数据） | `output/global_tv_verified.m3u` |
| 原实测集 + 全球实测集合并配置 | `output/tvbox_config_global.json` |
| 精简配置（剔除明显非电视台流） | `output/tvbox_config_clean.json` |
| **推荐订阅配置**（点播 + 全球直播 txt 指针） | `output/tvbox_config_global_byline.json` |
| **推荐订阅 txt**（全球直播换行版） | `output/live_all_verified_global_byline.txt` |
| 电视台源判别结果 | `output/tv_station_candidates.txt` / `.json` |
| 非电视台直播流归档（含成人点播，保留在默认配置） | `output/non_tv_live_streams.txt` / `.json` |

`output/legacy/` 存放全量未校验版本和旧指针配置，仅作对照。

## GitHub 每周更新与订阅

已配置 `.github/workflows/weekly_update.yml`：每周一 03:00 UTC 自动轻量刷新（重拉 iptv-org + 探测最多 1000 条新增流），也可在 Actions 里手动选 `mode=full` 做全流程实测。Workflow 会把 clean/global 指针配置里的 `https://YOUR_HOST/...` 自动替换为当前仓库的 raw 直链，并提交生成的 JSON/txt。

### 订阅直链（可直接复制到 TVBox）

仓库：`cheney-hub/tvbox-feed`（public），分支 `main`。推荐只导入第一个 JSON，其 `lives` 已指向下面的全球直播换行版 txt。

| 用途 | 订阅地址 |
|---|---|
| **推荐：完整配置**（点播 + 全球直播指针） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_global_byline.json` |
| **推荐：全球直播 txt**（换行版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byline.txt` |
| 全球直播 txt（同名合并版 `#`） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byname.txt` |
| 全球直播 txt（逐条版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global.txt` |
| 全网合并配置（直播地址直接展开） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_global.json` |
| 仅直播全球配置 | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_live_global.json` |
| 精简 clean 配置（点播 + clean 直播指针） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_clean_byline.json` |
| 精简 clean 直播 txt（换行版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byline.txt` |
| clean 直播 txt（同名合并版 `#`） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byname.txt` |
| clean 直播 txt（逐条版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean.txt` |
| clean 完整配置（直播地址直接展开） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_clean.json` |
| 仅直播 clean 配置 | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_live_clean.json` |
| 原实测集配置（未剔除非电视台流） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_verified.json` |
| 原实测集指针配置 | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_verified_byline.json` |

所有直播 txt 均按 `组名,#genre#` 标记分组：中文源按 `央视 / 卫视 / 港澳台 / 中文其他 / 国际` 归类（`中文其他` 含大量非电视台的中文视频），全球流按国家/地区归类（常见国家用中文名，其余用国家代码），全部分组无密码。每个分组在组名前加类型前缀，细分为 `[直播]组名`、`[文件]组名`、`[未分类]组名`（类型显示在菜单最前面）：`[直播]` 是经两次抓取确认分片持续滑动的真串流；`[文件]` 是可拖放进度的文件回放（如分片 URL 带 `range=` 或清单静止不变）；`[未分类]` 是探测无结果或清单静止但无 `ENDLIST`、无法确认的流。分类规则见 `scripts/pipeline/classify_live_type.ps1`，分组规则见 `scripts/pipeline/live_groups.ps1`。

`raw.githubusercontent.com` 有 CDN 缓存，Actions 推送后可能几分钟才生效；完整说明、自动更新策略与本地等价命令见 `output/GitHub每周更新与订阅说明.md`。

## 目录

```
.github/workflows/  GitHub Actions 定时刷新与手动全流程实测
scripts/pipeline/   正式流程脚本（抓取解析 → 合并 → 校验 → 导出）
scripts/research/   一次性搜索/探查脚本
config/             非电视台流识别规则（non_tv_patterns.tsv）
sources/            抓取的原始文件、解析中间结果、研究归档
sources/_research_archive/  一次性搜索/探针残留（不参与日常流程）
output/             最终产物 + 说明文档
output/legacy/      历史版本
```

## 常用命令

在项目根目录（仓库根目录）下执行；脚本会从 `$PSScriptRoot` 推导路径，不依赖固定本地盘符：

```powershell
# 1. 解析 → 合并 → 校验
powershell -File scripts/pipeline/parse_all_live.ps1
powershell -File scripts/pipeline/merge.ps1
powershell -File scripts/pipeline/validate.ps1

# 2. 展开列表入口到最终媒体地址，逐流校验
powershell -File scripts/pipeline/resolve_live_final.ps1
powershell -File scripts/pipeline/check_live_streams.ps1
powershell -File scripts/pipeline/recheck_timeouts.ps1

# 3. 导出实测可用版
powershell -File scripts/pipeline/export_verified.ps1

# 4. 导出换行版及指针配置（托管后替换真实直链）
powershell -File scripts/pipeline/export_verified_byline.ps1 -Url "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_verified_byline.txt"

# 5. 港澳台源增量
powershell -File scripts/pipeline/collect_hmt.ps1

# 6. 全球直播流增量（iptv-org 326 国）
powershell -File scripts/pipeline/collect_global.ps1
powershell -File scripts/pipeline/prepare_global_input.ps1
powershell -File scripts/pipeline/check_live_streams.ps1 `
  -InputJson "sources\global_new_final.json" `
  -VerifiedJson "sources\global_verified.json" `
  -CheckTsv "sources\global_stream_check.tsv" `
  -ReportFile "reports\verify_global_result.txt" `
  -ProbeDir "sources\global_probe"
powershell -File scripts/pipeline/recheck_global_pending.ps1
powershell -File scripts/pipeline/export_global.ps1
powershell -File scripts/pipeline/validate_global.ps1

# 7. 非电视台流清理（候选剔除 + 归档 + 精简配置）
powershell -File scripts/pipeline/filter_non_tv.ps1
powershell -File scripts/pipeline/export_clean.ps1

# 8. 改完 config/non_tv_patterns.tsv 后，一键重建所有派生结果
powershell -File scripts/pipeline/refresh_derived.ps1 `
  -CleanUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byline.txt" `
  -GlobalUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byline.txt"

# 9. GitHub 轻量刷新 / 全流程实测的本地等价命令见
#    output/GitHub每周更新与订阅说明.md
```

详细流程与字段规则见 `output/说明与订阅源清单.md`，播放机制与校验边界见 `output/TVBox直播播放机制与校验说明.md`，港澳台源与电视台判别见 `output/港澳台直播源获取与电视台源判别.md`，全球直播流见 `output/全球直播源获取与实测说明.md`，非电视台地址清理见 `output/非电视台地址清理说明.md` 与 `output/non_tv_live_streams.txt`。

## 现状

- 点播 3534（按 `type+api+ext` 去重），直播全量 14741（按 `url` 去重），重复 site key 0
- 列表入口 1332 → 展开后 21647 个唯一媒体地址 → 实测可用 8100（6971 个频道）
- 港澳台源 1519 条，其中 1126 条尚未进入实测可用集
- 全球直播流（iptv-org 326 国）19,422 条唯一地址，实测可用 2,427 条（含变体复检救回 91），覆盖 154 个国家/地区，2,099 条带 `tvg-id`
- 8,100 条实测直播里有 6,400 条不是电视台（UGC 房间、点播/成人短片、测试视频等），已从电视台候选剔除；候选 JSON 剩 1,700 条，疑似电视台 txt 639 条
- 默认配置仍保留这 6,400 条；另提供精简配置 `tvbox_config_clean.json`（点播 3,534 + 直播 4,127）。归档明细见 `output/non_tv_live_streams.txt`
- 合并配置 `tvbox_config_global.json`：点播 3534 + 实测直播 10,527（9,085 个频道）
- clean/global 指针配置现已写入真实 raw 直链；仓库为 public，TVBox 可直接导入订阅

直播可用性是抓取时刻的快照，加密 HLS 只要能取到分片字节即算通过，未做完整解码验证。使用公开源请注意版权与当地法规。
