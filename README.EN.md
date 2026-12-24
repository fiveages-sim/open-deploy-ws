# CARM CVTE Manipulator ROS 2 Deployment Workspace

This repository deploys the CARM CVTE manipulators in a ROS 2 workspace built on the OCS2 MPC control framework:

- **CARM D3**: dual-arm robot, supporting simulation and real hardware (via the `cvte_ros2_control` hardware plugin).
- **CARM A3**: six-axis single arm, currently simulation only.

This branch does not include master-slave drag teleoperation scripts or controllers.

### Prerequisites
- ROS 2 Jazzy installed
- **Quick deployment (release zip)**: usually no Git / SSH required
- **Development (git clone)**: access to the related GitHub private repositories; Git 2.30+ recommended
- Real hardware requires the PC to reach the CARM controller (default controller IP `10.42.0.101/24`)

## Three core scripts

| Script | Purpose |
|--------|---------|
| [`init_repo.sh`](init_repo.sh) | **Initialize**: per-module source/deb selection, submodules, core deb install/switch/uninstall, rosdep |
| [`quick_start.sh`](quick_start.sh) | **Daily build and launch**: compile CVTE description/driver packages, launch CARM D3 simulation/real hardware and CARM A3 simulation |
| [`release.sh`](release.sh) | **Release and field debs**: download/install/uninstall core debs; maintainers package release zips (with/without `.git`) |

Helpers: [scripts/install_core_debs.sh](scripts/install_core_debs.sh), [scripts/uninstall_core_debs.sh](scripts/uninstall_core_debs.sh), shared libraries [scripts/lib_common.sh](scripts/lib_common.sh) / [scripts/lib_deb.sh](scripts/lib_deb.sh) / [scripts/lib_github.sh](scripts/lib_github.sh) / [scripts/lib_submodule.sh](scripts/lib_submodule.sh); version mapping in [deb_versions.conf](deb_versions.conf).

Core deb install order: `ocs2` → `robot-descriptions-common` → `arms-ros2-control-full`.

> `cvte_ros2_control` and `robot-descriptions-cvte` have no deb releases and are always built from source under `src/`.
> Release zips keep the source of these two submodules.

---

## A. Quick deployment (recommended for the field)

Unzip-and-run: the release package already includes (or can download) the core debs; install them, build the CVTE source packages, and launch.

```bash
# 1) Unzip the release zip, e.g. to ~/cvte-deploy-ws
cd ~/cvte-deploy-ws

# 2) Install core debs (requires sudo; works offline if .deb_cache/ is included)
./release.sh --install
# If debs are missing or need an update:
# ./release.sh --download && ./release.sh --install

# 3) Build and launch
source /opt/ros/jazzy/setup.bash
./quick_start.sh
# → 1) Build → 2) Real-hardware packages (including cvte_ros2_control)
# → 2) Launch → CARM D3 dual-arm / simulation or real hardware
```

You can also run `./release.sh` for the interactive menu (download / install / uninstall debs).

Optional: install RMW Zenoh (see "Install RMW Zenoh C++" below).

### A.1 Daily control: `quick_start.sh` (OCS2 MPC)

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

**Main menu** (when launch history exists, the first 1–2 items reproduce previous configurations):

| Option | Description |
|--------|-------------|
| `1) Last launch` / `2) Previous launch` | Reproduce the most recent/previous configuration (robot, sim/real, control mode, controller IP) |
| `Build` | Per-scenario build: `1) Simulation packages` / `2) Real-hardware packages` (adds `cvte_ros2_control`). **Decided by whether real source exists under `src/`**: source is built (and overlays a deb if both exist); empty module dirs mean the deb provides it |
| `Launch` | Select robot and launch (see below) |

**Launch flow**:

1. **Robot**:
   - `1) CARM D3 dual-arm` (default)
   - `2) CARM A3 single-arm` (simulation only)
2. **CARM D3 mode**: `1) Simulation` (default) / `2) Real hardware`
3. **Real-hardware control mode**:
   - `1) mit` (default): position + velocity + effort + kp/kd
   - `2) pv`: position + velocity; vendor-recommended safe bring-up mode
   - `3) pf`: hybrid position/force; does not use kp/kd
4. **Controller IP** (real only): default `10.42.0.101`; any IP or hostname is accepted
5. Connectivity is checked with ping before real-hardware launch; you will be prompted to continue if unreachable

Equivalent commands (CARM D3 dual-arm real hardware, MIT):

```bash
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=mit
```

```bash
# Simulation (mock_components)
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=mock_components

# Safe bring-up mode (PV)
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=pv

# CARM A3 single-arm simulation
ros2 launch ocs2_arm_controller demo.launch.py robot:=carm_a3 hardware:=mock_components
```

Control the FSM after launch:

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"   # 1=HOME 2=HOLD 3=OCS2 4=MOVEJ
```

### A.2 Real-hardware parameters and safety

Common `hardware_` arguments (see the [cvte_ros2_control README](src/cvte_ros2_control/README.md)):

| Argument | Default | Description |
|----------|---------|-------------|
| `hardware_carm_device_ip` | `10.42.0.101` | Controller IP or hostname |
| `hardware_arm_control_mode` | `mit` | `mit` / `pv` / `pf`; fixed at launch time |
| `hardware_carm_joint_kp` | `100,100,50,50,20,20,20` | MIT position gains; 1 / 7 / 14 values supported |
| `hardware_carm_joint_kd` | `10,10,5,5,2,2,2` | MIT damping; 1 / 7 / 14 values supported |
| `hardware_use_self_gripper` | `true` | Drive the built-in grippers |
| `hardware_carm_deactivate_behavior` | `disable` | Behavior on normal deactivation (`disable` powers off servos; support the arm first) |

- **Use PV mode for the first real-hardware connection.** Verify the connection, that the arm holds position, and that `/joint_states` updates before switching to MIT.
- **Lower kp/kd for the first MIT attempt**, verify directions and motion, then restore defaults.
- Default control network: controller `10.42.0.101/24`; a PC static IP such as `10.42.0.11` (gateway `10.42.0.1`) works.
- Support the arm and keep the E-stop within reach before stopping; the default deactivation behavior disables the servos.
- MIT gains can be changed at runtime:

```bash
ros2 param get /carm_d3_system left_joint_kp
ros2 param set /carm_d3_system left_joint_kp "[30.0,30.0,15.0,15.0,10.0,10.0,10.0]"
```

---

## B. Development (git clone)

### 1. Clone

```bash
cd ~
git clone -b cvte-deploy-ws https://github.com/fiveages-sim/open-deploy-ws.git cvte-deploy-ws
cd ~/cvte-deploy-ws
```

### 2. Initialize (`init_repo.sh`)

```bash
./init_repo.sh
```

| Option | Description |
|--------|-------------|
| 1) Initialize | Per-module source/deb; **ocs2/arms/common default to deb** or choose source; pulls CVTE source submodules, installs debs, runs rosdep |
| 2) Switch | Core module source ↔ deb (clears conflicting dirs or uninstalls debs); CVTE submodules are untouched |
| 3) Deb only | Install/update core debs without pulling git submodules |
| 4) Uninstall debs | Detect installed ocs2 / common / arms(-full) and select packages to remove |
| 5) Submodules only | Skip core submodules whose deb is installed; pull CVTE source submodules etc. |
| 6) rosdep | Run rosdep only for source submodule paths |

Initialization also prompts for a **deb channel**: `1) conf` (default) / `2) latest` / `3) pre-release` (see [deb_versions.conf](deb_versions.conf)).

**arms deb variants (full / standard)**:
- For `latest` / `pre-release`, arms=deb prompts for `ros-jazzy-arms-ros2-control-full` (default) or `ros-jazzy-arms-ros2-control` (standard).
- For `conf`, the arms row in `deb_versions.conf` determines the variant and asks whether to switch for this run only.

**Modules**:

| Module | Path | Deb package | Default |
|--------|------|-------------|---------|
| ocs2 | `src/ocs2_ros2` | `ros-jazzy-ocs2` | deb |
| arms | `src/arms_ros2_control` | `ros-jazzy-arms-ros2-control-full` | deb |
| common | `src/robot-descriptions-common` | `ros-jazzy-robot-descriptions-common` | deb |
| CVTE driver | `src/cvte_ros2_control` | none (source) | always source |
| CVTE description | `src/robot-descriptions-cvte` | none (source) | always source |

**Submodule safety**: `init_repo.sh` only fast-forwards submodules on their current branch, never switches branches. Local changes are stashed and restored around the update; nothing is discarded, and the workspace branch is never modified.

**Recommended starting point (core debs + build CVTE source only):**

```bash
./init_repo.sh                    # choose deb for ocs2/arms/common
source /opt/ros/jazzy/setup.bash
./quick_start.sh                  # 1) Build → 2) Real-hardware packages
```

To modify `arms` / `ocs2` source, switch those modules to **source** (option 2 or re-run initialization) and build.

> Note: the `arms` deb depends on the `ocs2` / `robot-descriptions-common` debs. Switching `ocs2` or `common` to source may make `apt` remove `arms-ros2-control-full` as a dependency; switch `arms` to source too, or reinstall the `arms` deb afterward.

### 3. Update submodules

```bash
# Update CVTE description / driver (common in deb mode)
git submodule update --remote src/robot-descriptions-cvte src/cvte_ros2_control

# If arms etc. are source:
# git submodule update --remote
```

### Directory layout

```
cvte-deploy-ws/
├── init_repo.sh                  # initialize / source-deb switch
├── quick_start.sh                # build and launch
├── release.sh                    # field deb install / maintainer packaging
├── deb_versions.conf             # core deb versions and repositories
├── scripts/
│   ├── install_core_debs.sh      # download/install core debs
│   ├── uninstall_core_debs.sh    # uninstall core debs
│   ├── lib_common.sh             # common helpers
│   ├── lib_github.sh             # GitHub API / downloads
│   ├── lib_deb.sh                # deb config / download / install
│   └── lib_submodule.sh          # safe submodule updates
└── src/
    ├── robot-descriptions-cvte   # CVTE descriptions (carm_d3_description / carm_a3_description), always source
    ├── cvte_ros2_control         # CARM D3 hardware interface plugin, always source
    ├── arms_ros2_control         # controllers / commands / hardware interfaces (empty when deb is used)
    ├── ocs2_ros2                 # OCS2 MPC framework (empty when deb is used)
    └── robot-descriptions-common # shared robot components (empty when deb is used)
```

### Troubleshooting
- Submodule clone/update failures: confirm access to the GitHub private repositories; HTTPS may require credentials or switching to SSH.
- Network issues: retry or use a proxy.
- Stale `install/` packages masking deb plugins: remove the stale install directory, then re-source `/opt/ros/jazzy/setup.bash` and the workspace `install/setup.bash`.
- Cannot reach real hardware: check power, PC/controller subnet (`10.42.0.101/24`), ping, and that WebSocket port `8090` is not blocked.

---

## C. Maintainers: release packaging (`release.sh`)

Generate a field-ready zip on the development machine (packaging happens in a temporary directory and does **not** modify the current workspace):

```bash
# With .git (the field machine can git pull script updates; larger)
./release.sh --package

# Without .git (plain snapshot, smaller; arch is required)
./release.sh --package-no-git --arch amd64
./release.sh --package-no-git --arch arm64
```

The interactive `./release.sh` menu provides:
- **1) Download debs**: fetch into `.deb_cache/` per `deb_versions.conf`; matching cached debs are reused
- **2) Install debs**: install from `.deb_cache/` (requires sudo)
- **3) Uninstall debs**: reverse install order (requires sudo)
- **4) Package zip (with .git)** / **5) Package zip (without .git, smaller)**

The release package will:
1. Keep `src/robot-descriptions-cvte` and `src/cvte_ros2_control` source; replace the other core submodules with placeholders (provided by debs)
2. Download the latest core debs for the target architecture into `.deb_cache/` (reusing matching cache)
3. Output `dist/cvte_deploy_ws_<time>_<arch>[_nogit].zip`

### Packaging options

```bash
./release.sh --download --channel conf
./release.sh --install
./release.sh --uninstall
./release.sh --package --channel latest --update-submodules
./release.sh --package-no-git --arch arm64 --channel pre-release
./release.sh --list
```

- With a non-conf channel, the tag in the packaged `deb_versions.conf` is rewritten to that channel.
- Release debs are downloaded from `github.com` direct links first; if a direct download is unavailable/fails, the script falls back to the GitHub API asset endpoint.
- To update the retained source submodules on a machine with the .git zip:

```bash
git pull --ff-only
git submodule update --init -- src/robot-descriptions-cvte src/cvte_ros2_control
```

---

## 1. Install RMW Zenoh C++

Use RMW Zenoh on deployment machines to prevent DDS cross-talk from other devices on the LAN.

* Install
  ```bash
  sudo apt install ros-jazzy-rmw-zenoh-cpp
  ```
* Shell configuration
  ```bash
  export RMW_IMPLEMENTATION=rmw_zenoh_cpp
  ```
* Temporarily disable Zenoh (back to default DDS) in the current shell:
  ```bash
  unset RMW_IMPLEMENTATION
  ```
* Permanently: remove the `export RMW_IMPLEMENTATION=rmw_zenoh_cpp` line from `~/.bashrc`
* Launch files from `robot-descriptions-common` start a zenoh router automatically

## 2. Build and simulation validation

### 2.1 Dependencies

```bash
cd ~/cvte-deploy-ws
source /opt/ros/jazzy/setup.bash
rosdep install --from-paths src --ignore-src -r -y
```

### 2.2 Build (recommended: `quick_start.sh`)

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

- Select **`1) Build`**
  - **`1) Simulation packages`**: CVTE description and any source core modules (`carm_d3_description` has an `exec_depend` on `cvte_ros2_control`, so `--packages-up-to` still builds the driver)
  - **`2) Real-hardware packages`**: explicitly adds `cvte_ros2_control` on top of the simulation set

> The build scope is auto-detected from real `package.xml` files under `src/`:
> - Core module as **source** → built even if a deb is installed;
> - Core module as **deb** (dir cleared) → skipped, provided by the deb;
> - `cvte_ros2_control` and `robot-descriptions-cvte` are always source and always built.

### 2.3 Simulation

Visualize:

```bash
source ~/cvte-deploy-ws/install/setup.bash
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_d3
# Single-arm A3:
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_a3
```

Launch control via `./quick_start.sh` → `2) Launch` → `1) CARM D3 dual-arm` → `1) Simulation`.

Manual equivalents:

```bash
source ~/cvte-deploy-ws/install/setup.bash
# CARM D3 dual-arm
ros2 launch ocs2_arm_controller demo.launch.py robot:=carm_d3 type:=dual hardware:=mock_components
# CARM A3 single-arm
ros2 launch ocs2_arm_controller demo.launch.py robot:=carm_a3 hardware:=mock_components
```

### 2.4 Real hardware

First verify the controller network:

```bash
ping -c 1 10.42.0.101
```

If unreachable, check power, cabling, and the PC subnet (controller default `10.42.0.101/24`).

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

Select `2) Launch` → `1) CARM D3 dual-arm` → `2) Real hardware` → control mode (`2) pv` recommended first) → controller IP.

Manual equivalents:

```bash
source ~/cvte-deploy-ws/install/setup.bash
# Safe bring-up (PV)
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=pv
# Daily MIT
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=mit
```

## 3. External control interfaces

External nodes publish target poses into target topics; the controller's `PoseBasedReferenceManager` converts them into OCS2 MPC target trajectories. **The controller must be in OCS2 (3) state** to track target poses.

> Frames: CARM D3 base frame `base_link`; left/right end effectors `left_eef` / `right_eef`. A3 end effector `eef`.

### 3.1 FSM state switching

| Topic | Type | Purpose |
|-------|------|---------|
| `/fsm_command` | `std_msgs/msg/Int32` | Send state command (1/2/3/4) |
| `/fsm_state` | `std_msgs/msg/Int32` | Read current FSM state |

| Value | State | Description |
|-------|-------|-------------|
| `1` | HOME | Return home |
| `2` | HOLD | Hold (pause) |
| `3` | **OCS2** | **MPC tracks target poses** (required before pose commands) |
| `4` | MOVEJ | Joint motion |

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"
```

### 3.2 Target pose topics

| Topic | Type | Purpose |
|-------|------|---------|
| `/left_target` | `geometry_msgs/msg/Pose` | Left-arm target pose (also used for single arm) |
| `/left_target/stamped` | `geometry_msgs/msg/PoseStamped` | Left-arm target with TF and moveL interpolation |
| `/right_target` | `geometry_msgs/msg/Pose` | Right-arm target pose (dual-arm) |
| `/right_target/stamped` | `geometry_msgs/msg/PoseStamped` | Right-arm target with TF and moveL interpolation |
| `/dual_target/stamped` | `nav_msgs/msg/Path` | Both arms at once: 2–3 poses, `[left, right]` or `[left, right, body]` |
| `/target_path` | `nav_msgs/msg/Path` | Multi-point pose path (continuous trajectory) |

Prefer `*_target/stamped`: it supports frames, TF conversion, and smooth interpolation. Plain `*_target` (Pose) is ignored while moveL interpolation is active.

#### Velocity topics

| Topic | Type | Purpose |
|-------|------|---------|
| `/left_target/twist` | `geometry_msgs/msg/Twist` | Left end-effector velocity (m/s, rad/s) |
| `/right_target/twist` | `geometry_msgs/msg/Twist` | Right end-effector velocity (dual-arm) |
| `/left_target/relative` | `geometry_msgs/msg/TwistStamped` | Left single relative move + moveL interpolation |
| `/right_target/relative` | `geometry_msgs/msg/TwistStamped` | Right single relative move + moveL interpolation |

- Velocity commands suit continuous/smooth motion; `*_target/relative` suits one-shot relative moves.
- Safety: publishing all-zero twist (or 0.2 s without a new message) stops the arm.
- Requires OCS2 (3) state.

### 3.3 Incremental control (joystick/keyboard style)

| Topic | Type | Purpose |
|-------|------|---------|
| `/control_input` | `arms_ros2_control_msgs/msg/Inputs` | Incremental deltas `x/y/z/roll/pitch/yaw`; `target=1/2` selects left/right arm; `hand_command` controls grippers |

Processed by `arms_target_manager` into `*_target`. Intended for small continuous adjustments, not absolute poses.

### 3.4 Feedback topics

| Topic | Type | Purpose |
|-------|------|---------|
| `/left_current_pose` | `geometry_msgs/msg/PoseStamped` | Current left end-effector pose |
| `/right_current_pose` | `geometry_msgs/msg/PoseStamped` | Current right end-effector pose |
| `/left_current_target` | `geometry_msgs/msg/PoseStamped` | Current left target pose |
| `/right_current_target` | `geometry_msgs/msg/PoseStamped` | Current right target pose |

### 3.5 Gripper control (optional)

| Topic | Type | Purpose |
|-------|------|---------|
| `/left_gripper_controller/target_command` | `std_msgs/msg/Int32` | Left gripper: `0` close / `1` open |
| `/left_gripper_controller/target_percent` | `std_msgs/msg/Float64` | Left gripper opening ratio (0–1) |
| `/right_gripper_controller/target_command` | `std_msgs/msg/Int32` | Right gripper: `0` close / `1` open |
| `/right_gripper_controller/target_percent` | `std_msgs/msg/Float64` | Right gripper opening ratio (0–1) |

> Names and types above follow the running system (`ros2 topic/service/action list`); single-arm mode keeps only the left-arm topics.

## 4. Submodules

- **arms_ros2_control** – generic robot control (`ocs2_arm_controller`, `arms_teleop`, etc.); deb: `arms-ros2-control-full`
- **ocs2_ros2** – OCS2 ROS 2 port (MPC framework)
- **robot-descriptions-common** – shared components (launch files, common descriptions, etc.)
- **robot-descriptions-cvte** – CARM CVTE descriptions (`carm_d3_description` / `carm_a3_description`), always source
- **cvte_ros2_control** – CARM D3 hardware interface plugin (`cvte_ros2_control/CarmHardwareInterface`), always source
