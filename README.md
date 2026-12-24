# CARM CVTE 机械臂 ROS2 部署工作空间

本仓库用于部署 CARM CVTE 机械臂的 ROS 2 工作空间，基于 OCS2 MPC 控制框架：

- **CARM D3**：双臂机器人，支持仿真与真机（`cvte_ros2_control` 硬件插件）
- **CARM A3**：六轴单臂机器人，当前仅支持仿真

本分支不包含主从拖动遥操作相关脚本或控制器。

## 前置条件

- 系统已安装 **ROS 2 Jazzy**
- **压缩包部署（推荐）**：一般不需要 Git / SSH；仅需能访问 ROS / apt 软件源
- **git clone 部署 / 开发**：需要能访问相关 GitHub 仓库，Git 建议 2.30+
- 真机需要 PC 与 CARM 控制器网络连通（默认控制器 IP `10.42.0.101/24`）
- 使用 RMW Zenoh 可避免局域网 DDS 消息污染，安装方式见文末「安装 RMW Zenoh C++」

---

# 一、快速部署（面向用户）

## 方式一：压缩包部署（推荐）

发布包由维护者生成，文件名形如 `cvte_deploy_ws_<时间>_<架构>[_nogit].zip`，已包含核心 deb 依赖缓存（`.deb_cache/`）以及 CVTE 描述/驱动源码。

```bash
# 1) 解压到目标目录（例如 ~/cvte-deploy-ws）
mkdir -p ~/cvte-deploy-ws
unzip cvte_deploy_ws_<时间>_<架构>[_nogit].zip -d ~/cvte-deploy-ws
cd ~/cvte-deploy-ws

# 2) 安装核心依赖 deb（从包内 .deb_cache/，需 sudo）
./release.sh --install

# 若压缩包未带 deb 或需要更新到更新版本：
# ./release.sh --download && ./release.sh --install
# 也可运行 ./release.sh 进入交互菜单，选择下载/安装/卸载 deb

# 3) 编译并启动
source /opt/ros/jazzy/setup.bash
./quick_start.sh
```

说明：

- 压缩包已包含 `src/robot-descriptions-cvte` 与 `src/cvte_ros2_control` 源码，**解压后无需再拉取源码即可编译**。
- 发布包中的核心模块（`ocs2_ros2` / `arms_ros2_control` / `robot-descriptions-common`）由 deb 提供，目录保留为空占位。
- 如需要**更新/拉取源码**：
  - 含 `.git` 的发布包可在联网环境下运行 `./init_repo.sh` → `5) 仅拉取/更新子模块`，选择源码版本后更新 CVTE 源码；默认不切换分支。
  - 不含 `.git` 的发布包（`*_nogit.zip`）不支持 `init_repo.sh`，需重新获取发布包，或改用下方「git clone 部署」。
- 如缺少 deb 或需更新，可运行 `./release.sh` 进入菜单完成下载/安装。
- 如需使用 RMW Zenoh：安装 `ros-jazzy-rmw-zenoh-cpp` 并在 `~/.bashrc` 设置 `export RMW_IMPLEMENTATION=rmw_zenoh_cpp`。

## 方式二：git clone 部署

适用于需要拉取/更新源码，或直接基于本分支开发的情况。

```bash
git clone -b cvte-d3 https://github.com/fiveages-sim/open-deploy-ws.git cvte-deploy-ws
cd cvte-deploy-ws
./init_repo.sh
source /opt/ros/jazzy/setup.bash
./quick_start.sh
```

`./init_repo.sh` 的初始化流程：

1. 逐模块选择 `ocs2_ros2` / `arms_ros2_control` / `robot-descriptions-common` 使用 **source（源码）** 还是 **deb**（默认 deb）。
   - 若全部选择源码安装：不会询问 deb 发布通道，只选择源码版本。
   - 若选择部分 deb：会询问 deb 发布通道（`conf` / `latest` / `pre-release`）及 arms 变体；同时选择源码版本。
2. 选择**源码子模块版本**（对 CVTE 源码及所有源码核心模块生效）：

| 选项 | 源码版本 | 说明 |
|------|----------|------|
| 1（默认） | 当前 gitmodules 指定的指针 | 使用主仓库记录的当前子模块提交，版本可复现 |
| 2 | conf 文件固定的 tag | 使用 `deb_versions.conf` 中各仓库固定的 tag（如 `v1.4.0` / `v1.6.0`）；无对应条目的 CVTE 仓库回退到当前指针 |
| 3 | 最新发布版 tag | 查询各仓库 GitHub Latest 稳定版 tag；无 release 的仓库回退到当前指针 |
| 4 | 最新分支源码 | 按 `.gitmodules` 的 `branch`（大部分为 `main`，`ocs2_ros2` 为 `ros2`）拉取分支最新提交；可选择是否切换到对应分支（默认不切换，保持 detached HEAD） |

3. 拉取/更新源码子模块、运行 `rosdep`、按选择安装核心 deb。

```bash
# 初始化完成后编译与启动
source /opt/ros/jazzy/setup.bash
./quick_start.sh
```

---

# 二、启动与使用（面向用户）

## 推荐：使用 `quick_start.sh`

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

**主菜单**（有历史启动时前 1~2 项为最近配置，回车直接重现）：

| 选项 | 说明 |
|------|------|
| 上次启动 / 另一次启动 | 直接重现最近一次/前一次的启动配置（含机型、仿真/真机、控制模式、控制器 IP） |
| `编译 (Build)` | `1) 仿真所需包` / `2) 真机所需包`；按入口包的依赖闭包自动编译，核心模块为 deb 时跳过，避免编译 ocs2 示例/raisim 等无关包 |
| `启动 (Launch)` | 选择机型后启动（见下） |

### 启动流程

1. **机型**：
   - `1) CARM D3 双臂`（默认）
   - `2) CARM A3 单臂`（仅仿真）
2. **CARM D3 运行模式**：`1) 仿真`（默认） / `2) 真机`
3. **真机控制模式**（仅真机）：
   - `1) mit`（默认）：位置 + 速度 + 力矩 + kp/kd
   - `2) pv`：位置 + 速度，厂家推荐的**首次安全启动模式**
   - `3) pf`：位置 / 力矩混合，不使用 kp/kd
4. **控制器 IP**（仅真机）：默认 `10.42.0.101`，可输入其他 IP 或主机名
5. 真机启动前会检查控制器连通性（ping 不通时会提示确认）

### 仿真启动

```bash
./quick_start.sh
# → 2) 启动 → 1) CARM D3 双臂 → 1) 仿真
# 或 → 2) 启动 → 2) CARM A3 单臂（仅仿真）
```

启动后可通过 FSM 状态切换（例如进入 OCS2 目标位姿跟踪）：

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"   # 1=HOME 2=HOLD 3=OCS2 4=MOVEJ
```

### 真机启动与安全提示

启动前确认控制器网络：

```bash
ping -c 1 10.42.0.101
```

- **首次连接真机建议先用 PV 模式**：确认连接正常、机械臂保持不动、`/joint_states` 正常更新后再切换 MIT。
- **MIT 首次调试建议降低 kp/kd**，确认方向与动作正常后再恢复默认值。
- 默认控制网络：控制器 `10.42.0.101/24`，PC 可设同网段静态 IP（如 `10.42.0.11`，网关 `10.42.0.1`）。
- 停止前先支撑好机械臂，并确认急停可用；默认停用行为 `disable` 会让伺服下使能。
- MIT 模式下可在运行中调整增益，例如：

```bash
ros2 param get /carm_d3_system left_joint_kp
ros2 param set /carm_d3_system left_joint_kp "[30.0,30.0,15.0,15.0,10.0,10.0,10.0]"
```

常用 `hardware_` 启动参数（详见 [cvte_ros2_control README](src/cvte_ros2_control/README.md)）：

| 启动参数 | 默认值 | 作用 |
|----------|--------|------|
| `hardware_carm_device_ip` | `10.42.0.101` | 控制器 IP 或主机名 |
| `hardware_arm_control_mode` | `mit` | 控制模式：`mit` / `pv` / `pf`，启动时指定，运行中不可切换 |
| `hardware_carm_joint_kp` | `100,100,50,50,20,20,20` | MIT 位置增益，支持 1 / 7 / 14 个值 |
| `hardware_carm_joint_kd` | `10,10,5,5,2,2,2` | MIT 阻尼，支持 1 / 7 / 14 个值 |
| `hardware_use_self_gripper` | `true` | 是否驱动自带夹爪 |
| `hardware_carm_deactivate_behavior` | `disable` | 正常停用硬件时的行为（`disable` 会下伺服使能，注意支撑机械臂） |

---

# 三、开发指南（面向开发者）

## 1. 仓库结构

```
cvte-deploy-ws/
├── init_repo.sh                  # 初始化 / source-deb 切换 / 子模块版本更新
├── quick_start.sh                # 日常编译与启动
├── release.sh                    # 现场 deb 安装 / 维护者发布打包
├── deb_versions.conf             # 核心 deb 版本与仓库映射（conf 通道固定 tag）
├── scripts/
│   ├── install_core_debs.sh      # 核心 deb 下载/安装
│   ├── uninstall_core_debs.sh    # 核心 deb 卸载
│   ├── lib_common.sh             # 公共函数
│   ├── lib_github.sh             # GitHub API / 下载
│   ├── lib_deb.sh                # deb 配置 / 下载 / 安装
│   └── lib_submodule.sh          # 子模块版本模式与安全更新
└── src/
    ├── robot-descriptions-cvte   # CVTE 描述（carm_d3_description / carm_a3_description），始终源码
    ├── cvte_ros2_control         # CARM D3 硬件接口插件，始终源码
    ├── arms_ros2_control         # 控制器 / 命令 / 硬件接口（deb 模式下可为空）
    ├── ocs2_ros2                 # OCS2 MPC 框架（deb 模式下可为空）
    └── robot-descriptions-common # 通用机器人组件（deb 模式下可为空）
```

核心 deb 安装顺序：`ocs2` → `robot-descriptions-common` → `arms-ros2-control-full`。

> `cvte_ros2_control` 与 `robot-descriptions-cvte` 没有 deb 发布，始终由 `src/` 下的源码编译；
> 发布 zip 会保留这两个子模块的源码。

### 子模块说明

- **arms_ros2_control** - 机械臂通用 ROS2 控制（含 `ocs2_arm_controller`、`arms_teleop` 等）；deb 可用 `arms-ros2-control-full`
- **ocs2_ros2** - OCS2 的 ROS2 版本（MPC 控制框架），`.gitmodules` 分支为 `ros2`
- **robot-descriptions-common** - 通用机器人组件（launch、公共描述等）
- **robot-descriptions-cvte** - CARM CVTE 描述仓库（`carm_d3_description` / `carm_a3_description`），始终源码
- **cvte_ros2_control** - CARM D3 硬件接口插件（`cvte_ros2_control/CarmHardwareInterface`），始终源码

## 2. `init_repo.sh` 菜单与子模块管理

```bash
./init_repo.sh
```

| 选项 | 说明 |
|------|------|
| 1) 初始化 | 逐模块选择 source/deb；按需选择 deb 发布通道与源码版本；拉取 CVTE 源码子模块、运行 rosdep、安装所选核心 deb |
| 2) 切换 | 核心模块源码 ↔ deb（会清理冲突目录或卸载 deb）；CVTE 子模块不受影响；目标为 source 时可选择源码版本 |
| 3) 仅安装/更新核心 deb | 只下载/安装核心 deb，不拉 Git 子模块 |
| 4) 卸载核心 deb | 先检测并提示已安装的 ocs2 / common / arms(-full)，再选择要卸载的包 |
| 5) 仅拉取/更新子模块 | 按已安装 deb 跳过对应核心子模块，仅拉取/更新源码子模块；可选择源码版本，并在「最新分支源码」模式下选择是否切换到 `.gitmodules` 指定分支（默认不切换） |
| 6) 仅运行 rosdep | 仅对源码子模块路径运行 rosdep |

### deb 发布通道与 arms 变体

初始化/切换选择 deb 时才会询问 deb 发布通道：

- `conf`（默认）：按 `deb_versions.conf` 固定 tag 下载（直接拼接 releases/download URL，不查 GitHub API）
- `latest`：GitHub Latest 稳定版
- `pre-release`：各仓库 pre-release 浮动标签

arms deb 变体（full / standard）：

- 通道为 `latest` / `pre-release` 时询问安装 `ros-jazzy-arms-ros2-control-full`（默认）还是 `ros-jazzy-arms-ros2-control`（标准包）。
- 通道为 `conf` 时，读取 `deb_versions.conf` 中 arms 行的变体并提示确认/切换（切换仅本次运行生效，不改配置文件）。

### 源码版本模式（不再绑定固定 tag）

无论是初始化、切换为 source，还是「仅拉取/更新子模块」，源码子模块均可选择以下版本：

1. **当前 gitmodules 指定的指针**：主仓库当前记录的 gitlink 提交，完全可复现；
2. **conf 文件固定的 tag**：`deb_versions.conf` 中对应仓库的固定 tag，CVTE 仓库无条目时回退当前指针；
3. **最新发布版 tag**：GitHub Latest 稳定版 tag，无 release 的仓库回退当前指针；
4. **最新分支源码**：按 `.gitmodules` 分支（`main` / `ros2`）拉取分支最新提交。可可选切换为本地分支（默认不切换，保持 detached HEAD）。

覆盖方式：`init_repo.sh` 中对应选项即可选择；`quick_start.sh` 只负责编译启动，不拉取子模块。

**子模块更新安全说明**：固定版本模式（指针 / tag）以 detached HEAD 精确检出，不会移动本地分支；本地修改会先 `git stash` 暂存、更新成功后恢复，绝不会 `reset --hard` 清空你的改动，也不会改动工作空间自身所在的分支。

> 注意：`arms` deb 依赖 `ocs2` / `robot-descriptions-common` deb。把 `ocs2` 或 `common` 切到 source 时，`apt` 可能连带卸载 `arms-ros2-control-full`；建议同时把 `arms` 也切到 source，或者之后重新安装 `arms` deb。

**推荐开发起步（核心用 deb，只编 CVTE 源码）：**

```bash
./init_repo.sh                    # 核心模块 deb，按需选择 deb 通道与源码版本
source /opt/ros/jazzy/setup.bash
./quick_start.sh                  # 1) 编译 → 2) 真机所需包
```

若要改 `arms` / `ocs2` 源码：在 `init_repo.sh` 选项 2 或重新初始化时将对应模块切到 **source**，再编译。

## 3. 手动编译与手动启动

### 依赖安装与手动编译

```bash
cd ~/cvte-deploy-ws
source /opt/ros/jazzy/setup.bash
rosdep install --from-paths src --ignore-src -r -y

# 仿真所需入口包（核心模块由 deb 提供时仅编 CVTE 描述/驱动）
colcon build --packages-up-to   carm_d3_description carm_a3_description   --symlink-install

# 真机所需入口包（显式包含 CVTE 硬件驱动）
colcon build --packages-up-to   cvte_ros2_control carm_d3_description carm_a3_description   --symlink-install
```

编译范围由入口包的依赖闭包自动决定：只编译所需核心源码包及 CVTE 源码，不会编译 `ocs2_ros2` 中的示例、raisim 等无关包。

### 手动启动仿真

```bash
source ~/cvte-deploy-ws/install/setup.bash

# 模型可视化
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_d3
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_a3

# CARM D3 双臂仿真控制
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=mock_components

# CARM A3 单臂仿真控制
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_a3 hardware:=mock_components
```

### 手动启动真机

```bash
source ~/cvte-deploy-ws/install/setup.bash

# 安全启动（PV，首次建议）
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=pv

# 日常 MIT 模式
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=mit
```

其他控制模式：`hardware_arm_control_mode:=pf`。

## 4. 发布压缩包（维护者）

在开发机上生成可发给现场的 zip（在临时目录打包，**不改动当前工作区**）：

```bash
# 含 .git（现场可 git pull / init_repo 更新脚本与保留源码；体积较大）
./release.sh --package

# 不含 .git（纯快照，体积更小；需指定架构）
./release.sh --package-no-git --arch amd64
./release.sh --package-no-git --arch arm64
```

也可交互式运行 `./release.sh`：

- **1) 下载 deb 依赖包**：按发布通道获取到 `.deb_cache/`；若缓存已含匹配版本的 deb 则直接复用
- **2) 安装 deb 依赖包**：从 `.deb_cache/` 安装（需 sudo）
- **3) 一键卸载 deb**：按安装逆序卸载（需 sudo）
- **4) 发布打包 zip（含 .git）**：选择 deb 通道后打包
- **5) 发布打包 zip（不含 .git，体积更小）**：选择架构与 deb 通道后打包

发布包会：

1. 保留 `src/robot-descriptions-cvte` 与 `src/cvte_ros2_control` 源码；其余核心子模块改为占位（由 deb 提供）
2. 下载目标架构核心 deb 到 `.deb_cache/`（已有匹配缓存则复用）
3. 输出到 `dist/cvte_deploy_ws_<时间>_<架构>[_nogit].zip`

打包参数补充：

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
- `--update-submodules` 会在打包前拉取保留子模块的默认分支最新提交（默认使用当前已检出版本）；更新已保留源码子模块也可在解压含 `.git` 的包后执行 `./init_repo.sh` → `5) 仅拉取/更新子模块`。

## 5. 常见问题

- 子模块克隆/更新失败：确认可访问 GitHub 相关私有仓库；如使用 HTTPS 可能需要配置凭据或改用 SSH，也可检查网络/代理。
- 拉取后仍停留在旧 tag：`init_repo.sh` → `5) 仅拉取/更新子模块`，源码版本选择 `4) 最新分支源码`；如需在子模块内开发，再选择切换到对应分支。
- 若 `install/` 中残留旧源码包遮挡系统 deb 插件：删除对应安装目录后重新 `source /opt/ros/jazzy/setup.bash` 与 workspace `install/setup.bash`。
- 真机连接不上：先确认机械臂已上电、PC 与控制器同网段（`10.42.0.101/24`）、能 `ping` 通，且防火墙没有拦截 WebSocket 端口（默认 `8090`）。
- GitHub API 限流：可设置 `GH_TOKEN` / `GITHUB_TOKEN` 或使用 `conf` 通道（固定 tag 直接下载，不查 API）。

---

# 四、外部控制接口（话题 / 服务）

本文档说明外部 ROS2 节点如何向机械臂发送**末端位姿指令**、切换 **FSM 状态**，以及可用的反馈接口。

**控制链路概述**：外部节点把目标位姿发布到目标话题，控制器内的 `PoseBasedReferenceManager` 订阅后将其转换为 OCS2 MPC 的目标轨迹执行。**前提：控制器必须处于 OCS2(3) 状态**，才会跟踪目标位姿。

> 坐标系：CARM D3 基坐标系为 `base_link`；左臂末端 `left_eef`、右臂末端 `right_eef`。单臂 A3 末端为 `eef`。

## FSM 状态切换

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

## 目标位姿话题（发送末端位姿指令）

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

### 速度指令话题（末端速度控制）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_target/twist` | `geometry_msgs/msg/Twist` | 左臂末端速度指令（m/s、rad/s） |
| `/right_target/twist` | `geometry_msgs/msg/Twist` | 右臂末端速度指令（双臂模式） |
| `/left_target/relative` | `geometry_msgs/msg/TwistStamped` | 左臂一次相对位移 + moveL 插值 |
| `/right_target/relative` | `geometry_msgs/msg/TwistStamped` | 右臂一次相对位移 + moveL 插值 |

- 速度指令适合连续匀速/平滑运动；`*_target/relative` 适合单步相对位移。
- 安全机制：twist 发布全零（或 0.2s 无新消息）后机械臂自动停止。
- 前提：同样需要控制器处于 OCS2(3) 状态。

## 增量控制（手柄/键盘式）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/control_input` | `arms_ros2_control_msgs/msg/Inputs` | 增量控制：`x/y/z/roll/pitch/yaw` 为位移/转角增量，`target=1/2` 选择左/右臂，`hand_command` 控制夹爪 |

由 `arms_target_manager` 处理并转换为 `*_target` 发布。适合连续微调，**不是**绝对位姿指令。

## 反馈话题（读取）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_current_pose` | `geometry_msgs/msg/PoseStamped` | 左臂当前末端位姿 |
| `/right_current_pose` | `geometry_msgs/msg/PoseStamped` | 右臂当前末端位姿 |
| `/left_current_target` | `geometry_msgs/msg/PoseStamped` | 左臂当前目标位姿 |
| `/right_current_target` | `geometry_msgs/msg/PoseStamped` | 右臂当前目标位姿 |

## 夹爪控制（可选）

| 话题 | 消息类型 | 作用 |
|------|----------|------|
| `/left_gripper_controller/target_command` | `std_msgs/msg/Int32` | 左夹爪开关：`0` 闭合 / `1` 张开 |
| `/left_gripper_controller/target_percent` | `std_msgs/msg/Float64` | 左夹爪开合比例（0~1） |
| `/right_gripper_controller/target_command` | `std_msgs/msg/Int32` | 右夹爪开关：`0` 闭合 / `1` 张开 |
| `/right_gripper_controller/target_percent` | `std_msgs/msg/Float64` | 右夹爪开合比例（0~1） |

> 以上话题/服务/动作名称与类型以当前运行系统（`ros2 topic/service/action list`）为准，单臂模式仅保留左臂相关话题。

---

# 五、安装 RMW Zenoh C++

部署机器需要使用 RMW Zenoh，以避免使用 DDS 时被局域网内设备污染消息。

```bash
sudo apt install ros-jazzy-rmw-zenoh-cpp
```

在 `~/.bashrc` 中加入：

```bash
export RMW_IMPLEMENTATION=rmw_zenoh_cpp
```

- 如需临时取消 Zenoh（恢复默认 DDS），在当前终端执行 `unset RMW_IMPLEMENTATION`。
- 如需永久取消，从 `~/.bashrc` 中删除 `export RMW_IMPLEMENTATION=rmw_zenoh_cpp` 那一行。
- 后续在使用 `robot-descriptions-common` 中的 `launch` 文件启动时，会自动拉起一个 zenoh 路由。
