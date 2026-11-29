# 脚本索引

脚本从 `$PSScriptRoot` 推导项目根目录，Windows 本地与 GitHub Actions（`windows-latest`）均可运行。含中文的脚本带 UTF-8 BOM（PowerShell 5 必需）。

## pipeline（正式流程）

| 顺序 | 脚本 | 作用 |
|---:|---|---|
| 1 | `parse_all_live.ps1` | 扫描 `sources` 下所有 txt/m3u，解析为 `sources/live_all_parsed.json`、`live_group_map.json` |
| 2 | `merge.ps1` | 点播按 `type+api+ext`、直播按 `url` 去重，生成三份配置 |
| 3 | `validate.ps1` | 校验配置合法性与重复 key |
| 4 | `export_live_txt.ps1` | 全量直播逐条版 txt → `output/legacy/live_all.txt` |
| 5 | `merge_live_byname.ps1` | `#` 同名合并版 → `output/legacy/live_all_byname.txt` |
| 6 | `make_live_pointer.ps1` | 生成指向 txt 的指针配置 → `output/legacy/` |
| 7 | `resolve_live_final.ps1` | 把 1332 个列表入口展开成最终媒体地址 → `sources/live_final.json` |
| 8 | `check_live_streams.ps1` | 按 TVBox 播放机制逐流首包探测 + HLS 分片实抓 → `live_verified.json` / `stream_check.tsv` |
| 9 | `recheck_timeouts.ps1` | 25 并发复检超时项，救回 588 条 |
| 10 | `export_verified.ps1` | 导出实测可用版配置与 txt |
| 11 | `export_verified_byline.ps1` | 导出换行版 txt 与指针配置，`-Url` 指定托管直链 |
| 12 | `collect_hmt.ps1` | 抓取解析 8 个港澳台源 → `sources/hmt_channels.json`、`output/live_hmt.m3u` |
| 13 | `classify_tv_station.ps1` | 解析 TS SDT + 台名库/域名打分，判别电视台直播源 |
| 14 | `rescore_tv_station.ps1` | 用已保存的 SDT 结果即时重打分，不重复扫描探针 |
| 15 | `stats.ps1` | 输出统计报告 |
| 16 | `collect_global.ps1` | 抓取 iptv-org 326 国 m3u → `sources/global_channels.json`、`output/global_tv.m3u` |
| 17 | `prepare_global_input.ps1` | 剔除已实测地址与方括号模板 URL → `sources/global_new_final.json` |
| 18 | `check_live_streams.ps1 -InputJson ... -VerifiedJson ... -CheckTsv ... -ReportFile ... -ProbeDir ...` | 复用流校验逻辑校验全球新源，不覆盖原 8100 结果 |
| 19 | `recheck_global_pending.ps1` | 低并发复检未解析的 HLS 变体，救回额外可用流 |
| 20 | `export_global.ps1` | 合并原实测集与全球实测集，导出全球/合并产物；`-Url` 指定指针直链 |
| 21 | `validate_global.ps1` | 校验全球/合并配置字段、重复 key 与直播 URL 合法性 |
| 22 | `filter_non_tv.ps1` | 从电视台候选中剔除 12 类非电视台流（6,400 条），另存归档清单 |
| 23 | `export_clean.ps1` | 导出剔除明显非电视台流后的精简配置与 txt；`-Url` 指定订阅直链 |
| 24 | `refresh_derived.ps1` | 改规则后一键重建所有派生结果（无需重新联网抓取）；支持 `-CleanUrl` / `-GlobalUrl` 注入订阅直链 |
| 25 | `verify_new_global.ps1` | 轻量探测最多 1000 条新增全球流并合并；`-MaxNew 0 -RecheckPending` 用于全流程实测 |
| 26 | `publish_clean.ps1` | 可选：把 clean 产物提交到指定 GitHub 仓库并生成 raw 订阅直链 |

`.github/workflows/weekly_update.yml` 用脚本 16→17→25→24 做定时轻量刷新；手动 `mode=full` 再增加脚本 6→7→8→9 和 25 的全量参数。

规则文件 `config/non_tv_patterns.tsv` 用 `原因<TAB>正则` 定义非电视台流；`filter_non_tv.ps1` 与 `export_clean.ps1` 共用它。

注意：`check_live_streams.ps1` 会在 `sources/stream_probe/` 生成大量临时文件（可达 8 GB）。导出与重打分完成后该目录可删除；`rescore_tv_station.ps1` 只依赖已保存的 JSON。

## research（一次性探查）

`discover_search.ps1`、`fetch_search.ps1`、`fetch_repos.ps1`、`explore.ps1`、`inspect.ps1`、`inspect2.ps1`、`parse_live.ps1`。仅用于复现搜索过程，日常维护不需要运行。

## 编码与路径坑

- curl 配置里的 `output` 必须用正斜杠：`C:/NAS/.../file.bin`；反斜杠会被 curl 当转义，导致文件生成到错误位置。
- PowerShell 5 读取无 BOM 的 UTF-8 中文 `.ps1` 会乱码，脚本必须带 `EF BB BF` BOM。
- `$pid`、`$host` 是 PowerShell 只读自动变量，脚本里改用 `$tsPid`、`$urlHost`。
- 大数组写 JSON 用 `[System.IO.File]::WriteAllText(path, ($arr | ConvertTo-Json))`，避免管道 `Set-Content` 的序列化歧义。
- PowerShell 5 的 `ConvertFrom-Json` 对顶层数组要先赋值再包 `@()`；直接 `@(管道 | ConvertFrom-Json)` 会压成单个对象、字段被空格拼接。
- curl 配置末尾不能留空 `next`，否则报 `(2) no URL specified`；批量条目之间才写 `next`。
- URL 含 `[...]` 占位符会让 curl 把方括号当 glob 范围，解析配置时报 `(3) bad range` 并中止整批；这类模板地址应直接剔除。校验脚本已加 `-g`，但仍需过滤方括号。
