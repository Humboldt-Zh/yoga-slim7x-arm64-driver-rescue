# Lenovo Yoga Slim 7x (Snapdragon X Elite / 8380) Windows 11 ARM64 驱动修复完全指南与黄金驱动包

> **不重装系统，也能从「57 个感叹号 + `0x14E` 蓝屏 + 显卡黑屏」一路修到「293/294 全硬件满血正常」。**

本项目记录了一次针对 **联想 Yoga Slim 7x（Snapdragon X Elite X1E-78-100 / 8380 平台 / BIOS `NHCN60WW` / 3K OLED `LEN8AC2`）** 在重装 **Windows 11 专业版 ARM64 26H2 (`Build 26300`)** 后遭遇 `0x14E_qcpep8380` 蓝屏、I²C 异常重启、Adreno 显卡内屏黑屏的完整排查历程、底层原理分析、防砖安全脚本，以及一套经实机重启验证 100% 通过的 **127 个 WHQL 黄金驱动组合**。

---

## 一、适用环境与实测成果

| 项目 | 实测环境 |
|---|---|
| **设备平台** | Lenovo Yoga Slim 7x（Snapdragon X Elite `X1E-78-100` / `SC8380XP`） |
| **固件 / 屏幕** | BIOS `NHCN60WW`（含 `INVA/INVALID` 主板标识样机或无 Windows Update 推送场景），3K OLED 面板 `LEN8AC2` (`2944 × 1840`) |
| **操作系统** | Windows 11 专业版 ARM64 26H2（`26300.10251`） |
| **修复成果** | 全机设备从 `185 个 / 57 个异常` → **`294 个 / 293 个 Code=0 正常`**，连续重启 **0 蓝屏 / 0 异常事件** |
| **已恢复功能** | 3K OLED 显卡与 101 级亮度调节、电池电量、Wi-Fi 7、蓝牙、扬声器与麦克风阵列（Aqstic/杜比/降噪）、Spectra 695 摄像头与红外、触控屏、环境光自动亮度、USB-C/USB4、Hexagon NPU、联想 Fn 快捷键 |

> **说明**：全机唯一剩余 1 个无法启动的设备是 `ACPI\QCOM0CD5`（5G 蜂窝基带子系统温控），Wi-Fi 版机型无 5G 基带硬件，属正常现象，不影响任何功能与稳定性。

---

## 二、先看这 3 条血泪避坑红线（少走 90% 弯路）

1. **红线一：不要在 Windows 11 26H2 (`26300`) 上安装 2024 旧版 `qcpep.wd8380` (`1.0.4025.6500`)**
   - 2024 年 5 月发布的旧版 `qcpep8380.sys`（常见于早期 24H2 `26100` 导出备份）在 `26300` 内核上**即使装齐所有前置依赖也必崩**（触发 `0x14E SOC_CRITICAL_DEVICE_REMOVED` 或开机直接进自动修复）。
   - **解法**：使用 **2025-11-09 WHQL 新版 `qcpep.wd8380` (`1.0.4478.2200`)**（以及同代 2025-10-16 `qcgpio8380` / `qci2c8380` `1.0.4458.2600`），已包含在本仓库 Release 的黄金驱动包中。

2. **红线二：在 `NHCN60WW` 旧 BIOS 上，不要装通用高通参考板（CRD）新版显卡 `31.0.133.1`**
   - 通用参考板 `qcdxext_crd8380` 附带的 `qcdxkmext8380_CRD.bin`（`309 KB`）与联想原厂面板配置（`273 KB`）不同，且高通新版显卡要求 `NHCN62WW+` BIOS；强行安装会导致**系统正常进入桌面但 OLED 内屏黑屏无显示**（需进安全模式卸载显卡才能恢复）。
   - **解法**：在未升级 BIOS 前，保持使用联想原厂匹配的 **`qcdx8380` `31.0.53.0` + 原厂 `qcdxext_crd8380` + `qcdpps8380` + `lnblcd`**（已包含在黄金驱动包中），重启稳定亮屏 `2944 × 1840`。

3. **红线三：绝对不要在桌面下用 `pnputil /add-driver *.inf /install /subdirs` 一把梭**
   - 高通 8380 平台驱动是一棵严格的层级依赖树（安全/内存映射 → 芯片通信/PMIC → PIL/DSP 子系统 → 外设总线 → PEP 电源管理 → 显卡/音频/摄像头/I²C）。
   - 运行时乱序热装极易触发 `QCSP ↔ SPSS` ACPI `_DEP` 死锁或拔掉正在运行的 `qci2c_i` 总线导致瞬间黑屏重启。

---

## 三、如何获取成品驱动包？

因驱动包中单个视觉模型文件（`PerceptionCoreResources.dll`，266 MB）超过 Git 100 MB 单文件限制，全部 **127 个 WHQL 签名驱动包（压缩包约 514 MB，解压后 1.08 GB）** 已上传至本仓库右侧的 **[Releases (`v1.0.0`)](../../releases)**：

1. 前往 [Releases](../../releases) 下载 `Yoga-X1E-GoldenDrivers-20261214.zip` 和 `SHA256SUMS.txt`；
2. 校验 SHA-256 一致后，解压到**纯英文路径**（例如 `C:\YogaDrivers`）。

---

## 四、两种开箱即用的修复教程

### 方式 A：重装系统前/WinPE 下离线注入（最简单、零风险、推荐！）

如果你正准备重装 Windows 11 ARM64，或在 WinPE 中刚把系统释放到 `C:\`（尚未首次开机），以管理员身份运行一条命令即可将 127 个黄金驱动一次性离线集成进系统：

```cmd
dism /Image:C:\ /Add-Driver /Driver:"D:\YogaDrivers\Drivers" /Recurse
```

*(将 `D:\YogaDrivers\Drivers` 替换为你解压出来的实际路径。)*

---

### 方式 B：不重装系统，在当前桌面「一步一快照」安全分层修复

如果你和我们一样已经配置好了软件、不想重装系统，可以直接使用本仓库提供的自动化脚本 [`scripts/Install-YogaDrivers.ps1`](scripts/Install-YogaDrivers.ps1)。

#### 脚本内置的安全防砖机制
- 自动解除 Windows「24 小时只能建 1 个系统还原点」的冷却限制（`SystemRestorePointCreationFrequency = 0`）；
- 自动将 C 盘卷影存储空间（VSS）扩至 `60 GB`，防止挤掉已有快照；
- **强制先建并核验本批次专属系统还原点**——快照未真实落盘绝不碰驱动；
- 校验 `.cat` 微软 WHQL 数字签名，先预入库扩展包再装主包，监控异常系统事件，**永不自动重启**。

#### 执行步骤（管理员 PowerShell）

打开**管理员 PowerShell**，进入本仓库目录，按以下顺序**逐批执行**——**每跑完一批必须正常重启 1 次电脑，确认稳进桌面再跑下一批**：

```powershell
# 允许当前 PowerShell 窗口临时运行本地脚本（仅本次有效）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 强烈建议：先单独拍一个初始保底快照
.\scripts\Create-SafeSnapshot.ps1 -Name "Yoga-Start-Baseline"

# 依次分层推进（-DriversRoot 指向你解压出的 Drivers 文件夹）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 0       # 重启（可选：若 Wi-Fi/GPI/Fn 快捷键尚未装过）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 1       # 重启
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 2A      # 重启（安全/内存映射）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 2B      # 重启（QcTrEE 升级）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 3A      # 重启（SPMI/PMIC/IPCC/GLINK）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 3B      # 重启（ADC/FGBCL/RPEN/PPX）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 4       # 重启（PIL + ADSP/CDSP/SPSS）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 5A      # 重启（UART/SPI/USB4/UCSI）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 6       # 重启（2025新版 WHQL PEP，总开关！）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 7A      # 重启（电池/USB xHCI/蓝牙/NPU/EVA）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 7B      # 重启（原厂 31.0.53.0 显卡+OLED面板）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 7C1     # 重启（音频/杜比/降噪/传感器）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 7C2     # 重启（Spectra 695 摄像头全家桶）
.\scripts\Install-YogaDrivers.ps1 -DriversRoot "C:\YogaDrivers\Drivers" -Batch 7D      # 重启（2025新版 WHQL GPIO + I2C）

# 全部重启稳定后，拍一个终版快照留底！
.\scripts\Create-SafeSnapshot.ps1 -Name "全驱动修复完成-完美版"
```

> **如果哪一步重启后黑屏或进不了桌面，怎么 2 分钟无损救回？**
> 1. 强按电源键重启 2–3 次触发 Windows 恢复环境（WinRE）；
> 2. 进入 **疑难解答 → 高级选项 → 系统还原（System Restore）**；
> 3. 选择刚才脚本自动创建的前置还原点（`Yoga-Pre-Batch...`）即可回退驱动且**保留所有个人文件与日志**。
> 4. 若仅是显卡黑屏，也可以进 **疑难解答 → 高级选项 → 启动设置 → 重启按 `4` 进安全模式**，在设备管理器里卸载 Adreno 显卡驱动即可秒亮屏。

---

## 五、详细技术文档导航

如果你不仅想直接用成品，还想看懂背后的排查逻辑与骁龙 ARM64 驱动机制，欢迎阅读：

- **[完整排查实录与踩坑复盘](docs/01-troubleshooting-timeline.md)**：从 `0x14E` 蓝屏、PITR 回滚清单法医分析、换新版 PEP 破局到 OLED 黑屏定位的全过程。
- **[高通 Snapdragon X (8380) 驱动依赖分层架构](docs/02-driver-dependency-architecture.md)**：分层依赖图、`GenPass` 占位驱动解析、如何规避 `QCSP ↔ SPSS` 死锁，以及每批驱动清单。
- **[127 个黄金驱动完整版本清单](manifests/DriverList.csv)**：全部驱动包的版本号、日期与分类明细。

---

## 六、致谢与免责声明

- **致谢**：2025 新版 WHQL `qcpep.wd8380` (`1.0.4478.2200`)、`qcgpio8380`、`qci2c8380` (`1.0.4458.2600`) 来源参考自开源社区项目 [WOA-Project/Qualcomm-Reference-Drivers](https://github.com/WOA-Project/Qualcomm-Reference-Drivers)（`8380_CRD/200.0.57.0`），ACPI `_DEP` 死锁机制参考自 [Aksel-Visby/acer-a14-snapdragon-acpi-deadlock](https://github.com/Aksel-Visby/acer-a14-snapdragon-acpi-deadlock) 与 [justririll/x1e-sleep](https://github.com/justririll/x1e-sleep)。
- **版权与免责声明**：本仓库中的文档与 PowerShell 脚本采用 MIT 协议开源；Release 中归档的驱动程序均为微软 WHQL 官方数字签名原文件，其知识产权归 Qualcomm Technologies, Inc.、Lenovo Group Ltd. 及 Microsoft Corporation 所有，仅供同硬件用户系统修复参考。操作底层驱动存在一定风险，**请务必提前备份个人重要数据并确认 WinRE 恢复环境可用**。
