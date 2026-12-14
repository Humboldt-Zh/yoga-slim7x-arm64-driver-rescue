# 完整排查实录与踩坑复盘（从 0x14E 蓝屏到 293/294 全驱动满血）

本文完整记录了本次在 **联想 Yoga Slim 7x（Snapdragon X Elite X1E-78-100 / BIOS `NHCN60WW`）** 重装 **Windows 11 ARM64 26H2 (`26300.10251`)** 后，不重装系统、靠科学控制变量与法医级日志分析彻底修好全部驱动的真实过程。

---

## 一、初始困境：为什么一装驱动就蓝屏/黑屏？

刚重装完通用 Windows 11 ARM64 26H2 后，设备管理器中一片感叹号（**185 个设备中有 57 个异常**），显卡为微软基本显示、无电池图标、无声音、无蓝牙、无摄像头、无触控屏、无环境光、无 NPU。更棘手的是，该机 BIOS 机型/主板字段报 `INVA / INVALID`，Windows Update 无法按零售 CHID 自动推送整套原厂驱动。

随后在直接尝试安装原机旧系统（24H2 `26100.2`）导出的驱动备份包时，连续踩中两次致命崩溃：

1. **首次崩溃（`0x14E_qcpep8380`）**
   - 直接安装高通电源管理驱动 `qcpep.wd8380.inf` (`1.0.4025.6500`，日期 `2024-05-08`)；
   - `setupapi.dev.log` 在启动 `ACPI\VEN_QCOM&DEV_0CF7`（GPU 功耗限制策略设备）处突然中断；
   - 系统事件 1001 与 WER 报告明确记录停止码 **`0x0000014E (SOC_CRITICAL_DEVICE_REMOVED)`**，指向 **`qcpep8380.sys`**。
2. **二次异常重启（事件 41）**
   - Wi-Fi 7 (`1.0.4182.1000`) 与 3 个 GPI 实例装好后，直接用 `pnputil /install` 安装 `qci2c8380.inf` (`1.0.3999.7000`)；
   - 日志停在移除 `ACPI\QCOM0C10\3` 及子设备处，随后发生硬重启（Kernel-Power 41）。
   - 原因：8 个 `QCOM0C10` I²C 控制器中，有 4 个正运行着微软内置 `qci2c_i`（连着键鼠/传感器），运行时强行热切换导致总线掉线卡死。

最终通过 WinRE 的 **时间点还原（PITR）** 才惊险回到可进桌面的状态。

---

## 二、转变思路：放弃盲装，采用「一步一快照 + 严格由底向上分层」

在分析 GitHub 上多个 Snapdragon X (`8380`) 开源研究仓库（`WOA-Project/Qualcomm-Reference-Drivers`、`Aksel-Visby/acer-a14-snapdragon-acpi-deadlock`、`justririll/x1e-sleep`）并扫描本机全部 8380 `.inf` 文件的 `StartType` / `LoadOrderGroup` / `Dependencies` 后，我们确认了三个关键事实：

1. **许多看起来 `Code=0` 的底层设备其实挂的是「空壳驱动」**
   - `QCOM06C2` (IPCC)、`QCOM0C2D` (PMIC GPIO)、`QCOM0C96` (PPX)、`QCOM0CA4` (UCSI) 虽然没有黄叹号，但运行的全是微软空占位驱动 **`GenPass`**；
   - 在这些底座被替换为真正的高通驱动之前，PIL 外设固件加载器和 ADSP/CDSP/SPSS 子系统根本起不来，电池、显卡、音频、蓝牙、NPU 全部处于“隐身未枚举”状态。
2. **Windows 系统还原点有「24 小时冷却限制」暗坑**
   - 默认情况下，24 小时内只能创建 1 个还原点，后续调用 `Checkpoint-Computer` 会被静默跳过！
   - 必须先将注册表 `HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore\SystemRestorePointCreationFrequency` 设为 `0`，并将 VSS 卷影存储上限从默认 `19 GB` 扩至 `60 GB`，再让脚本**每次装驱动前先建快照并校验落盘**，才能真正做到「每步可无损秒退」。
3. **控制单一变量：把高危的 `qcpep` 和 `qci2c` 放到最后单独隔离**

---

## 三、分层推进实录：设备如何像多米诺骨牌一样链式苏醒

| 批次 | 安装内容 | 关键现象与结果 |
|---|---|---|
| **前置安全批** | 清理未绑定旧 PEP/I²C；安装联想 Fn 键、人体感应、蓝牙音频传输、连接安全 UMD、SSG UMD | 全部零报错过重启；异常 `57 → 48` |
| **Batch 1** | `qcrng8380`、`qcabd`、`qckmbam8380`、`lnvprocessmanagement` | 全部零报错过重启；异常 `48 → 43` |
| **Batch 2A** | `qcsyscache`、`qcscm`、`qcsecapp`、`qcsocpartition`、`qcskext`、`qciommu`(+ext)、`qcsmmu` | **首次触发链式苏醒**：SPI (`QCOM0C0E`) 与 PMIC Apps (`QCOM0C2C`) 冒出；异常 `43 → 36` |
| **Batch 2B** | `qctree` + 2 个扩展包（替代微软 `QcTrEE_i`） | 优雅返回 `3010`，重启后成功切换为完整 `QcTrEE` |
| **Batch 3A** | `qcspmi`、`qcpmic*`、`qcipcc`、`qcglink`、`qcpmicglink`、`qcipcrouter`、`qctftpkmdf` | 重启后 SPMI/PMIC/IPCC 全部摆脱 `GenPass` 激活 |
| **Batch 3B** | `qcadc*`、`qcfgbcl*`、`qcrpen`、`qcppx` | **第二次大苏醒（+10 个设备）**：`qcGLINK`、`QCIPC_ROUTER`、`QcTftpKmdf` 自动变绿；**Hexagon NPU (`QCOM0D0A`)** 和子系统节点现身！ |
| **Batch 4** | 5 个 PIL/ADSP/CDSP/SPSS 扩展 + `qcpdsr` + `qcsp8380` + `qcpil` + `qcsubsys8380` + 温控 + `qcadsprpc*` | **里程碑苏醒**：原本隐身的 **Adreno GPU (`QCOM0C36`)** 正式现身！`QCSP` 与 `SPSS` 同批装防死锁。ADSP/SPSS 暂报代码 31（等待 PEP 供电） |
| **Batch 5A** | `qcuart`、`qcspi`、`qcusb4*`、`qcusbcucsi`、`qccdi`、`qcdcf`、`qcdiagrouter` | 重启 0 报错；UART/SPI/UCSI 暂报代码 31/51（同样在等 PEP 供电） |

---

## 四、关键转折点 1：旧版 PEP 再次崩溃，法医级实锤版本不兼容！

到 Batch 5A 为止，全部 **60 个底层驱动包**都稳如磐石、零蓝屏。随后测试了 Batch 5B（`qcgpio8380`）也顺利重启通过。

然而，当所有前置底层全部就位后，**一装上本地备份里的旧版 `qcpep.wd8380.inf` (`1.0.4025.6500`, `2024-05-08`)，重启瞬间再次崩溃进入自动修复**！

通过 PITR 回滚回 `01:41:20` 后，我们解析了还原引擎留下的 UTF-16 回滚清单 `C:\Windows\Logs\PITRestore\Operations.jrn`，确认被回滚的正是 `oem62.inf` (`qcpep.wd8380.inf`) 以及自动修复转储 `Srt\setupmem.dmp`。

**这个控制变量实验 100% 推翻了「缺依赖」的猜测，直接实锤根因**：
> 旧系统（24H2 `26100`）导出的 **2024-05-08 版 `qcpep.wd8380` (`1.0.4025.6500`)** 本身与 **Windows 11 26H2 (`26300`)** 内核不兼容！

### 破局操作
我们从 `WOA-Project/Qualcomm-Reference-Drivers` 的 `8380_CRD/200.0.57.0` 拉取了微软 WHQL 官方签名的 **2025-11-09 新版 `qcpep.wd8380.cab` (`1.0.4478.2200`)**（比旧版新了一年半、453 个版本）。

**结果令人震撼**：
- 安装过程零蓝屏，优雅返回 `3010`；
- 重启一次稳稳进桌面，**0 条异常事件**；
- 总设备从 201 暴涨至 **228 个**，异常设备从 37 暴跌至 **17 个**；
- 之前报代码 31 的 ADSP、SPSS、UART、SPI、USB4、UCSI、HID 按键 **全线瞬间变绿**；
- **联想原厂电池 (`QCOM0C2A`)、蓝牙主控 (`QCOM0C6B`)、音频/传感器子系统 (`ADSP_Child00/01`)** 全部浮出水面！

---

## 五、关键转折点 2：新版显卡导致 OLED 黑屏，比对二进制一招定位！

顺风拿下 Batch 7A（电池 `L23M4PF2`、3 个 USB-C xHCI、蓝牙、Hexagon NPU、EVA，异常降至 `10` 个）后，在 Batch 7B 尝试安装 `200.0.57.0` 同代新版参考板 Adreno 显卡（`31.0.133.1`）时，**安装瞬间正常，但重启后内屏黑屏**！

通过强制重启 3 次进入安全模式卸载显卡主包后秒回桌面，**保留了完整的系统事件日志**：
1. 日志显示每次黑屏开机其实都完整跑到了 `LSASS.exe` 登录阶段，**0 次蓝屏**——证明不是系统崩溃，而是 **OLED 内屏没有点亮**；
2. 比对两个驱动包中的核心显示配置文件：
   - 通用高通参考板 `200.0.57.0` 的 `qcdxkmext8380_CRD.bin`：**`309,316` 字节**
   - 本机原厂备份的 `qcdxkmext8380_CRD.bin`：**`273,766` 字节**
3. 同时查证高通官方与联想资料确认：2025 新版 Adreno 显卡在 Yoga Slim 7x 上要求 `NHCN62WW+` BIOS，旧 BIOS `NHCN60WW` + 通用参考板面板二进制会直接导致 `LEN8AC2` OLED 屏幕初始化失败。

### 破局操作
彻底卸载残留的 3 个参考板扩展包（`qcdxext_crd8380`、`qcdxext_qcdpps8380`、`qcdpps8380`），换装**本机原厂备份的整套 `31.0.53.0` 显卡 4 件套** + `lnblcd.inf`：
- 重启一次完美亮屏，原生 **`2944 × 1840`** 3K OLED 分辨率与 101 级亮度调节全部满血复活，**0 条异常事件**！

---

## 六、完美收官：音频、摄像头与 2025 新版 GPIO/I²C 一次性通关

- **Batch 7C-1（27 个原厂音频/杜比/降噪/传感器包）**：扬声器、麦克风阵列、传感器中枢全部当场 `Code=0` 上线（异常 `10 → 7`）；
- **Batch 7C-2（21 个原厂摄像头包）**：Spectra 695 ISP 摄像头组 8 个设备全部 `Code=0` 上线（异常 `7 → 6`）；
- **Batch 7D（2025-10-16 新版 WHQL `qcgpio8380` + `qci2c8380` `1.0.4458.2600`）**：完全避开了旧版 I²C 触发异常重启的坑，优雅返回 `3010`，当场唤醒 20 个 I²C HID/触控/环境光设备！

重启后终极总检：**294 个设备中 293 个 `Code=0, OK`，0 条系统告警事件**，全部核心硬件（含自动亮度 `LightSensor` 实时读数与触控屏）满血恢复！

---

## 七、给后来者的核心经验总结

1. **回滚优先用「系统还原（System Restore）」，不要首选「时间点还原（PITR）」**：系统还原只退回驱动和注册表，会完整保留你崩溃后的 `.log` 和转储文件，极大提高排错效率；PITR 是全盘回滚，会把快照后的日志和个人文件一起抹掉。
2. **老硬件/旧 BIOS 遇上新 Windows 内核（26H2 `26300`）时**：
   - **纯内核电源/总线驱动（PEP、GPIO、I²C）要追新**（匹配新内核安全与电源接口）；
   - **高度绑定面板/机身硬件的 OEM 驱动（OLED 显卡扩展 `qcdxkmext8380_CRD.bin`、音频校准 `qcacsp_idea4001`、联想 Fn 键）要守原厂**！
3. **成功修好后立刻做两件事**：① 拍一个命名清晰的终版系统还原点；② 用 `Export-WindowsDriver -Online` 导出当前已经亲测跑通的全部驱动包长期留档。
