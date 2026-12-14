# 高通 Snapdragon X (8380 / X1E) 驱动依赖分层架构解析

在 Windows on ARM（特别是高通 `SC8380XP` / Snapdragon X Elite & X Plus 平台）上，驱动并不是彼此独立的孤立文件，而是一棵**自底向上强耦合的硬件初始化树**。理解这张依赖图，就能彻底明白为什么「一把梭乱装会蓝屏」以及「分层安装为什么稳如泰山」。

---

## 一、8380 平台驱动初始化依赖图

```mermaid
flowchart TD
    L0["第 0 层：Windows 通用底座<br/>(Wi-Fi 7 / GPI / 基础显示 / GenPass 空占位)"]
    L1["第 1 层：独立外围与系统工具<br/>(qcrng / qcabd / qckmbam / 联想 Fn & 进程管理)"]
    L2["第 2 层：安全信任根与内存映射<br/>(qcsyscache / qcscm / qcsecapp / qcsocpartition / qcskext / qctree / qciommu / qcsmmu)"]
    L3["第 3 层：芯片间通信与 PMIC 电源芯片<br/>(qcspmi / qcpmic* / qcipcc / qcglink / qcipcrouter / qctftpkmdf / qcadc / qcfgbcl / qcrpen / qcppx)"]
    L4["第 4 层：外设镜像加载器与 DSP 子系统<br/>(qcpdsr / qcsp8380 / qcpil* / qcsubsys* [ADSP+CDSP+SPSS] / qcadsprpc)"]
    L5["第 5 层：外设串行与高速总线<br/>(qcuart / qcspi / qcusb4 / qcusbcucsi)"]
    L6["第 6 层：总开关 — 高通 PEP 电源管理引擎<br/>(qcpep.wd8380 2025-11-09 WHQL v1.0.4478.2200)"]
    L7A["第 7A 层：核心大件<br/>(电池 / USB xHCI / 蓝牙 / Hexagon NPU / EVA)"]
    L7B["第 7B 层：显示子系统<br/>(原厂 qcdx8380 31.0.53.0 + qcdxext_crd + qcdpps + lnblcd)"]
    L7C["第 7C 层：多媒体与传感<br/>(Aqstic 音频 + 杜比/降噪 + 传感器 + Spectra 695 摄像头)"]
    L7D["第 7D 层：底层串行总线收尾<br/>(2025-10-16 WHQL qcgpio8380 + qci2c8380 → 触控屏/环境光)"]

    L0 --> L1 --> L2 --> L3 --> L4 --> L5 --> L6
    L6 --> L7A
    L6 --> L7B
    L6 --> L7C
    L6 --> L7D
```

---

## 二、4 个最容易踩坑的底层技术细节

### 1. 「`GenPass` 空占位驱动」造成的假象
刚装完通用 Windows 11 ARM64 时，你会发现 `QCOM06C2` (IPCC)、`QCOM0C2D` (PMIC GPIO)、`QCOM0C96` (PPX)、`QCOM0CA4` (UCSI) 在设备管理器里显示 `Code=0`（没有黄叹号）。但实际上它们绑定的是微软通用空驱动 **`GenPass`**，完全不具备真实硬件通信能力。只有用高通驱动替换掉 `GenPass` 后，GLINK、IPC Router、TFTP 和上层子系统才会被真正唤醒。

### 2. 为什么扩展包（`Class = Extension`）必须先于主包入库？
高通 8380 驱动广泛采用 DCH 架构（主驱动 + 多个机型/子系统扩展 `.inf`）。
- 正确姿势：先用 `pnputil /add-driver <ext.inf>`（**不加 `/install`**）把所有关联扩展包预入库到 `DriverStore`，再对主包执行 `pnputil /add-driver <main.inf> /install`。
- 这样 PnP 在给主设备绑定驱动的同一时刻，就能一次性挂好对应的扩展配置与固件文件（例如 `qciommuext`、`qcpilext`、`qcsubsys_ext_adsp/cdsp/spss`、`qcdxext_crd`、`qcacsp_idea4001`）。

### 3. 规避 `QCSP ↔ SPSS` 的 ACPI `_DEP` 死锁
参考 GitHub 开源研究 `acer-a14-snapdragon-acpi-deadlock`：安全子系统（`SPSS` / `QCOM0C8D`）与 `QCSP` 之间存在互相依赖链。必须在 Batch 4 中把 **`qcsp8380.inf`、`qcpil.inf`、`qcsubsys8380.inf` 及 `qcsubsys_ext_spss8380.inf`** 放在同一批次完整入库并重启，避免出现互等死锁。

### 4. 为什么 Batch 4/5A 装完会暂时出现 `Code=31 / 51`，装完 Batch 6 瞬间全绿？
- ADSP (`QCOM0C1B`)、SPSS (`QCOM0C8D`)、UART (`QCOM0C16`)、SPI (`QCOM0C0E`)、USB4 (`QCOM0C6D`)、UCSI (`QCOM0CA4`) 的硬件供电域与时钟投票由 **高通 PEP (`qcpep8380.sys`)** 统一掌管；
- 在第 6 批装上兼容的 **2025-11-09 WHQL 版 `qcpep.wd8380`** 之前，它们暂报 `Code=31/51`（等待依赖）是完全正常的预期行为；一旦新版 PEP 重启生效，这些设备会瞬间集体通电并枚举出电池、蓝牙、音频、传感器等全部隐藏子设备！

---

## 三、每批次驱动包与加载级别对照表

| 批次 | 核心驱动包 | 关键 `StartType` | 策略说明 |
|---|---|---|---|
| **0 (可选)** | `lenovofnandfunctionkeys`, `qcgpi8380`, `qcwlanhmt8380`, `qcbtacx_transportdriver8380`, `qcconnectionsecurity8380`, `qcssgservicesumd`, `qchumanpresencesensor` | `Demand (3)` | 若刚纯净重装还没装 Wi-Fi / GPI / Fn 键，先跑这一批 |
| **1** | `qcrng8380`, `qcabd`, `qckmbam8380`, `lnvprocessmanagement` | `Demand (3)` / `Auto (2)` | 纯缺失代码 28 设备，零冲突 |
| **2A** | `qcsyscache8380`, `qcscm`, `qcsecapp`, `qcsocpartition`, `qcskext8380`, `qciommu`(+ext), `qcsmmu8380` | `Boot (0)` / `System (1)` / `Demand (3)` | 搭建 TrustZone 与 IOMMU/SMMU 底座 |
| **2B** | `qctree` + `qctreeextoem8380` + `qctreeextqcom8380` | `Boot (0)` | 替换内置 `QcTrEE_i`，返回 `3010` 重启生效 |
| **3A** | `qcspmi8380`, `qcpmic*`, `qcipcc8380`, `qcglink8380`, `qcpmicglink8380`, `qcipcrouter8380`, `qctftpkmdf` | `Boot (0)` / `Demand (3)` | 替换 `GenPass`，打通 PMIC 与芯片内通信 |
| **3B** | `qcadc*`, `qcfgbcl*`, `qcrpen`, `qcppx8380` | `Boot (0)` / `Demand (3)` | 激活 ADC、电量限流与核心平台扩展 |
| **4** | `qcpil*`, `qcpdsr`, `qcsp8380`, `qcsubsys*`, `qcsubsysthermalmgr`, `qcadsprpc*` | `Demand (3)` | 激活外设固件加载器与三大 DSP 子系统 |
| **5A** | `qcuart8380`, `qcspi8380`, `qcusb4*`, `qcusbcucsi8380`, `qccdi8380`, `qcdcf`, `qcdiagrouter8380` | `Demand (3)` | 补齐串行总线与 USB4/UCSI（注：装完到 Batch 6 前 USB-C 外接盘会暂等依赖） |
| **6** | **`qcpep.wd8380` (`1.0.4478.2200`, 2025-11-09 WHQL)** | **`Boot (0)`** | **独立隔离总开关**，返回 `3010` 重启生效，严禁用 2024 旧版 |
| **7A** | `qcbattminiclass8380`, `qcursext`, `qcxhcifilter8380`, `qcbluetooth*`, `qcnspmcdm8380`, `qceva*` | `Demand (3)` | 恢复电池、3 个 USB-C、蓝牙与 NPU |
| **7B** | **`qcdx8380` (`31.0.53.0` 原厂)** + `qcdxext_crd8380` + `qcdxext_qcdpps8380` + `qcdpps8380` + `lnblcd` | `Demand (3)` | 匹配 `NHCN60WW` + `LEN8AC2` OLED 面板，重启亮屏 |
| **7C-1** | `qcslimbus8380`, `qcadcm8380`, `qcaucd*`, `qcasd*`, `qcaudminiport*`, `qcacsp_idea4001/4002`, `dax3*`, `elevoc*`, `qclistensm*`, `mep_audio*`, `qcsensors*`, `qcalwaysonsensing` | `Demand (3)` | 完整音频栈、杜比/降噪与传感器中枢 |
| **7C-2** | `mep_camera_component`, `qccam*` (20 个包) | `Demand (3)` | Spectra 695 ISP 摄像头与红外人脸识别 |
| **7D** | **`qcgpio8380` + `qci2c8380` (`1.0.4458.2600`, 2025-10-16 WHQL)** | `Boot (0)` / `Demand (3)` | 替换内置 `qcgpio_i` / `qci2c_i`，唤醒触控屏与环境光 |
