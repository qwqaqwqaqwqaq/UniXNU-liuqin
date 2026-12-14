# UniXNU-liuqin（小米平板 6 Pro · 12+256 GB & HyperOS 3/4 适配版）

**简体中文** · 小米平板 6 Pro（代号 `liuqin`，高通 SM8475 / 骁龙 8+ Gen1，**12 GB RAM / 256 GB UFS**，CSOT 2.8K 屏）运行原生 **iPadOS 18.7.10（`22H374` / Darwin 24）** 的设备适配仓库。

> [!CAUTION]
> **刷机风险提示（操作前必读）**
> 1. **清空全部数据**：刷写 `userdata` 分区会**彻底清空平板上所有 Android/HyperOS 数据与内置存储**，操作前务必将重要数据完整备份至电脑或云端。
> 2. **硬件变砖与无法开机风险**：固化刷写 `boot_a` 前，**必须先通过纯内存 `fastboot boot` 实机验证可稳定进入桌面**，并**提前备份原厂 `boot_a` 分区**。严禁在非原厂状态下回锁 Bootloader（回锁必变砖）。
> 3. **SKU 与屏幕版本严格区分**：本分支默认适配 **12 GB + 256 GB** 且 **华星光电（CSOT `m81_42_02_0b`）屏幕** 版本。8+128 GB / 12+512 GB 机型不可直接混刷本分支的 `userdata` 与内存表；天马屏（Tianma `m81_36_02_0a`）需将 `board.toml` 中 `liuqin_touch_fw=1` 改为 `2` 后重编。
> 4. **恢复手段**：请保留独立的第三方 Recovery（TWRP / OrangeFox，位于 `recovery_a` 分区，刷写 `boot_a` 不会覆盖它），以便随时通过 **音量上 + 电源** 进入 Recovery 或 **音量下 + 电源** 进入 Fastboot 救砖。
> 5. **合规声明**：本仓库仅包含开源适配代码、板级配置与工具脚本，**不包含任何 Apple、小米或高通闭源二进制文件**。在非 Apple 硬件上运行 iPadOS 违反 Apple 软件许可协议，本项目仅供技术研究与学习，刷机产生的一切风险与后果由操作者自行承担。

---

## 基于什么项目开发（上游致谢）

本仓库为社区衍生适配分支，按继承关系基于以下开源项目开发：

- **直接上游**：[document97/UniXNU-liuqin](https://github.com/document97/UniXNU-liuqin)（小米平板 6 Pro 8+128 GB 原始 `liuqin` 移植仓库）与配套固件 [document97/uefi-liuqin](https://github.com/document97/uefi-liuqin)
- **本分支配套 UEFI 仓库**：[qwqaqwqaqwqaq/uefi-liuqin](https://github.com/qwqaqwqaqwqaq/uefi-liuqin)（`liuqin` 分支，含 HyperOS 3/4 SPMI 修复与自动化底包提取工作流）
- **SM8475 共享平台基线**：[Chengdong-Yu/UniXNU-pong](https://github.com/Chengdong-Yu/UniXNU-pong) / [Chengdong-Yu/uefi-pong](https://github.com/Chengdong-Yu/uefi-pong)（Nothing Phone (2) `PongPlatform24`，提供 CPU、GICv3、UFS、SMMU、PMIC 按键、Adreno 730、QCA6490、Darwin 24 内核补丁与打包链路；原说明保留在 [README.pong.md](README.pong.md)）
- **核心架构与 UEFI 基础**：[UniXNU](https://github.com/UniXNU/UniXNU)、[UniXNU-sheng](https://github.com/UniXNU/UniXNU-sheng)、[Project Silicium / Mu-Silicium](https://github.com/Project-Silicium/Mu-Silicium)
- **liuqin 前期开源资料**：[1696108518/UniXNU-liuqin](https://github.com/1696108518/UniXNU-liuqin)、[1696108518/iPadOS-liuqin](https://github.com/1696108518/iPadOS-liuqin)、[yzddmr6/xiaomipad-6pro-mainline](https://github.com/yzddmr6/xiaomipad-6pro-mainline)

---

## 本分支已修复与新增适配的问题

以下改动均已在 **Xiaomi Pad 6 Pro 12+256 GB（原底包为 HyperOS 4.0 / `OS3.0.7.0.VMYCNXM`）** 实机上验证通过，并成功进入原生 2.8K iPadOS 18.7.10 桌面：

1. **12 GB RAM + 256 GB UFS 机型适配**（commit `35787a5`）：
   - 修正 `board.toml` 与 `drivers/NativeUfs/PongUfsTransport.cpp` 中 `userdata` LUN 0 GPT 区间为 `0x2A1600..0x3ADF3FA`（`241,556,238,336 B`，约 225 GiB），解决 256 GB 版 `Pong userdata geometry changed` 校验失败。
   - 更新 `configs/liuqin-board.json`、`configs/liuqin-memory-sm8475.json`、`dts/liuqin.dts` 与 `scripts/gen-liuqin-memory.py`，将 DRAM 映射扩展至完整的 12 GB（`0x300000000`）。
2. **修复 HyperOS 3/4 底包 UEFI 阶段 `FAR 0x0C717008` 硬件中止崩溃**（commit `767849c` & `uefi-liuqin` commit `f293e73`）：
   - **根因**：HyperOS 3/4 的 ABL/TZ 在 `fastboot boot` 之前锁定了 SPMI 通道 `0x217`（PMK8350 `PON_PBS`），原 `PmicDxeLa.efi` 偏移 `0x12f30` 处执行 `pm_comm_write_byte(0, 0x0871, 0x09)` 会直接触发 `Data abort: Synchronous external abort`（`FAR 0x000000000C717008`）。
   - **修复**：在构建阶段自动将 `PmicDxeLa.efi` 偏移 `0x12f30` 的 `bl` 指令替换为 `nop`（`0xd503201f`），同时修复 `liuqin-uefi.yml` 中因 CRLF 换行导致 `sed` 静默失效的问题，**无需降级 MIUI 14 底包即可直接启动**。
3. **开启 KTZ8866 硬件背光与亮度调节**（`board.toml`）：
   - 将默认 `pong_backlight=0` 改为 `pong_backlight=1`，启用小米平板 6 Pro 专用的 KTZ8866 I2C 背光驱动（`drivers/PongPower/LiuqinBacklight.cpp`），实机验证系统亮度调节与实体按键（电源/音量）可用。
4. **解决澎湃 OS 自动回写旧 F2FS 超级块导致反复 `Failed to mount root device`**：
   - **根因**：澎湃 OS 在 `/metadata/vold/userdata_backup_sb` 保存了 8 KiB 的旧 F2FS 超级块备份；在未固化 `boot_a` 之前，只要平板重启时误进一次安卓开机流程，`vold` 会自动将该备份写回 `/dev/block/sda35` 前 2 块，直接覆盖 `SHNGROOT` 目录块导致 iPadOS 无法挂载根卷。
   - **修复**：在安装脚本 [scripts/install-liuqin-ipados.sh](scripts/install-liuqin-ipados.sh) 中自动备份并移除 `/metadata/vold/userdata_backup_sb`，且刷完 `userdata` 后强制通过 `adb push` + `dd` 二次写入并清空页缓存回读校验前 1 MiB `SHNGROOT` 目录块，彻底避免 macOS `adb shell -T` 小块写入竞态与目录块被覆盖问题。
5. **Fork CI 构建链路修复**（commit `726a8a5`、`89c65d3` & `uefi-liuqin` `fc92d18`）：
   - 使用 `aria2c -x 16 -s 16` 下载 MIUI `V14.0.9.0.TMYCNXM` OTA 再本地解包，解决上游单线程 HTTP Range 长时间卡死问题；记录 12+256 GB APFS 卷 UUID 至 `ci-volume-layout.json` 以支持后续快速重编内核。

---

## 真机功能状态与未解决的已知问题

### 真机功能状态

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| UEFI & DarwinBoot | ✅ 已实机验证 | `uefi-liuqin`（含 HyperOS 3/4 `PmicDxeLa` 补丁），支持 `fastboot boot` 临时引导及 `boot_a` 固化启动 |
| XNU Darwin 24 & 8 核 SMP | ✅ 已实机验证 | 8 核正常启动（GICv3、CNTV、`cntvoff` 同步） |
| 12+256 GB UFS & APFS 根卷 | ✅ 已实机验证 | `/dev/block/sda35`（`0x2A1600..0x3ADF3FA`）挂载 `OS` / `SystemOS` / `Data` 三卷 |
| 显示与 GPU（Adreno 730） | 🟡 实机可用 | 原生 `1800×2880 @ 2x` 硬件渲染（`NativeAdreno` + `PongMetal`），日常桌面与基础应用流畅 |
| 触控（NT36532 SPI） | ✅ 已实机验证 | 华星光电 CSOT 面板实机可用（天马屏需切换 `liuqin_touch_fw=2`） |
| 背光与亮度调节（KTZ8866 I2C） | ✅ 已实机验证 | `pong_backlight=1` 开启后实机亮度调节正常 |
| 2.8K 原生软键盘 | ✅ 已实机验证 | `userland/ui_compat18.c` 全局生效 |
| 电池状态与实体按键 | ✅ 已实机验证 | ADSP PAS1 + PMIC GLINK 电量/充电状态；电源键与实体按键事件正常 |
| Wi-Fi（QCA6490 / `ath11k`） | ✅ 实机可用 | 可正常扫描、WPA2-PSK 联网与日常上网 |
| USB-CDC 串口与 Panic 诊断 | ✅ 已实机验证 | DWC3 USB-CDC 串口 + `0xA7000000` ramoops |
| 音频（4× CS35L41）与音量调节 | ❌ 未适配 | 见下方已知问题 |
| 蓝牙（QCA6490 BT） | ❌ 未适配 | 原厂固件已提取，驱动尚未接入 |
| 传感器（重力/陀螺仪/光线） | ❌ 未适配 | 无法自动旋转桌面；无硬件环境光传感器自动亮度 |

### 尚未解决的已知问题

1. **无扬声器声音 & 系统音量无法调节**：
   - 小米平板 6 Pro 采用 **4 颗 Cirrus Logic CS35L41 功放**，而当前 `drivers/PongPower/PongAudio.cpp` 仍为 Nothing Phone (2) 的 TFA9873 实现，尚未完成适配（默认 `pong_audio=0`）。
   - 因为内核未注册 `IOAudio2Device` 输出设备，iPadOS 中音量滑块与音量键暂时没有可控制的音频路由，表现为音量无法调节且无外放声音。
2. **无法自动旋转桌面（缺少 IMU 驱动）**：
   - 加速度计与陀螺仪挂在高通 SLPI/SSC 传感器子系统上，目前尚无 XNU 驱动，无法随手持方向自动旋转屏幕。
   - **临时替代方案**：可在 iPadOS 中开启 **设置 → 辅助功能 → 触控 → 辅助触控（小白点）→ 设备 → 旋转屏幕** 进行手动软件旋转。
3. **无硬件环境光自动亮度**：
   - 同样因缺少 SLPI/SSC 环境光传感器（ALS）驱动，当前仅支持手动亮度调节与系统 CoreBrightness 软件逻辑，不支持根据环境光实时自动调光。
4. **蓝牙尚未适配**：无法使用蓝牙耳机或蓝牙外设。
5. **Safari 复杂网页渲染与 `WebKit.GPU` 684 MB Jetsam 白屏**（上游已知问题，详见 [docs/HANDOFF-2026-12.zh.md](docs/HANDOFF-2026-12.zh.md)）：
   - 访问部分复杂网页时可能出现 `1024×1024` 暗灰/黑块瓦片，或持续浏览后 `com.apple.WebKit.GPU` 触发 684 MB 内存上限被杀导致页面重载。
6. **实验性高帧率与 Turnip GMEM 默认关闭**：
   - `fb_beat=0` + `pong_scanout_opt=1` 在开机 3.5–4.5 分钟后会出现 `backboardd` 281.7 ms GPU 卡顿白屏；`pong_gmem=1` 会引发红蓝通道频闪；当前默认均保持关闭以保证稳定。
7. **Wi-Fi 与 Apple 云服务限制**：
   - Wi-Fi 仅支持 Open 与 WPA2-Personal（不含 802.1X 企业网与纯 WPA3-SAE）；重启后偶发不会自动重连或握手超时，在「设置 → Wi-Fi」中手动点击网络或开关一次 Wi-Fi 即可恢复。
   - App Store、天气等依赖 Apple FairPlay / 设备激活的服务显示空白属未激活设备正常现象；普通 App 需注入 Sileo + Procursus 越狱环境（见 `.github/workflows/build-sileo-stage.yml`）后通过 Filza / OpenSSH 安装砸壳 `.ipa`。
8. **滑动关机灰屏卡死**：
   - 当前 SM8475 UniXNU 移植尚未完成 iPadOS 滑动关机（`kPEHaltCPU`）的 PMIC 断电回调，滑动关机易停在灰屏转圈，需长按电源键强制重启（装好终端/SSH 后可用命令行 `reboot` 干净重启）。
9. **Intel Mac Fastboot USB 3.0 兼容问题**：
   - 部分 Intel Mac 的 USB 3.0 接口与高通 SM8475 Fastboot 存在枚举超时问题，表现为 `fastboot devices` 无输出，更换 **USB 2.0 接口 / USB 2.0 数据线 / USB 2.0 扩展坞** 即可解决。

---

## 快速安装指南与安装脚本

完整图文/分步教程（涵盖 GitHub Actions 构建、解密、备份、刷入 `userdata`、纯内存测试、固化到 `boot_a` 以及回滚方法）请参阅：

👉 **[详细安装教程：docs/INSTALL-12G256G.zh.md](docs/INSTALL-12G256G.zh.md)**

本仓库同时提供交互式安全安装脚本 **[scripts/install-liuqin-ipados.sh](scripts/install-liuqin-ipados.sh)**（支持 macOS / Linux），内置 `PONGFAT1` CRC 校验、`boot_a` 自动备份、清理澎湃 `userdata_backup_sb`、`dm-8` 卸载与 `SHNGROOT` 二次回读校验：

```bash
# 1. 环境与镜像预检（推荐先跑）
bash scripts/install-liuqin-ipados.sh preflight --boot-img <liuqin-xnu-initial.img>

# 2. 在 TWRP/OrangeFox Recovery 下备份原厂 boot_a 与 metadata（强烈建议）
bash scripts/install-liuqin-ipados.sh backup --backup-dir ./liuqin-backup

# 3. 在 Recovery 下刷入 20.8 GB iPadOS userdata（会清空安卓全部数据，需交互确认）
bash scripts/install-liuqin-ipados.sh flash-userdata \
  --describe <userdata-image.json> \
  --parts-dir <userdata分片目录> \
  --backup-dir ./liuqin-backup

# 4. 在 Fastboot 下纯内存临时引导验证（不写 boot 分区）
bash scripts/install-liuqin-ipados.sh boot-temp --boot-img <liuqin-xnu-initial.img>

# 5. 确认系统与硬件均正常后，可选固化到 boot_a（实现脱机直接开机进 iPadOS）
bash scripts/install-liuqin-ipados.sh flash-boot \
  --boot-img <liuqin-xnu-initial.img> \
  --backup-dir ./liuqin-backup
```

---

## 相关文档

- 完整安装与回滚教程：[docs/INSTALL-12G256G.zh.md](docs/INSTALL-12G256G.zh.md)
- 上游 2026-12 移植交接与技术细节：[docs/HANDOFF-2026-12.zh.md](docs/HANDOFF-2026-12.zh.md)
- `PONGFAT1` CRC32 说明：[docs/pongfat-crc.zh.md](docs/pongfat-crc.zh.md)
- `userdata` 分区几何推导：[docs/userdata-geometry.zh.md](docs/userdata-geometry.zh.md)
- USB 串口日志抓取方案：[docs/USB-LOGGING-PLAN.zh.md](docs/USB-LOGGING-PLAN.zh.md)
