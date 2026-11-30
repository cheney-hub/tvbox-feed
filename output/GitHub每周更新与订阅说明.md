# GitHub 每周更新与订阅说明

## 结论

可以把本项目托管到 GitHub 仓库，用 GitHub Actions 每周自动刷新，并向 TVBox 提供稳定的 txt/config 订阅直链。仓库 `cheney-hub/tvbox-feed` 为 public，`raw.githubusercontent.com` 订阅直链可直接被 TVBox 读取。

> **数据来源与法律风险**：所有配置与地址均由 AI 搜索、抓取、解析和整理得来，仅供技术研究；订阅者与调用者须自行确认当地法规与内容授权，因使用产生的法律责任与后果自负，与本项目作者无关。完整声明见 `README.md` 顶部。

本地已准备好：

- `.github/workflows/weekly_update.yml`：定时轻量刷新 + 手动全流程实测
- `.gitignore`：排除数 GB 的探针缓存和每次运行生成的临时文件
- 脚本参数化：`export_clean.ps1`、`export_global.ps1`、`refresh_derived.ps1` 可注入真实订阅直链

## 1. 新建并推送仓库

仓库名：`tvbox-feed`（公开仓库，便于 TVBox 直接 raw 访问）。在本目录执行：

```powershell
git init
git add -A
git commit -m "Initial TVBox subscription data"
git branch -M main
git remote add origin https://github.com/cheney-hub/tvbox-feed.git
git push -u origin main
```

推送前建议检查没有超大文件：

```powershell
Get-ChildItem -Recurse -File | Where-Object { $_.Length -gt 100MB } | Select-Object FullName, Length
```

> GitHub 单文件上限 100 MB。探针缓存已在 `.gitignore` 中排除；如仍有超大文件，请删除后再提交。

## 2. 订阅地址

仓库固定为 `cheney-hub/tvbox-feed`（public），分支按 `main` 假设。推荐用 global 版订阅：

| 用途 | 订阅直链 |
|---|---|
| **推荐：TVBox 配置（点播 + 全球直播指针）** | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_global_byline.json` |
| **推荐：全球直播 txt（换行版）** | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byline.txt` |
| 全球直播 txt（同名合并版 `#`） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byname.txt` |
| 全球直播 txt（逐条版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global.txt` |
| 全网合并配置（直播地址直接展开） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_global.json` |
| 仅直播全球版配置 | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_live_global.json` |
| 精简 clean 配置（点播 + clean 直播指针） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_clean_byline.json` |
| 精简 clean 直播 txt（换行版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byline.txt` |
| clean 直播 txt（同名合并版 `#`） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byname.txt` |
| clean 直播 txt（逐条版） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean.txt` |
| clean 完整配置（直播地址直接展开） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_clean.json` |
| 仅直播 clean 版配置 | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_live_clean.json` |
| 原实测集配置（未剔除非电视台流） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_verified.json` |
| 原实测集指针配置 | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/tvbox_config_verified_byline.json` |
| 港澳台源 m3u（带 tvg-id） | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_hmt.m3u` |
| 全球实测可用流 m3u | `https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/global_tv_verified.m3u` |

TVBox 里导入第一个 JSON 即可：`sites` 保留点播，`lives` 只有一条指针，指向第二个全球直播 txt。txt 已按 `组名,#genre#` 分组（中文源按央视/卫视/港澳台/中文其他/国际，全球流按国家/地区），全部无密码；`中文其他` 含大量非电视台的中文视频。每个分组在组名前加媒体类型前缀 `[HLS media]` / `[FLV]` / `[HLS master]` / `[MPEG-TS]` / `[空响应]` / `[其他二进制]` / `[DASH]` / `[其他]`，类型显示在菜单最前面，便于按容器类型筛选查看。FongMi/TV 系可按组筛选并把同名频道的多行合并为多条线路，失败自动切换。

`raw.githubusercontent.com` 有 CDN 缓存，Actions 推送后可能过几分钟才生效。若设备端长期命中旧内容，可在订阅 URL 末尾加随机参数（部分客户端支持）或改用 GitHub Pages 自定义域名。

## 3. 自动更新策略

workflow 在每周一 03:00 UTC（北京时间 11:00）运行，流程为：

1. 在线重新拉取 iptv-org 326 个国家/地区的 `streams/*.m3u`
2. 与已实测集合比对，生成新增候选
3. 轻量模式只探测最多 1000 条新地址；全流程模式探测全部新增并复检未解析 HLS 变体
4. 重建 `clean` / `global` 配置、三种 txt 版直播列表并校验
5. 把生成的 JSON、txt、报告和必要中间结果提交回仓库
6. 自动把 clean / global 指针配置里的 `https://YOUR_HOST/...` 替换为真实 raw 直链

手动触发全流程实测：

1. 打开仓库 `Actions` 页
2. 选择 `Weekly TVBox subscription update`
3. 点击 `Run workflow`
4. `mode` 选 `full`

`full` 会重新解析、合并、展开列表入口，并逐流探测原直播集和全球新增集，耗时可能几十分钟到数小时；定时任务只用轻量模式，避免超过免费额度。

## 4. 权限与注意事项

- workflow 已声明 `permissions: contents: write`，用于自动提交结果。若仓库开启分支保护，需要允许 Actions 机器人推送，或改为新建分支 + PR。
- 仓库为 public，raw 直链无需鉴权，TVBox 可直接读取订阅。
- `github.ref_name` 会作为 raw URL 中的分支名；若你把默认分支改回 `master`，订阅地址也会自动变成 `/master/...`，无需手改脚本。
- 定时任务使用 UTC；GitHub 偶尔会因平台负载延迟或跳过 cron，属正常现象。
- 所有直播地址仍是抓取时刻快照；HLS 只验证到首个分片字节，未做完整解码。

## 5. 本地手动等价命令

轻量刷新（与定时模式一致）：

```powershell
powershell -File scripts/pipeline/collect_global.ps1
powershell -File scripts/pipeline/prepare_global_input.ps1
powershell -File scripts/pipeline/verify_new_global.ps1
powershell -File scripts/pipeline/refresh_derived.ps1 `
  -CleanUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byline.txt" `
  -GlobalUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byline.txt"
```

全流程实测（与 `mode=full` 一致）：

```powershell
powershell -File scripts/pipeline/parse_all_live.ps1
powershell -File scripts/pipeline/merge.ps1
powershell -File scripts/pipeline/resolve_live_final.ps1
powershell -File scripts/pipeline/check_live_streams.ps1
powershell -File scripts/pipeline/recheck_timeouts.ps1
powershell -File scripts/pipeline/collect_global.ps1
powershell -File scripts/pipeline/prepare_global_input.ps1
powershell -File scripts/pipeline/verify_new_global.ps1 -MaxNew 0 -CheckTsv 'sources\global_stream_check.tsv' -ProbeDir 'sources\global_probe' -RecheckPending
powershell -File scripts/pipeline/refresh_derived.ps1 `
  -CleanUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byline.txt" `
  -GlobalUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_all_verified_global_byline.txt"
```

如果只想把当前 clean 产物推到某个仓库，可用：

```powershell
powershell -File scripts/pipeline/publish_clean.ps1 `
  -RepoUrl "cheney-hub/tvbox-feed" `
  -Token "<github-token>" `
  -Branch main `
  -SubscribeUrl "https://raw.githubusercontent.com/cheney-hub/tvbox-feed/main/output/live_clean_byline.txt"
```
