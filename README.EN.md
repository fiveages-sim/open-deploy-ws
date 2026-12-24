# CARM CVTE Robotic Arm ROS 2 Deployment Workspace

This repository deploys the CARM CVTE robotic arm ROS 2 workspace based on the OCS2 MPC control framework:

- **CARM D3**: dual-arm robot, supports simulation and real hardware (`cvte_ros2_control` hardware plugin)
- **CARM A3**: six-axis single-arm robot, currently simulation only

This branch does not include master-slave teleoperation scripts or controllers.

## Prerequisites

- **ROS 2 Jazzy** installed
- **Release zip deployment (recommended)**: no Git / SSH required; only access to ROS / apt repositories is needed
- **git clone deployment / development**: access to the relevant GitHub repositories is required; Git 2.30+ recommended
- Real hardware requires network connectivity to the CARM controller (default controller IP `10.42.0.101/24`)
- RMW Zenoh is recommended to avoid DDS message pollution on the LAN; see "Install RMW Zenoh C++" at the end

---

# 1. Quick Deployment (For Users)

## Option A: Release zip (recommended)

Release packages are produced by maintainers and named like `cvte_deploy_ws_<time>_<arch>[_nogit].zip`. They contain the core deb cache (`.deb_cache/`) and the CVTE description/driver sources.

```bash
# 1) Unzip to the target directory (e.g. ~/cvte-deploy-ws)
mkdir -p ~/cvte-deploy-ws
unzip cvte_deploy_ws_<time>_<arch>[_nogit].zip -d ~/cvte-deploy-ws
cd ~/cvte-deploy-ws

# 2) Install core dependency debs from .deb_cache/ (requires sudo)
./release.sh --install

# If the zip has no debs or you need updated ones:
# ./release.sh --download && ./release.sh --install
# Or run ./release.sh for the interactive download / install / uninstall menu

# 3) Build and launch
source /opt/ros/jazzy/setup.bash
./quick_start.sh
```

Notes:

- The zip already contains `src/robot-descriptions-cvte` and `src/cvte_ros2_control` sources, so **no source fetching is needed before building**.
- Core modules (`ocs2_ros2` / `arms_ros2_control` / `robot-descriptions-common`) are provided by debs; their directories remain as empty placeholders.
- To **update/fetch sources**:
  - A package that includes `.git` can run `./init_repo.sh` → `5) 仅拉取/更新子模块` ("pull/update submodules only") while online, select a source version, and update the CVTE sources; branch switching is off by default.
  - A package without `.git` (`*_nogit.zip`) does not support `init_repo.sh`; fetch a new release zip or use the "git clone deployment" option below.
- If debs are missing or need updating, run `./release.sh` and use its menu to download/install.
- To use RMW Zenoh: install `ros-jazzy-rmw-zenoh-cpp` and set `export RMW_IMPLEMENTATION=rmw_zenoh_cpp` in `~/.bashrc`.

## Option B: git clone deployment

Suitable when you need to fetch/update sources or develop against this branch.

```bash
git clone -b cvte-d3 https://github.com/fiveages-sim/open-deploy-ws.git cvte-deploy-ws
cd cvte-deploy-ws
./init_repo.sh
source /opt/ros/jazzy/setup.bash
./quick_start.sh
```

`./init_repo.sh` workflow:

1. For each of `ocs2_ros2` / `arms_ros2_control` / `robot-descriptions-common`, choose **source** or **deb** (default deb).
   - If all core modules are source: no deb release channel is asked; only the source version is selected.
   - If some modules are deb: choose the deb release channel (`conf` / `latest` / `pre-release`) and arms variant, plus the source version.
2. Choose the **source submodule version** (applies to CVTE sources and all source core modules):

| Option | Source version | Description |
|--------|----------------|-------------|
| 1 (default) | Current gitmodules pointer | Use the submodule commit recorded by the superproject; reproducible |
| 2 | Fixed tag from conf file | Use each repository's fixed tag in `deb_versions.conf` (e.g. `v1.4.0` / `v1.6.0`); CVTE repos without an entry fall back to the pointer |
| 3 | Latest release tag | Query each repository's GitHub Latest stable tag; repositories without releases fall back to the pointer |
| 4 | Latest branch source | Fetch the latest commit of the branch configured in `.gitmodules` (mostly `main`; `ocs2_ros2` uses `ros2`); optionally check out the branch (default: stay on detached HEAD) |

3. Initialize/update source submodules, run `rosdep`, and install the selected core debs.

```bash
# After initialization: build and launch
source /opt/ros/jazzy/setup.bash
./quick_start.sh
```

---

# 2. Launch and Usage (For Users)

## Recommended: `quick_start.sh`

```bash
cd ~/cvte-deploy-ws
./quick_start.sh
```

**Main menu** (when launch history exists, the first 1–2 items are recent configurations; Enter reuses them):

| Option | Description |
|--------|-------------|
| Previous launch / another launch | Reuse the latest / previous launch configuration (robot, simulation/real, control mode, controller IP) |
| `Build` | `1) Simulation packages` / `2) Real-hardware packages`. Builds the dependency closure of the entry packages for the selected scenario; skips core source packages when provided by debs and avoids building unrelated ocs2 examples/raisim packages |
| `Launch` | Select robot model and launch (see below) |

### Launch flow

1. **Robot model**:
   - `1) CARM D3 dual-arm` (default)
   - `2) CARM A3 single-arm` (simulation only)
2. **CARM D3 mode**: `1) Simulation` (default) / `2) Real hardware`
3. **Real-hardware control mode** (real only):
   - `1) mit` (default): position + velocity + effort + kp/kd
   - `2) pv`: position + velocity, vendor-recommended safe startup mode
   - `3) pf`: position/effort hybrid, no kp/kd
4. **Controller IP** (real only): default `10.42.0.101`, or enter another IP/hostname
5. Connectivity is checked before real-hardware launch (ping failure prompts for confirmation)

### Simulation launch

```bash
./quick_start.sh
# → 2) Launch → 1) CARM D3 dual-arm → 1) Simulation
# Or → 2) Launch → 2) CARM A3 single-arm (simulation only)
```

After startup, switch FSM state from outside, e.g. enter OCS2 pose tracking:

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"   # 1=HOME 2=HOLD 3=OCS2 4=MOVEJ
```

### Real-hardware launch and safety notes

Check controller connectivity first:

```bash
ping -c 1 10.42.0.101
```

- **Use PV mode for the first real connection**: verify connectivity, that the arm stays still, and that `/joint_states` updates normally before switching to MIT.
- **Reduce kp/kd for initial MIT debugging**, verify directions/motion, then restore defaults.
- Default network: controller `10.42.0.101/24`; set the PC to the same subnet (e.g. `10.42.0.11`, gateway `10.42.0.1`).
- Support the arm before stopping and verify the emergency stop works; the default deactivate behavior `disable` disables servos.
- MIT gains can be tuned at runtime, e.g.:

```bash
ros2 param get /carm_d3_system left_joint_kp
ros2 param set /carm_d3_system left_joint_kp "[30.0,30.0,15.0,15.0,10.0,10.0,10.0]"
```

Common `hardware_` launch arguments (see [cvte_ros2_control README](src/cvte_ros2_control/README.md)):

| Argument | Default | Purpose |
|----------|---------|---------|
| `hardware_carm_device_ip` | `10.42.0.101` | Controller IP or hostname |
| `hardware_arm_control_mode` | `mit` | Control mode: `mit` / `pv` / `pf`; set at launch, cannot switch at runtime |
| `hardware_carm_joint_kp` | `100,100,50,50,20,20,20` | MIT position gains, 1 / 7 / 14 values |
| `hardware_carm_joint_kd` | `10,10,5,5,2,2,2` | MIT damping, 1 / 7 / 14 values |
| `hardware_use_self_gripper` | `true` | Whether to drive the built-in gripper |
| `hardware_carm_deactivate_behavior` | `disable` | Behavior on normal deactivate (`disable` disables servos; support the arm) |

---

# 3. Development Guide (For Developers)

## 1. Repository structure

```
cvte-deploy-ws/
├── init_repo.sh                  # Initialize / switch source<->deb / update submodules
├── quick_start.sh                # Daily build and launch
├── release.sh                    # Field deb install / maintainer release packaging
├── deb_versions.conf             # Core deb versions and repository mapping (conf channel fixed tags)
├── scripts/
│   ├── install_core_debs.sh      # Download/install core debs
│   ├── uninstall_core_debs.sh    # Uninstall core debs
│   ├── lib_common.sh             # Common helpers
│   ├── lib_github.sh             # GitHub API / downloads
│   ├── lib_deb.sh                # Deb config / download / install
│   └── lib_submodule.sh          # Submodule version modes and safe updates
└── src/
    ├── robot-descriptions-cvte   # CVTE descriptions (carm_d3_description / carm_a3_description), always source
    ├── cvte_ros2_control         # CARM D3 hardware plugin, always source
    ├── arms_ros2_control         # Controllers / commands / hardware interfaces (may be empty in deb mode)
    ├── ocs2_ros2                 # OCS2 MPC framework (may be empty in deb mode)
    └── robot-descriptions-common # Common robot components (may be empty in deb mode)
```

Core deb install order: `ocs2` → `robot-descriptions-common` → `arms-ros2-control-full`.

> `cvte_ros2_control` and `robot-descriptions-cvte` have no deb releases and are always built from source under `src/`;
> release zips keep the sources of these two submodules.

### Submodules

- **arms_ros2_control** - Generic ROS2 arm control (includes `ocs2_arm_controller`, `arms_teleop`, etc.); deb available as `arms-ros2-control-full`
- **ocs2_ros2** - ROS2 version of OCS2 (MPC framework); branch in `.gitmodules` is `ros2`
- **robot-descriptions-common** - Common robot components (launch files, shared descriptions, etc.)
- **robot-descriptions-cvte** - CARM CVTE description repository (`carm_d3_description` / `carm_a3_description`), always source
- **cvte_ros2_control** - CARM D3 hardware interface plugin (`cvte_ros2_control/CarmHardwareInterface`), always source

## 2. `init_repo.sh` menu and submodule management

```bash
./init_repo.sh
```

| Option | Description |
|--------|-------------|
| 1) Initialize | Choose source/deb per module; choose deb channel and source version as needed; fetch CVTE source submodules, run rosdep, install selected core debs |
| 2) Switch | Core module source ↔ deb (cleans conflicting directories or uninstalls debs); CVTE submodules unaffected; choose source version when target is source |
| 3) Install/update core debs only | Download/install core debs only; does not touch Git submodules |
| 4) Uninstall core debs | Detect and show installed ocs2 / common / arms(-full), then choose which to uninstall |
| 5) Pull/update submodules only | Skip core modules provided by installed debs; fetch/update source submodules only; choose source version, and in "latest branch source" mode optionally switch to the `.gitmodules` branch (default: no switch) |
| 6) Run rosdep only | Run rosdep only for source submodule paths |

### Deb release channel and arms variant

The deb release channel is asked only when a deb module is selected during initialization/switching:

- `conf` (default): download by the fixed tag in `deb_versions.conf` (constructs releases/download URLs directly, no GitHub API call)
- `latest`: GitHub Latest stable release
- `pre-release`: each repository's floating pre-release tag

arms deb variant (full / standard):

- With `latest` / `pre-release`, choose `ros-jazzy-arms-ros2-control-full` (default) or `ros-jazzy-arms-ros2-control` (standard).
- With `conf`, read the arms variant from `deb_versions.conf` and offer a one-run switch (does not modify the config file).

### Source version modes (no longer bound to a fixed tag)

For initialization, switching to source, or "pull/update submodules only", source submodules support:

1. **Current gitmodules pointer**: gitlink commit recorded by the superproject; fully reproducible.
2. **Fixed tag from conf file**: fixed tag for the matching repository in `deb_versions.conf`; CVTE repositories without an entry fall back to the current pointer.
3. **Latest release tag**: GitHub Latest stable tag; repositories without releases fall back to the current pointer.
4. **Latest branch source**: latest commit on the branch configured in `.gitmodules` (`main` / `ros2`). Optionally check out a local branch (default: no switch, stay on detached HEAD).

`quick_start.sh` only builds and launches; it does not fetch submodules.

**Submodule update safety**: fixed versions (pointer / tag) are checked out as detached HEAD and never move local branches. Local modifications are stashed before updating and restored afterwards; nothing is wiped with `reset --hard`, and the workspace repository's own branch is never modified.

> Note: arms debs depend on ocs2 / robot-descriptions-common debs. Switching ocs2 or common to source may cause `apt` to remove `arms-ros2-control-full`; switch arms to source as well, or reinstall the arms deb afterwards.

**Recommended starting point for development (core modules as debs, only CVTE built from source):**

```bash
./init_repo.sh                    # Core modules as deb; choose channel and source version as needed
source /opt/ros/jazzy/setup.bash
./quick_start.sh                  # 1) Build → 2) Real-hardware packages
```

To modify `arms` / `ocs2` source, switch the corresponding module to **source** in `init_repo.sh` option 2 (or re-run initialization), then rebuild.

## 3. Manual build and manual launch

### Dependency install and manual build

```bash
cd ~/cvte-deploy-ws
source /opt/ros/jazzy/setup.bash
rosdep install --from-paths src --ignore-src -r -y

# Entry packages for simulation (only CVTE source when core modules come from debs)
colcon build --packages-up-to \
  carm_d3_description carm_a3_description \
  --symlink-install

# Entry packages for real hardware (explicitly includes the CVTE driver)
colcon build --packages-up-to \
  cvte_ros2_control carm_d3_description carm_a3_description \
  --symlink-install
```

The build scope is computed automatically from the entry packages' dependency closure: only required core source packages and CVTE sources are built; unrelated `ocs2_ros2` examples/raisim packages are not built.

### Manual simulation launch

```bash
source ~/cvte-deploy-ws/install/setup.bash

# Model visualization
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_d3
ros2 launch robot_common_launch manipulator.launch.py robot:=carm_a3

# CARM D3 dual-arm simulation control
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=mock_components

# CARM A3 single-arm simulation control
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_a3 hardware:=mock_components
```

### Manual real-hardware launch

```bash
source ~/cvte-deploy-ws/install/setup.bash

# Safe startup (PV, recommended for first connection)
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=pv

# Daily MIT mode
ros2 launch ocs2_arm_controller demo.launch.py \
  robot:=carm_d3 type:=dual hardware:=real \
  hardware_carm_device_ip:=10.42.0.101 \
  hardware_arm_control_mode:=mit
```

Other control mode: `hardware_arm_control_mode:=pf`.

## 4. Release packaging (for maintainers)

Create a zip for field deployment on the development machine (runs in a temporary directory and **does not modify the current workspace**):

```bash
# With .git (field can git pull / use init_repo to update scripts and kept sources; larger)
./release.sh --package

# Without .git (snapshot only, smaller; architecture required)
./release.sh --package-no-git --arch amd64
./release.sh --package-no-git --arch arm64
```

Or run `./release.sh` interactively:

- **1) Download deb dependencies**: fetch into `.deb_cache/` by release channel; reuse cached matching debs when present
- **2) Install deb dependencies**: install from `.deb_cache/` (requires sudo)
- **3) Uninstall debs**: uninstall in reverse order (requires sudo)
- **4) Package release zip (with .git)**: select deb channel before packaging
- **5) Package release zip (without .git, smaller)**: select architecture and deb channel before packaging

The release package:

1. Keeps `src/robot-descriptions-cvte` and `src/cvte_ros2_control` sources; other core submodules become placeholders (provided by debs)
2. Downloads target-architecture core debs into `.deb_cache/` (reuses matching cache)
3. Writes `dist/cvte_deploy_ws_<time>_<arch>[_nogit].zip`

Additional packaging options:

```bash
./release.sh --download --channel conf
./release.sh --install
./release.sh --uninstall
./release.sh --package --channel latest --update-submodules
./release.sh --package-no-git --arch arm64 --channel pre-release
./release.sh --list
```

- Packaging with a non-conf channel rewrites the tags in the zip's `deb_versions.conf` to that channel (`latest` / `pre-release`).
- Deb downloads prefer direct `github.com` URLs; if unavailable, they fall back to GitHub API asset downloads.
- `--update-submodules` fetches the latest default-branch commits of kept submodules before packaging (default uses the currently checked-out versions); to update kept source submodules from an extracted package with `.git`, run `./init_repo.sh` → `5) 仅拉取/更新子模块`.

## 5. Troubleshooting

- Submodule clone/update fails: verify access to the relevant GitHub repositories; HTTPS may require credentials or SSH; also check network/proxy.
- Still on an old tag after updating: run `init_repo.sh` → `5) 仅拉取/更新子模块` and choose `4) Latest branch source`; to develop inside a submodule, also choose to switch to its branch.
- Old source overlays masking system deb plugins in `install/`: delete the corresponding install directory, then re-source `/opt/ros/jazzy/setup.bash` and the workspace `install/setup.bash`.
- Cannot connect to real hardware: verify arm power, PC and controller on the same subnet (`10.42.0.101/24`), ping works, and the firewall allows the WebSocket port (default `8090`).
- GitHub API rate limit: set `GH_TOKEN` / `GITHUB_TOKEN`, or use the `conf` channel (fixed tag direct downloads, no API queries).

---

# 4. External Control Interfaces (Topics / Services)

This section describes how external ROS 2 nodes send **end-effector pose commands**, switch **FSM states**, and read feedback.

**Control pipeline**: external nodes publish target poses to the target topics; the controller's `PoseBasedReferenceManager` subscribes and converts them into OCS2 MPC target trajectories. **The controller must be in OCS2(3) state** for pose tracking.

> Frames: CARM D3 base frame is `base_link`; left/right end effectors are `left_eef` / `right_eef`. CARM A3 end effector is `eef`.

## FSM state switching

| Topic | Message type | Purpose |
|-------|--------------|---------|
| `/fsm_command` | `std_msgs/msg/Int32` | **Send state switch command** (1/2/3/4) |
| `/fsm_state` | `std_msgs/msg/Int32` | **Read current FSM state** |

`/fsm_command` values:

| Value | State | Description |
|-------|-------|-------------|
| `1` | HOME | Return home |
| `2` | HOLD | Hold (equivalent to pause/e-stop) |
| `3` | **OCS2** | **MPC target pose tracking** (required before sending pose commands) |
| `4` | MOVEJ | Joint motion |

```bash
ros2 topic pub -1 /fsm_command std_msgs/msg/Int32 "{data: 3}"
```

## Target pose topics

| Topic | Message type | Purpose |
|-------|--------------|---------|
| `/left_target` | `geometry_msgs/msg/Pose` | Left arm target pose (also used by single-arm robots) |
| `/left_target/stamped` | `geometry_msgs/msg/PoseStamped` | Left arm target pose with TF and moveL interpolation |
| `/right_target` | `geometry_msgs/msg/Pose` | Right arm target pose (dual-arm mode) |
| `/right_target/stamped` | `geometry_msgs/msg/PoseStamped` | Right arm target pose with TF and moveL interpolation |
| `/dual_target/stamped` | `nav_msgs/msg/Path` | Set both arms: 2–3 poses, `[left, right]` or `[left, right, body]` |
| `/target_path` | `nav_msgs/msg/Path` | Multi-pose path (continuous trajectory) |

- Prefer `*_target/stamped` for external nodes: supports target frames, automatic TF transforms, and smooth interpolation.
- Plain `*_target` (Pose) messages are ignored while moveL interpolation is running.

### Velocity command topics

| Topic | Message type | Purpose |
|-------|--------------|---------|
| `/left_target/twist` | `geometry_msgs/msg/Twist` | Left arm end-effector velocity (m/s, rad/s) |
| `/right_target/twist` | `geometry_msgs/msg/Twist` | Right arm end-effector velocity (dual-arm mode) |
| `/left_target/relative` | `geometry_msgs/msg/TwistStamped` | Left arm relative displacement with moveL interpolation |
| `/right_target/relative` | `geometry_msgs/msg/TwistStamped` | Right arm relative displacement with moveL interpolation |

- Velocity commands suit continuous smooth motion; `*_target/relative` suits single relative moves.
- Safety: all-zero twist (or no new message for 0.2 s) automatically stops the arm.
- Requires OCS2(3) state as well.

## Incremental control (joystick/keyboard style)

| Topic | Message type | Purpose |
|-------|--------------|---------|
| `/control_input` | `arms_ros2_control_msgs/msg/Inputs` | Incremental control: `x/y/z/roll/pitch/yaw` increments; `target=1/2` selects left/right arm; `hand_command` controls gripper |

Processed by `arms_target_manager` and converted to `*_target` messages. Suitable for continuous fine adjustment, **not** absolute pose commands.

## Feedback topics

| Topic | Message type | Purpose |
|-------|--------------|---------|
| `/left_current_pose` | `geometry_msgs/msg/PoseStamped` | Current left arm end-effector pose |
| `/right_current_pose` | `geometry_msgs/msg/PoseStamped` | Current right arm end-effector pose |
| `/left_current_target` | `geometry_msgs/msg/PoseStamped` | Current left arm target pose |
| `/right_current_target` | `geometry_msgs/msg/PoseStamped` | Current right arm target pose |

## Gripper control (optional)

| Topic | Message type | Purpose |
|-------|--------------|---------|
| `/left_gripper_controller/target_command` | `std_msgs/msg/Int32` | Left gripper: `0` close / `1` open |
| `/left_gripper_controller/target_percent` | `std_msgs/msg/Float64` | Left gripper open ratio (0–1) |
| `/right_gripper_controller/target_command` | `std_msgs/msg/Int32` | Right gripper: `0` close / `1` open |
| `/right_gripper_controller/target_percent` | `std_msgs/msg/Float64` | Right gripper open ratio (0–1) |

> Topic/service/action names and types are subject to the running system (`ros2 topic/service/action list`); single-arm mode only exposes left-arm topics.

---

# 5. Install RMW Zenoh C++

Deployment machines should use RMW Zenoh to avoid DDS message pollution from other devices on the LAN.

```bash
sudo apt install ros-jazzy-rmw-zenoh-cpp
```

Add to `~/.bashrc`:

```bash
export RMW_IMPLEMENTATION=rmw_zenoh_cpp
```

- To temporarily disable Zenoh (use default DDS), run `unset RMW_IMPLEMENTATION` in the terminal.
- To permanently disable it, remove the `export RMW_IMPLEMENTATION=rmw_zenoh_cpp` line from `~/.bashrc`.
- Launch files from `robot-descriptions-common` will automatically start a zenoh router.
