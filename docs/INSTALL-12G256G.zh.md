# 小米平板 6 Pro（`liuqin` 12+256 GB）安装原生 iPadOS 18.7.10 完整教程

> [!CAUTION]
> **开始前请务必仔细阅读以下风险**：
> - 刷入 `userdata` 会**彻底抹除平板上全部 Android / HyperOS 数据与文件**，请提前做好完整备份。
> - 本教程默认面向 **小米平板 6 Pro（`liuqin`）12 GB + 256 GB、华星光电（CSOT）屏幕** 版本；其他内存/容量 SKU 请先核对 `userdata` GPT LBA 范围与内存表，**切勿直接混刷**。
> - **严禁回锁 Bootloader**（非原厂分区下回锁会导致变砖）。
> - 务必在 **TWRP / OrangeFox Recovery** 下先备份原厂 `boot_a`，并通过纯内存 `fastboot boot` 实机验证正常后再决定是否固化到 `boot_a`。

---

## 一、前置准备

### 1. 平板要求
- 机型：小米平板 6 Pro（代号 `liuqin`，型号 `23046RP50C`），**已解锁 Bootloader**。
- Recovery：已刷入第三方 **TWRP** 或 **OrangeFox Recovery**（位于独立 `recovery_a` 分区，需具备 root `adb shell` 权限）。
- 电量：建议电量 **≥ 50%**。
- 屏幕型号确认（在 Recovery 或 Android `adb shell` 执行）：
  ```sh
  adb shell 'dmesg | grep -i msm_drm.dsi_display0'
  ```
  - 看到 `m81_42_02_0b`：华星光电（CSOT），使用本仓库默认 `liuqin_touch_fw=1`。
  - 看到 `m81_36_02_0a`：天马（Tianma），需将 `board.toml` 中的 `liuqin_touch_fw=1` 改为 `2` 后再运行 CI 构建。
- 256 GB 分区容量核对（在 Recovery `adb shell` 执行）：
  ```sh
  adb shell 'blockdev --getsize64 /dev/block/by-name/userdata'
  ```
  12+256 GB 版应精确输出 `241556238336`（对应 `0x2A1600..0x3ADF3FA`）。若不一致，请勿直接刷入，需先按实际 GPT 修改 `board.toml` 与 `drivers/NativeUfs/PongUfsTransport.cpp` 后重编。

### 2. 电脑环境（macOS / Linux）
- 安装 Android `platform-tools`（`adb`、`fastboot`）、`python3`、`7zz`（或 `7z`）、`gh`（GitHub CLI，可选）。
- **Intel Mac 注意事项**：高通 SM8475 Fastboot 在部分 Intel Mac 的 USB 3.0 口上容易枚举失败（`fastboot devices` 无输出），建议准备一个 **USB 2.0 接口 / USB 2.0 数据线 / USB 2.0 扩展坞** 专门用于 Fastboot 阶段；Recovery 下的 `adb` 则可正常使用 USB 3.0 高速传输（约 100–200 MB/s）。

---

## 二、通过 GitHub Actions 构建镜像

由于法律与合规原因，仓库不包含任何 Apple、小米或高通私有二进制文件，所有产物均在你自己的 GitHub Fork 中以 AES-256 加密方式自动构建。

### 1. Fork 两个仓库并配置 Secrets
1. 分别 Fork 到你的 GitHub 账号下（保留 `liuqin` 分支）：
   - `uefi-liuqin`
   - `UniXNU-liuqin`
2. 在**两个仓库**的 `Settings → Secrets and variables → Actions` 中添加相同的密码：
   - `LIUQIN_ARTIFACT_PASSWORD`：自定义强密码（≥ 12 位），用于加密/解密所有 CI 产物。
3. 在 `UniXNU-liuqin` 仓库额外添加：
   - `UNIXNU_UNIQUE_CHIP_ID`：8 位十六进制设备标识（例如平板 `fastboot devices` 显示的序列号，如 `ea7b0002`）。

### 2. 阶段 0：提取原厂底包输入
1. 进入你的 `uefi-liuqin` 仓库 → `Actions` → 运行 **prepare stock V14.0.9.0**（`.github/workflows/prepare-stock-v1409.yml`）。
2. 等待约 5–6 分钟完成，确认仓库 Releases 下生成了 `stock-V14.0.9.0.TMYCNXM`（内含加密的 `liuqin-stock-V14.0.9.0.TMYCNXM.7z`）。

### 3. 阶段 1：构建并纯内存测试 UEFI（可选但强烈建议）
1. 在 `uefi-liuqin` → `Actions` → 运行 **liuqin UEFI**（`.github/workflows/liuqin-uefi.yml`）。
2. 下载加密产物并解密得到 `Mu-liuqin.img`：
   ```sh
   7zz x -p"$LIUQIN_ARTIFACT_PASSWORD" liuqin-uefi.7z -o./stage1
   ```
3. 平板进 Fastboot，纯内存测试（不写任何分区）：
   ```sh
   fastboot boot ./stage1/Mu-liuqin.img
   ```
   正常现象：屏幕点亮 2.8K 画面，无 `Data abort` 报错，提示未找到系统后自动关机。

### 4. 阶段 2：构建 iPadOS 18.7.10 镜像与 `userdata`
1. 在你的 `UniXNU-liuqin` 仓库 → `Actions` → 运行 **package**（`.github/workflows/package.yml`）：
   - 首次完整构建时，`ipsw_url` 填写官方 iPadOS 18.7.10（`22H374`，如 `iPad_Pro_HFR_18.7.10_22H374_Restore.ipsw`）下载链接，`reuse_userdata_run` 留空。
   - 耗时约 60–90 分钟，会产出两个加密 Artifact：`liuqin-userdata`（约 20.8 GB）和 `liuqin-package`（含 `liuqin-xnu-initial.img` 与 `ci-volume-layout.json`）。
2. 将两个产物下载到本地并解密（20.8 GB 产物建议使用支持断点续传的 `curl -C -` 下载）：
   ```sh
   7zz x -p"$LIUQIN_ARTIFACT_PASSWORD" liuqin-userdata.7z -o./userdata-decrypted
   7zz x -p"$LIUQIN_ARTIFACT_PASSWORD" liuqin-package.7z -o./package-decrypted
   ```
   解密后你应看到：
   - `./userdata-decrypted/userdata-image.json`
   - `./userdata-decrypted/out/ipados18/ufs/pong-ipados18-userdata.img.part00` .. `part03`
   - `./package-decrypted/.../liuqin-xnu-initial.img`

---

## 三、使用安装脚本刷入平板（推荐）

本仓库提供安全安装脚本 [scripts/install-liuqin-ipados.sh](../scripts/install-liuqin-ipados.sh)，自动处理所有易踩坑环节（`PONGFAT1` CRC 校验、原厂 `boot_a` 备份、清理澎湃 `userdata_backup_sb`、卸载 `dm-8` 与 `SHNGROOT` 二次回读校验）。

以下假设你在 `UniXNU-liuqin` 仓库根目录执行，并已配置好 `adb`/`fastboot` 在 `PATH` 中（也可用 `--adb` / `--fastboot` 显式指定路径）。

### 第 1 步：镜像与环境预检
```bash
bash scripts/install-liuqin-ipados.sh preflight \
  --boot-img ./package-decrypted/liuqin-xnu-initial.img
```
确认 `PONGFAT1` CRC 校验输出 `OK`。

### 第 2 步：进入 Recovery 并备份原厂 `boot_a`
让平板进入 TWRP / OrangeFox Recovery（关机后长按 **音量上 + 电源**，看到小米 Logo 后松开电源继续按住音量上）并连接电脑：
```bash
bash scripts/install-liuqin-ipados.sh backup \
  --backup-dir ./liuqin-backup
```
脚本会把平板当前的 192 MiB `boot_a` 备份为 `./liuqin-backup/tablet_boot_a.img`（同时备份 `/metadata/vold/userdata_backup_sb` 如果存在）。**请妥善保存该目录！**

### 第 3 步：刷入 20.8 GB iPadOS `userdata`
> ⚠️ 此步会清空平板全部 Android 数据，脚本会要求你手动输入 `WIPE-USERDATA` 确认。

```bash
bash scripts/install-liuqin-ipados.sh flash-userdata \
  --describe ./userdata-decrypted/userdata-image.json \
  --parts-dir ./userdata-decrypted/out/ipados18/ufs \
  --backup-dir ./liuqin-backup
```
脚本会自动执行以下关键保护操作：
1. 校验 `/dev/block/by-name/userdata` 指向 `/dev/block/sda35` 且容量精确匹配 `userdata-image.json`；
2. 备份并删除澎湃 OS 的 `/metadata/vold/userdata_backup_sb`（防止日后误进安卓时被 `vold` 自动回写旧 F2FS 超级块冲毁 `SHNGROOT`）；
3. 卸载 `/sdcard`、`/data` 并执行 `dmctl delete userdata` 释放 `dm-8` 占用；
4. 调用 `scripts/install-userdata-image.py` 流式写入全部 20.8 GB 分片（USB 3.0 约需 3 分钟）；
5. 通过 `adb push` + `dd` 二次写入前 1 MiB `SHNGROOT` 目录块，清空页缓存后回读并逐字节比对 `sha256` 与 `SHNGROOT` 魔数。

### 第 4 步：纯内存临时引导并验收硬件
让平板重启进入 Fastboot（可在 Recovery 选 Reboot → Bootloader，或直接 `adb reboot bootloader`，并确保连接到能被识别的 **USB 2.0 接口**）：
```bash
bash scripts/install-liuqin-ipados.sh boot-temp \
  --boot-img ./package-decrypted/liuqin-xnu-initial.img
```
首次挂载 APFS 并进入 iPadOS 18.7.10 桌面约需 **1–2 分钟**。进入桌面后请逐项验收：
- 屏幕 2.8K 显示正常、触控灵敏；
- Wi-Fi 可搜索并连接 WPA2 网络；
- 亮度调节与实体按键正常；
- 如需横屏，可进入 **设置 → 辅助功能 → 触控 → 辅助触控（小白点）→ 设备 → 旋转屏幕** 测试软件旋转。

> **未固化前的注意**：如果此时还未固化 `boot_a`，从 iPadOS 重启时请第一时间按住 **音量下** 直接进 Fastboot，尽量不要放平板进入原 Android/HyperOS 开机流程。

### 第 5 步：固化到 `boot_a`（可选，实现脱机直接开机进 iPadOS）
确认临时引导一切正常后，重启进入 Fastboot，执行固化命令（脚本会检查 `boot_a` 备份存在、`PONGFAT1` CRC 有效、`current-slot=a` 且 `slot-successful:a=yes`，并要求输入 `FLASH-BOOT-A` 二次确认）：
```bash
bash scripts/install-liuqin-ipados.sh flash-boot \
  --boot-img ./package-decrypted/liuqin-xnu-initial.img \
  --backup-dir ./liuqin-backup
```
刷入成功后执行 `fastboot reboot`，即可拔掉数据线，平板每次开机直接进入 iPadOS 18.7.10。

---

## 四、固化后如何重新进 Recovery 及如何回滚回 Android / HyperOS

> **重要（GKI 架构提示）**：小米平板 6 Pro 为 Android 13/14 GKI 架构，独立的 `recovery_a`（TWRP / OrangeFox）启动时仍依赖 `boot_a` 内的 Linux 内核。一旦将 iPadOS 固化到 `boot_a`，直接按 **音量上 + 电源** 或 `fastboot reboot recovery` 会加载 UEFI 而无法进入 Recovery。如需再次进入 TWRP / OrangeFox，只需先长按 **音量下 + 电源** 进入 Fastboot，临时刷回备份的 `tablet_boot_a.img` 再重启进 Recovery 即可：
> ```bash
> fastboot flash boot_a ./liuqin-backup/tablet_boot_a.img
> fastboot reboot recovery
> ```
> （维护完成后，在 Fastboot 下再将 iPadOS 镜像刷回 `boot_a` 即可恢复脱机直启 iPadOS。）

随时可无损退回原系统：
1. 平板长按 **音量下 + 电源** 进入 Fastboot，刷回第 2 步备份的原厂 `boot_a`：
   ```bash
   bash scripts/install-liuqin-ipados.sh restore-boot \
     --backup-dir ./liuqin-backup
   ```
2. 长按 **音量上 + 电源** 进入 TWRP / OrangeFox Recovery，执行 **格式化 Data（Format Data，输入 yes）** 重建 Android F2FS 文件系统；
3. 重启系统即可回到原 Android / HyperOS。

---

## 五、常见故障排查

| 现象 | 原因 | 解决方法 |
| --- | --- | --- |
| UEFI 阶段报 `Data abort: Synchronous external abort`，`FAR 0x000000000C717008` | HyperOS 3/4 ABL/TZ 锁定了 SPMI 通道 `0x217`，未打 `PmicDxeLa.efi` 补丁 | 使用本分支最新的 `uefi-liuqin` / `UniXNU-liuqin` 构建（已内置 `0x12f30 -> nop` 补丁） |
| 启动 XNU 后停在 `Failed to mount root device @IOKitBSDInit.cpp:996` | 常见原因：① 未固化时误进过澎湃 OS，`/metadata/vold/userdata_backup_sb` 冲掉了 `SHNGROOT`；② 256 GB 分区 LBA 与内核不匹配 | 进 Recovery 删除 `/metadata/vold/userdata_backup_sb` 并重刷前 1 MiB `SHNGROOT` 头部（或直接用本脚本 `flash-userdata`） |
| Mac 上 `fastboot devices` 无输出或一直 `< waiting for any device >` | Intel Mac USB 3.0 控制器与高通 Fastboot 存在枚举超时 | 换插 **USB 2.0 接口 / USB 2.0 线 / USB 2.0 扩展坞**，平板重进一次 Fastboot 再插线 |
| 修改了启动镜像里的 boot-args 后无法启动或黑屏 | 修改 FAT payload 后未重算 `PONGFAT1` CRC32，UEFI 静默丢弃 payload | 每次修改后必须执行 `python3 scripts/check-pongfat-crc.py --fix <img路径>` 并验证返回 `OK` |
| 进系统后触控无反应 | 屏幕为天马屏（`m81_36_02_0a`）但启动参数为华星屏 `liuqin_touch_fw=1` | 修改为 `liuqin_touch_fw=2` 并重算 `PONGFAT1` CRC32 |
