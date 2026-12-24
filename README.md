# CARM CVTE 机械臂 ROS2 部署工作空间

本仓库用于部署 CARM CVTE 机械臂的 ROS 2 工作空间，基于 OCS2 MPC 控制框架：

- **CARM D3**：双臂机器人，支持仿真与真机（`cvte_ros2_control` 硬件插件）
- **CARM A3**：六轴单臂机器人，当前仅支持仿真

本分支不包含主从拖动遥操作相关脚本或控制器。

### 前置条件
- 系统已安装 ROS 2 Jazzy
- **快速部署（发布 zip）**：一般不需要 Git / SSH
- **开发方式（git clone）**：需能访问相关 GitHub 私有仓库；Git 建议 2.30+
- 真机需要 PC 与 CARM 控制器网络连通（默认控制器 IP `10.42.0.101/24`）

## 三个核心脚本

| 脚本 | 作用 |
|------|------|
| [`init_repo.sh`](init_repo.sh) | **仓库初始化**：按模块选择 source/deb、拉子模块、安装/切换/卸载核心 deb、rosdep |
| [`quick_start.sh`](quick_start.sh) | **日常编译与启动**：编译 CVTE 描述/驱动包，启动 CARM D3 仿真/真机、CARM A3 仿真 |
| [`release.sh`](release.sh) | **发布与现场 deb**：下载/安装/卸载核心 deb；维护者打包发布 zip（含/不含 `.git`） |

辅助脚本：[scripts/install_core_debs.sh](scripts/install_core_debs.sh)、[scripts/uninstall_core_debs.sh](scripts/uninstall_core_debs.sh)、共用函数库 [scripts/lib_common.sh](scripts/lib_common.sh) / [scripts/lib_deb.sh](scripts/lib_deb.sh) / [scripts/lib_github.sh](scripts/lib_github.sh) / [scripts/lib_submodule.sh](scripts/lib_submodule.sh)；版本映射见 [deb_versions.conf](deb_versions.conf)。

核心 deb 安装顺序：`ocs2` → `robot-descriptions-common` → `arms-ros2-control-full`。

> `cvte_ros2_control` 与 `robot-descriptions-cvte` 没有 deb 发布，始终由 `src/` 下的源码编译；
> 发布 zip 会保留这两个子模块的源码。

---

## A. 快速部署方式（推荐现场）

面向「解压即用」：发布包已含（或可下载）核心 deb，只需装 deb、编译 CVTE 源码包、启动。

```bash
# 1) 解压发布 zip 到目标目录，例如 ~/cvte-deploy-ws
cd ~/cvte-deploy-ws

# 2) 安装核心 deb（需 sudo；zip 内已有 .deb_cache/ 时可直接装）
./release.sh --install
# 若缺少 deb 或需更新：
# ./release.sh --download && ./release.sh --install

# 3) 编译与启动
source /opt/ros/jazzy/setup.bash
./quick_start.sh
# → 1) 编译 → 2) 真机所需包（含 cvte_ros2_control）
# → 2) 启动 → CARM D3 双臂 / 仿真或真机
```

也可运行 `./release.sh` 进入交互菜单（下载 / 安装 / 卸载 deb）。

可选：安装 RMW Zenoh（见下文「安装 RMW Zenoh C++」）。

### A.1 日常控制：`quick_start.sh`（OCS2 MPC 控制）

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

**主菜单**（有历史启动时前 1~2 项为最近配置，回车直接重现）：

| 选项 | 说明 |
|------|------|
| `1) 上次启动` / `2) 另一次启动` | 直接重现最近一次/前一次的启动配置（含机型、仿真/真机、控制模式、控制器 IP） |
| `编译 (Build)` | 按场景编译：`1) 仿真所需包` / `2) 真机所需包`（真机额外包含 `cvte_ros2_control` 驱动）。**以 `src/` 下是否真有源码为准**：有源码就编源码（deb 与源码并存时源码 overlay 生效），`src/` 为空（模块由 deb 提供）才跳过 |
| `启动 (Launch)` | 选择机型后启动（见下） |

**启动流程**（`启动 (Launch)`）：

1. **机型**：
   - `1) CARM D3 双臂`（默认）
   - `2) CARM A3 单臂`（仅仿真）
2. **CARM D3 运行模式**：`1) 仿真`（默认）/ `2) 真机`
3. **真机控制模式**（仅真机）：
   - `1) mit`（默认）：位置+速度+力矩+kp/kd
   - `2) pv`：位置+速度，厂家推荐的安全启动模式
   - `3) pf`：位置/力矩混合，不使用 kp/kd
4. **控制器 IP**（仅真机）：默认 `10.42.0.101`，可输入其他 IP 或主机名
5. 真机启动前会检查控制器连通性（ping 不通时会提示确认）

底层等价命令（CARM D3 双臂真机 mit）：

```bash
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=mit
```

```bash
# 仿真（mock_components）
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=mock_components

# 安全启动模式（PV）
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=pv

# CARM A3 单臂仿真
ros2 launch ocs2_arm_controller demo.launch.py robot:=carm_a3 hardware:=mock_components
```

启动后通过 FSM 状态机控制（详见下文「外部控制接口」）：

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"   # 1=HOME 2=HOLD 3=OCS2 4=MOVEJ
```

### A.2 真机参数与安全提示

常用 `hardware_` 参数（对应 `cvte_ros2_control` 的硬件参数，详见 [cvte_ros2_control README](src/cvte_ros2_control/README.md)）：

| 启动参数 | 默认值 | 作用 |
|----------|--------|------|
| `hardware_carm_device_ip` | `10.42.0.101` | 控制器 IP 或主机名 |
| `hardware_arm_control_mode` | `mit` | 控制模式：`mit` / `pv` / `pf`，启动时指定，运行中不可切换 |
| `hardware_carm_joint_kp` | `100,100,50,50,20,20,20` | MIT 位置增益，支持 1 / 7 / 14 个值 |
| `hardware_carm_joint_kd` | `10,10,5,5,2,2,2` | MIT 阻尼，支持 1 / 7 / 14 个值 |
| `hardware_use_self_gripper` | `true` | 是否驱动自带夹爪 |
| `hardware_carm_deactivate_behavior` | `disable` | 正常停用硬件时的行为（`disable` 会下伺服使能，注意支撑机械臂） |

- **首次连接真机建议先用 PV 模式**：确认连接正常、机械臂保持不动、`/joint_states` 正常更新后再切换 MIT。
- **MIT 首次调试建议降低 kp/kd**，确认方向与动作正常后再恢复默认值。
- 真机默认控制网络：控制器 `10.42.0.101/24`，PC 可设同网段静态 IP（如 `10.42.0.11`，网关 `10.42.0.1`）。
- 停止前先支撑好机械臂，并确认急停可用；默认停用行为会让伺服下使能。
- MIT 模式下可在运行中通过参数调整增益，例如：

```bash
ros2 param get /carm_d3_system left_joint_kp
ros2 param set /carm_d3_system left_joint_kp "[30.0,30.0,15.0,15.0,10.0,10.0,10.0]"
```

---

## B. 开发方式（git clone）

面向改子模块、切 source/deb、跟主仓开发。

### 1. 克隆仓库

```bash
cd ~
git clone -b cvte-deploy-ws https://github.com/fiveages-sim/open-deploy-ws.git cvte-deploy-ws
cd ~/cvte-deploy-ws
```

### 2. 初始化（`init_repo.sh`）

```bash
./init_repo.sh
```

| 选项 | 说明 |
|------|------|
| 1) 初始化 | 逐模块 source/deb；**默认 ocs2/arms/common=deb** 或按需选 source；同时拉取 CVTE 源码子模块并安装 deb、运行 rosdep |
| 2) 切换 | 核心模块源码 ↔ deb（会清理冲突目录或卸载 deb）；CVTE 子模块不受影响 |
| 3) 仅 deb | 只安装/更新核心 deb，不拉 Git 子模块 |
| 4) 卸载 deb | 先检测并提示已安装的 ocs2 / common / arms(-full)，再选择要卸载的包 |
| 5) 仅拉取子模块 | 按已安装 deb 跳过对应核心子模块，拉取 CVTE 源码子模块等 |
| 6) rosdep | 仅对源码子模块路径运行 rosdep |

初始化时还会询问 **deb 发布通道**：`1) conf`（默认）/ `2) latest` / `3) pre-release`（见 [deb_versions.conf](deb_versions.conf)）。

**arms deb 变体（full / standard）**：
- 通道为 `latest` / `pre-release` 时，arms=deb 会询问安装 `ros-jazzy-arms-ros2-control-full`（默认）还是 `ros-jazzy-arms-ros2-control`（标准包）。
- 通道为 `conf` 时，读取 `deb_versions.conf` 中 arms 行的变体并提示确认/切换（切换仅本次运行生效，不改配置文件）。

**模块说明**：

| 模块 | 路径 | deb 包 | 默认 |
|------|------|--------|------|
| ocs2 | `src/ocs2_ros2` | `ros-jazzy-ocs2` | deb |
| arms | `src/arms_ros2_control` | `ros-jazzy-arms-ros2-control-full` | deb |
| common | `src/robot-descriptions-common` | `ros-jazzy-robot-descriptions-common` | deb |
| CVTE 驱动 | `src/cvte_ros2_control` | 无（源码） | 始终源码 |
| CVTE 描述 | `src/robot-descriptions-cvte` | 无（源码） | 始终源码 |

**子模块更新安全说明**：`init_repo.sh` 只会把子模块更新到其**当前分支**的最新提交（仅快进），**不会切换分支**；子模块内的本地修改会先 `git stash` 暂存、更新成功后恢复，绝不会清空你的改动，也不会改动工作空间自身所在的分支。

**推荐开发起步（核心用 deb，只编 CVTE 源码）：**

```bash
./init_repo.sh                    # ocs2/arms/common 选 deb（通道按需）
source /opt/ros/jazzy/setup.bash
./quick_start.sh                  # 1) 编译 → 2) 真机所需包
```

若要改 `arms` / `ocs2` 源码：在 `init_repo.sh` 选项 2 或重新初始化时将对应模块切到 **source**，再编译。

> 注意：`arms` deb 依赖 `ocs2` / `robot-descriptions-common` deb。把 `ocs2` 或 `common` 切到 source 时，`apt` 可能连带卸载 `arms-ros2-control-full`；建议同时把 `arms` 也切到 source，或者之后重新安装 `arms` deb。

### 3. 更新子模块

```bash
# 仅更新 CVTE 描述 / 驱动（deb 模式下常见）
git submodule update --remote src/robot-descriptions-cvte src/cvte_ros2_control

# 若 arms 等为 source，再按需：
# git submodule update --remote
```

### 目录结构

```
cvte-deploy-ws/
├── init_repo.sh                  # 初始化 / source-deb 切换
├── quick_start.sh                # 编译与启动
├── release.sh                    # 现场 deb 安装 / 维护者打包
├── deb_versions.conf             # 核心 deb 版本与仓库映射
├── scripts/
│   ├── install_core_debs.sh      # 核心 deb 下载/安装
│   ├── uninstall_core_debs.sh    # 核心 deb 卸载
│   ├── lib_common.sh             # 公共函数
│   ├── lib_github.sh             # GitHub API / 下载
│   ├── lib_deb.sh                # deb 配置 / 下载 / 安装
│   └── lib_submodule.sh          # 子模块安全更新
└── src/
    ├── robot-descriptions-cvte   # CVTE 描述（carm_d3_description / carm_a3_description），始终源码
    ├── cvte_ros2_control         # CARM D3 硬件接口插件，始终源码
    ├── arms_ros2_control         # 控制器 / 命令 / 硬件接口（deb 模式下可为空）
    ├── ocs2_ros2                 # OCS2 MPC 框架（deb 模式下可为空）
    └── robot-descriptions-common # 通用机器人组件（deb 模式下可为空）
```

### 常见问题
- 子模块克隆/更新失败：请确认可访问 GitHub 相关私有仓库；如使用 HTTPS 可能需要配置凭据或改用 SSH。
- 网络问题：可重试或改用代理。
- 若 `install/` 中残留旧源码包遮挡系统 deb 插件：删除对应安装目录后重新 `source /opt/ros/jazzy/setup.bash` 与 workspace `install/setup.bash`。
- 真机连接不上：先确认机械臂已上电、PC 与控制器同网段（`10.42.0.101/24`）、能 `ping` 通，且防火墙没有拦截 WebSocket 端口（默认 `8090`）。

---

## C. 维护者：发布打包（`release.sh`）

在开发机上生成可发给现场的 zip（在临时目录打包，**不改动当前工作区**）：

```bash
# 含 .git（现场可 git pull 更新脚本；体积较大）
./release.sh --package

# 不含 .git（纯快照，体积更小；需指定架构）
./release.sh --package-no-git --arch amd64
./release.sh --package-no-git --arch arm64
```

也可 `./release.sh` 进入交互菜单：
- **1) 下载 deb 依赖包**：按 `deb_versions.conf` 获取到 `.deb_cache/`；若缓存已含匹配版本的 deb 则直接复用，不再下载
- **2) 安装 deb 依赖包**：从 `.deb_cache/` 安装（需 sudo）
- **3) 一键卸载 deb**（按安装逆序，需 sudo）
- **4) 发布打包 zip（含 .git）** / **5) 发布打包 zip（不含 .git，体积更小）**

发布包会：
1. 保留 `src/robot-descriptions-cvte` 与 `src/cvte_ros2_control` 源码；其余核心子模块改为占位（由 deb 提供）
2. 下载目标架构最新核心 deb 到 `.deb_cache/`（已有匹配缓存则复用）
3. 输出到 `dist/cvte_deploy_ws_<时间>_<架构>[_nogit].zip`

现场使用见上文「快速部署方式」。

### 打包参数补充

```bash
./release.sh --download --channel conf
./release.sh --install
./release.sh --uninstall
./release.sh --package --channel latest --update-submodules
./release.sh --package-no-git --arch arm64 --channel pre-release
./release.sh --list
```

- 非 conf 通道打包时，zip 内 `deb_versions.conf` 的 tag 会改为对应通道（`latest` / `pre-release`）。
- 下载 release deb 时优先走 `github.com` 直链；若直链不可用/失败，会自动回退到 GitHub API 资产下载。
- 含 `.git` 包如需更新已保留的源码子模块：

```bash
git pull --ff-only
git submodule update --init -- src/robot-descriptions-cvte src/cvte_ros2_control
```

---

## 1. 安装 RMW Zenoh C++

部署机器需要使用 RMW Zenoh，以避免使用 DDS 时被局域网内设备污染消息。

* 安装
  ```bash
  sudo apt install ros-jazzy-rmw-zenoh-cpp
  ```
* 配置 Bashrc
  ```bash
  export RMW_IMPLEMENTATION=rmw_zenoh_cpp
  ```
* 如需临时取消 Zenoh（恢复默认 DDS），在当前终端执行：
  ```bash
  unset RMW_IMPLEMENTATION
  ```
* 如需永久取消，从 `~/.bashrc` 中删除 `export RMW_IMPLEMENTATION=rmw_zenoh_cpp` 那一行
* 后续在使用 `robot-descriptions-common` 中的 `launch` 文件启动时，会自动拉起一个 zenoh 路由

## 2. 程序编译与仿真验证

### 2.1 依赖安装

```bash
cd ~/cvte-deploy-ws
source /opt/ros/jazzy/setup.bash
rosdep install --from-paths src --ignore-src -r -y
```

### 2.2 程序编译（推荐：使用 quick_start.sh）

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

- 在菜单中选择 **`1) 编译 (Build)`**
  - **`1) 编译仿真所需包`**：编译 CVTE 描述及源码核心包（`carm_d3_description` 通过 `exec_depend` 依赖 `cvte_ros2_control`，`--packages-up-to` 仍会一并编译该驱动）
  - **`2) 编译真机所需包`**：在仿真包基础上显式加入 `cvte_ros2_control` 驱动

> **编译范围是自动探测的**：脚本扫描 `src/` 下各模块目录里真实存在的 `package.xml`，
> 把命中的包全部编译（`colcon build --packages-up-to`）。因此
> - 核心模块切成 **source**（`src/` 下有源码）→ 编译核心源码，即使对应 deb 仍装着；
> - 核心模块切成 **deb**（`src/` 下目录已清空）→ 自动跳过，用 deb 提供的包；
> - `cvte_ros2_control` 与 `robot-descriptions-cvte` 始终源码，始终参与编译。

<details>
<summary><strong>（可选）手动编译命令</strong></summary>

```bash
cd ~/cvte-deploy-ws
source /opt/ros/jazzy/setup.bash

# 仿真所需包（CVTE 描述；核心模块由 deb 提供时）
colcon build --packages-up-to \
  carm_d3_description carm_a3_description \
  --symlink-install

# 真机所需包（额外包含 CVTE 硬件驱动）
colcon build --packages-up-to \
  cvte_ros2_control carm_d3_description carm_a3_description \
  --symlink-install
```

</details>

### 2.3 仿真验证

#### 2.3.1 模型可视化

```bash
source ~/cvte-deploy-ws/install/setup.bash
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_d3
```

单臂 A3：

```bash
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_a3
```

#### 2.3.2 启动仿真中的控制

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

- 选择 **`2) 启动 (Launch)`**
  - 选择 `1) CARM D3 双臂`
  - 选择 `1) 仿真 (mock_components)`

<details>
<summary><strong>（可选）手动启动仿真控制</strong></summary>

```bash
source ~/cvte-deploy-ws/install/setup.bash
# CARM D3 双臂
ros2 launch ocs2_arm_controller demo.launch.py robot:=carm_d3 type:=dual hardware:=mock_components
# CARM A3 单臂
ros2 launch ocs2_arm_controller demo.launch.py robot:=carm_a3 hardware:=mock_components
```

</details>

#### 2.3.3 启动真机的控制

启动真机前确认控制器网络：

```bash
ping -c 1 10.42.0.101
```

如果无法 ping 通：检查机械臂供电、网线、PC 静态 IP/网段（控制器默认 `10.42.0.101/24`）。

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

- 选择 **`2) 启动 (Launch)`**
  - 选择 `1) CARM D3 双臂`
  - 选择 `2) 真机 (real)`
  - 选择控制模式（首次建议 `2) pv`）
  - 确认控制器 IP

<details>
<summary><strong>（可选）手动启动真机控制</strong></summary>

```bash
source ~/cvte-deploy-ws/install/setup.bash
# 安全启动（PV）
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=pv
# 日常 MIT
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=mit
```

</details>

## 3. 外部控制接口（话题 / 服务）

本文档说明外部 ROS2 节点如何向机械臂发送**末端位姿指令**、切换 **FSM 状态**，以及可用的反馈接口。

**控制链路概述**：外部节点把目标位姿发布到目标话题，控制器内的 `PoseBasedReferenceManager` 订阅后将其转换为 OCS2 MPC 的目标轨迹执行。**前提：控制器必须处于 OCS2(3) 状态**，才会跟踪目标位姿。

> 坐标系：CARM D3 基坐标系为 `base_link`；左臂末端 `left_eef`、右臂末端 `right_eef`。单臂 A3 末端为 `eef`。

### 3.1 FSM 状态切换

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/fsm_command` | `std_msgs/msg/Int32` | **下发状态切换命令**（1/2/3/4） |
| `/fsm_state` | `std_msgs/msg/Int32` | **读取当前 FSM 状态** |

`/fsm_command` 取值：

| 值 | 状态 | 说明 |
|----|------|------|
| `1` | HOME | 回零 |
| `2` | HOLD | 保持（等效急停/暂停） |
| `3` | **OCS2** | **MPC 跟踪目标位姿**（发送位姿指令前需处于此状态） |
| `4` | MOVEJ | 关节运动 |

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"
```

### 3.2 目标位姿话题（发送末端位姿指令）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_target` | `geometry_msgs/msg/Pose` | 左臂目标位姿（单臂机器人也用它） |
| `/left_target/stamped` | `geometry_msgs/msg/PoseStamped` | 左臂目标位姿，支持 TF 与 moveL 插值 |
| `/right_target` | `geometry_msgs/msg/Pose` | 右臂目标位姿（双臂模式） |
| `/right_target/stamped` | `geometry_msgs/msg/PoseStamped` | 右臂目标位姿，支持 TF 与 moveL 插值 |
| `/dual_target/stamped` | `nav_msgs/msg/Path` | 双臂同时设置：2~3 个位姿，`[left, right]` 或 `[left, right, body]` |
| `/target_path` | `nav_msgs/msg/Path` | 多点位姿路径（连续轨迹） |

- 建议外部节点**优先使用 `*_target/stamped`**：可指定坐标系、自动 TF 变换，且自带平滑插值。
- 普通 `*_target`（Pose）在 moveL 插值执行期间会被忽略（插值优先）。

#### 速度指令话题（末端速度控制）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_target/twist` | `geometry_msgs/msg/Twist` | 左臂末端速度指令（m/s、rad/s） |
| `/right_target/twist` | `geometry_msgs/msg/Twist` | 右臂末端速度指令（双臂模式） |
| `/left_target/relative` | `geometry_msgs/msg/TwistStamped` | 左臂一次相对位移 + moveL 插值 |
| `/right_target/relative` | `geometry_msgs/msg/TwistStamped` | 右臂一次相对位移 + moveL 插值 |

- 速度指令适合连续匀速/平滑运动；`*_target/relative` 适合单步相对位移。
- 安全机制：twist 发布全零（或 0.2s 无新消息）后机械臂自动停止。
- 前提：同样需要控制器处于 OCS2(3) 状态。

### 3.3 增量控制（手柄/键盘式）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/control_input` | `arms_ros2_control_msgs/msg/Inputs` | 增量控制：`x/y/z/roll/pitch/yaw` 为位移/转角增量，`target=1/2` 选择左/右臂，`hand_command` 控制夹爪 |

由 `arms_target_manager` 处理并转换为 `*_target` 发布。适合连续微调，**不是**绝对位姿指令。

### 3.4 反馈话题（读取）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_current_pose` | `geometry_msgs/msg/PoseStamped` | 左臂当前末端位姿 |
| `/right_current_pose` | `geometry_msgs/msg/PoseStamped` | 右臂当前末端位姿 |
| `/left_current_target` | `geometry_msgs/msg/PoseStamped` | 左臂当前目标位姿 |
| `/right_current_target` | `geometry_msgs/msg/PoseStamped` | 右臂当前目标位姿 |

### 3.5 夹爪控制（可选）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_gripper_controller/target_command` | `std_msgs/msg/Int32` | 左夹爪开关：`0` 闭合 / `1` 张开 |
| `/left_gripper_controller/target_percent` | `std_msgs/msg/Float64` | 左夹爪开合比例（0~1） |
| `/right_gripper_controller/target_command` | `std_msgs/msg/Int32` | 右夹爪开关：`0` 闭合 / `1` 张开 |
| `/right_gripper_controller/target_percent` | `std_msgs/msg/Float64` | 右夹爪开合比例（0~1） |

> 以上话题/服务/动作名称与类型以当前运行系统（`ros2 topic/service/action list`）为准，单臂模式仅保留左臂相关话题。

## 4. 子模块说明

- **arms_ros2_control** - 机械臂通用 ROS2 控制（含 `ocs2_arm_controller`、`arms_teleop` 等）；deb 可用 `arms-ros2-control-full`
- **ocs2_ros2** - OCS2 的 ROS2 版本（MPC 控制框架）
- **robot-descriptions-common** - 通用机器人组件（launch、公共描述等）
- **robot-descriptions-cvte** - CARM CVTE 描述仓库（`carm_d3_description` / `carm_a3_description`），始终源码
- **cvte_ros2_control** - CARM D3 硬件接口插件（`cvte_ros2_control/CarmHardwareInterface`），始终源码
