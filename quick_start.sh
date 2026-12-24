#!/usr/bin/env bash

# 快速启动脚本（CARM CVTE Deploy Workspace）
# - 自动识别当前 workspace 路径（脚本所在目录）
# - CARM D3 双臂：支持仿真 / 真机（mit / pv / pf 控制模式、控制器 IP）
# - CARM A3 单臂：当前仅支持仿真
# - 不包含主从拖动遥操作相关启动逻辑

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WS_DIR="${SCRIPT_DIR}"

. "${SCRIPT_DIR}/scripts/lib_common.sh"

# ===================== 常量 / 默认参数（集中在此，方便查看与修改） =====================

# 启动历史记忆文件
HIST_FILE="${HOME}/.config/cvte_deploy_ws/quick_start_history.json"
# 历史保留条数（最近 N 条不同配置）
HIST_MAX=2

# OCS2 启动包 / launch 文件
OCS2_LAUNCH_PKG="ocs2_arm_controller"
OCS2_LAUNCH_FILE="demo.launch.py"

# 真机控制器默认 IP（可用环境变量 CARM_DEVICE_IP 覆盖）
DEFAULT_DEVICE_IP="${CARM_DEVICE_IP:-10.42.0.101}"

# 真机控制模式映射（菜单选项 → hardware_arm_control_mode）
# 1) mit — 位置+速度+力矩+kp/kd（默认）
# 2) pv  — 位置+速度，厂家推荐的安全启动模式
# 3) pf  — 位置/力矩混合，不使用 kp/kd
declare -A CONTROL_MODES=(
  [1]="mit"
  [2]="pv"
  [3]="pf"
)

# ===================== 安装模式判定：src 下有源码就编源码（源码优先） =====================

# 核心 deb 包名（arms 有 full / standard 两个变体，都算 arms deb）
ARMS_DEB_FULL="ros-jazzy-arms-ros2-control-full"
ARMS_DEB_STD="ros-jazzy-arms-ros2-control"

# 编译入口包：只指定实际需要的根包，由 colcon --packages-up-to 自动补齐
# 工作空间内的依赖闭包（源码核心包会被自动带入；ocs2 示例/raisim 等无关包不会编译）
BUILD_ROOT_PKGS_BASE=(carm_d3_description carm_a3_description)
# 真机额外需要的硬件驱动入口包（CVTE 硬件驱动始终源码编译）
BUILD_ROOT_PKGS_REAL=(cvte_ros2_control)

# 源码目录是否真的含包（deb 模式下子模块目录被清空，只剩空目录）
src_dir_has_pkgs() {
  [ -n "$(collect_pkgs "$1" "${WS_DIR}")" ]
}

# 收集待编译入口包名（去重）：$1 = sim | real
collect_build_pkgs() {
  local target="$1" p
  local -a roots=("${BUILD_ROOT_PKGS_BASE[@]}")
  [ "${target}" = "real" ] && roots+=("${BUILD_ROOT_PKGS_REAL[@]}")
  local -A wanted=()
  for p in "${roots[@]}"; do wanted["${p}"]=1; done
  find "${WS_DIR}/src" -name package.xml -not -path '*/.git/*' -print0 2>/dev/null |
    while IFS= read -r -d '' f; do
      p="$(sed -n 's/.*<name>\([^<]*\)<\/name>.*/\1/p' "${f}" | head -1)"
      [ -n "${p}" ] && [ -n "${wanted[${p}]:-}" ] && echo "${p}"
    done | sort -u
}

# 核心包（arms / ocs2 / robot-descriptions-common）是否有源码
core_src_mode() {
  src_dir_has_pkgs arms_ros2_control ||
    src_dir_has_pkgs ocs2_ros2 ||
    src_dir_has_pkgs robot-descriptions-common
}

# 核心包是否完全由 deb 提供（src 下确无源码时才算）
core_deb_mode() {
  core_src_mode && return 1
  return 0
}

# arms deb 是否已安装（full / standard 均算）
arms_deb_installed() {
  is_pkg_installed "${ARMS_DEB_FULL}" || is_pkg_installed "${ARMS_DEB_STD}"
}

source_ros_underlay() {
  if [ -f /opt/ros/jazzy/setup.bash ]; then
    set +u
    # shellcheck disable=SC1091
    source /opt/ros/jazzy/setup.bash
    set -u
    return 0
  fi
  echo -e "${YELLOW}[WARN] 未找到 /opt/ros/jazzy/setup.bash${NC}"
  return 1
}

source_workspace_env() {
  source_ros_underlay || return 1
  if [ -f "${WS_DIR}/install/setup.bash" ]; then
    set +u
    # shellcheck disable=SC1090
    source "${WS_DIR}/install/setup.bash"
    set -u
    echo -e "${GREEN}[INFO] 已 source 环境:${NC}"
    echo -e "${BLUE}  /opt/ros/jazzy/setup.bash${NC}"
    echo -e "${BLUE}  ${WS_DIR}/install/setup.bash${NC}"
    return 0
  fi
  echo -e "${YELLOW}[WARN] 未找到 ${WS_DIR}/install/setup.bash${NC}"
  return 1
}

ensure_ros_env() {
  if source_workspace_env; then
    return 0
  fi

  if core_deb_mode && arms_deb_installed; then
    echo -e "${YELLOW}[WARN] deb 已提供核心控制包；请先编译 CVTE 描述/驱动包：${NC}"
    echo -e "${YELLOW}      ./quick_start.sh → 1) 编译 → 2) 真机所需包${NC}"
    return 1
  fi

  echo -e "${YELLOW}[WARN] 请先在此 workspace 编译，然后再运行启动选项：${NC}"
  echo -e "${YELLOW}      cd ${WS_DIR} && colcon build --symlink-install${NC}"
  return 1
}

# ===================== 启动历史记忆 =====================

# 历史条数
history_count() {
  [ -f "${HIST_FILE}" ] || { echo 0; return 0; }
  python3 - "${HIST_FILE}" <<'PYEOF'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    d = []
if not isinstance(d, list):
    d = []
d = [e for e in d if e.get("kind", "quick_start") == "quick_start"]
print(len(d))
PYEOF
}

# 第 idx 条历史的描述 (idx: 0=最近, 1=次近)
hist_desc_at() {
  python3 - "${HIST_FILE}" "$1" <<'PYEOF'
import json, sys
path, idx = sys.argv[1], int(sys.argv[2])
try:
    d = json.load(open(path))
except Exception:
    d = []
if not isinstance(d, list):
    d = []
d = [e for e in d if e.get("kind", "quick_start") == "quick_start"]
if idx < len(d):
    print(d[idx].get("desc", ""))
PYEOF
}

# 记录一次启动配置（按 robot/hardware/control_mode/device_ip 去重，保留最近 HIST_MAX 条）
record_launch() {
  python3 - "${HIST_FILE}" "$1" "$2" "$3" "$4" "${HIST_MAX}" <<'PYEOF'
import json, os, sys, time
path, robot, jhw, jcm, jip, hist_max = sys.argv[1:7]
hist_max = int(hist_max)
entry = {
    "kind": "quick_start",
    "robot": robot,
    "hardware": jhw,
    "control_mode": jcm,
    "device_ip": jip,
    "ts": int(time.time()),
}
robot_label = {"carm_d3": "CARM D3", "carm_a3": "CARM A3"}.get(robot, robot)
parts = [robot_label, {"real": "真机", "mock_components": "仿真"}.get(jhw, jhw)]
if jcm:
    parts.append(jcm)
if jhw == "real" and jip:
    parts.append(f"IP:{jip}")
entry["desc"] = " · ".join(parts)
try:
    with open(path) as f:
        data = json.load(f)
    if not isinstance(data, list):
        data = []
except Exception:
    data = []

def same(e):
    return (e.get("robot", "") == entry["robot"]
            and e.get("hardware", "") == entry["hardware"]
            and e.get("control_mode", "") == entry["control_mode"]
            and e.get("device_ip", "") == entry["device_ip"])

qs = [e for e in data if e.get("kind", "quick_start") == "quick_start"]
other = [e for e in data if e.get("kind", "quick_start") != "quick_start"]
qs = [e for e in qs if not same(e)]
qs.insert(0, entry)
qs = qs[:hist_max]
data = qs + other
os.makedirs(os.path.dirname(path), exist_ok=True)
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, ensure_ascii=False, indent=2)
PYEOF
}

# 主菜单: $1 = 历史条数 (0/1/2); 有历史时选项 1..N 为历史启动, 回车默认选 1
menu() {
  local n="${1:-0}"
  local last d
  echo -e "${BLUE}========================================${NC}" >&2
  echo -e "${BLUE}  快速启动（CARM CVTE Deploy Workspace）${NC}" >&2
  echo -e "${BLUE}  Workspace: ${WS_DIR}${NC}" >&2
  echo -e "${BLUE}========================================${NC}" >&2
  echo "" >&2
  echo "请选择操作:" >&2
  if [ "${n}" -ge 1 ]; then
    d="$(hist_desc_at 0)"
    echo " *1) 上次启动: ${d}" >&2
  fi
  if [ "${n}" -ge 2 ]; then
    d="$(hist_desc_at 1)"
    echo "  $((n + 0))) 另一次启动: ${d}" >&2
  fi
  echo "  $((n + 1))) 编译 (Build)" >&2
  echo "  $((n + 2))) 启动 (Launch)" >&2
  echo "  0) 退出 (Exit)" >&2
  echo "" >&2
  last=$((n + 2))
  read -r -p "请输入选项 [0-${last}]（回车=默认 1）: " choice
  if [ -z "${choice}" ]; then
    choice="1"
  fi
  echo "${choice}"
}

build_menu() {
  echo "" >&2
  echo "请选择编译目标:" >&2
  if core_src_mode; then
    echo -e "  ${GREEN}[检测到 src 下核心源码，将一并编译]${NC}" >&2
  else
    echo -e "  ${YELLOW}[核心模块由 deb 提供，只编译源码包]${NC}" >&2
  fi
  if arms_deb_installed && core_src_mode; then
    echo -e "  ${YELLOW}[警告] arms deb 与源码并存，源码 overlay 会遮住 deb${NC}" >&2
  fi
  echo "  1) 编译仿真所需包" >&2
  echo "  2) 编译真机所需包（含 cvte_ros2_control 驱动）" >&2
  echo "  0) 返回" >&2
  echo "" >&2
  read -r -p "请输入选项 [0-2]（回车=默认 1）: " choice
  if [ -z "${choice}" ]; then
    choice="1"
  fi
  echo "${choice}"
}

model_menu() {
  echo "" >&2
  echo "请选择机型:" >&2
  echo " *1) CARM D3 双臂 (carm_d3)" >&2
  echo "  2) CARM A3 单臂 (carm_a3，仅仿真)" >&2
  echo "  0) 返回" >&2
  echo "" >&2
  read -r -p "请输入选项 [0-2]（回车=默认 1）: " choice
  if [ -z "${choice}" ]; then
    choice="1"
  fi
  echo "${choice}"
}

launch_mode_menu() {
  echo "" >&2
  echo "请选择运行模式:" >&2
  echo " *1) 仿真 (mock_components)" >&2
  echo "  2) 真机 (real)" >&2
  echo "  0) 返回" >&2
  echo "" >&2
  read -r -p "请输入选项 [0-2]（回车=默认 1）: " choice
  if [ -z "${choice}" ]; then
    choice="1"
  fi
  echo "${choice}"
}

control_mode_menu() {
  echo "" >&2
  echo "请选择真机控制模式:" >&2
  echo " *1) mit — 位置+速度+力矩+kp/kd（默认）" >&2
  echo "  2) pv  — 位置+速度（厂家推荐的安全启动模式）" >&2
  echo "  3) pf  — 位置/力矩混合" >&2
  echo "  0) 返回" >&2
  echo "" >&2
  read -r -p "请输入选项 [0-3]（回车=默认 1）: " choice
  if [ -z "${choice}" ]; then
    choice="1"
  fi
  echo "${choice}"
}

resolve_control_mode() {
  case "$1" in
    0) echo "" ;;
    *)
      if [ -n "${CONTROL_MODES[$1]:-}" ]; then
        echo "${CONTROL_MODES[$1]}"
      else
        echo "INVALID"
      fi
      ;;
  esac
}

ask_device_ip() {
  local ip
  read -r -p "控制器 IP 或主机名（回车=${DEFAULT_DEVICE_IP}）: " ip
  ip="${ip// /}"
  [ -z "${ip}" ] && ip="${DEFAULT_DEVICE_IP}"
  echo "${ip}"
}

# 真机启动前检查控制器网络连通性
ensure_controller_reachable() {
  local ip="$1" cont
  echo -e "${BLUE}[INFO] 检查控制器连通性: ${ip} ...${NC}"
  if command -v ping >/dev/null 2>&1 && ping -c 1 -W 1 "${ip}" >/dev/null 2>&1; then
    echo -e "${GREEN}[INFO] 控制器可连通${NC}"
    return 0
  fi
  echo -e "${YELLOW}[WARN] 无法 ping 通控制器 ${ip}${NC}"
  echo -e "${YELLOW}      请确认机械臂已上电、PC 与控制器同网段（默认 10.42.0.101/24），且急停在手边${NC}"
  read -r -p "仍要继续启动真机吗？[y/N]: " cont
  case "${cont}" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

# 启动 OCS2 demo
# $1=robot(carm_d3/carm_a3) $2=hardware(mock_components/real) $3=control_mode $4=device_ip $5=label
_launch_robot() {
  local robot="$1" hw="$2" cm="$3" ip="$4" label="$5"
  local -a extra_args=()

  ensure_ros_env || return 1

  case "${robot}" in
    carm_d3)
      extra_args+=("robot:=carm_d3" "type:=dual")
      ;;
    carm_a3)
      if [ "${hw}" = "real" ]; then
        echo -e "${RED}[ERROR] CARM A3 尚未接入真机驱动，仅支持仿真启动${NC}"
        return 1
      fi
      extra_args+=("robot:=carm_a3")
      ;;
    *)
      echo -e "${RED}[ERROR] 未知机型: ${robot}${NC}"
      return 1
      ;;
  esac

  if [ "${hw}" = "real" ]; then
    ensure_controller_reachable "${ip}" || return 1
    extra_args+=("hardware:=real" "hardware_carm_device_ip:=${ip}" "hardware_arm_control_mode:=${cm}")
  else
    extra_args+=("hardware:=mock_components")
  fi

  record_launch "${robot}" "${hw}" "${cm}" "${ip}"

  echo -e "${GREEN}启动${label}...${NC}"
  echo -e "${BLUE}  ros2 launch ${OCS2_LAUNCH_PKG} ${OCS2_LAUNCH_FILE} ${extra_args[*]}${NC}"
  ros2 launch "${OCS2_LAUNCH_PKG}" "${OCS2_LAUNCH_FILE}" "${extra_args[@]}"
}

# 重现一条历史启动配置 (idx: 0=最近, 1=次近)
run_history_launch() {
  local idx="$1"
  local robot hw cm ip label
  IFS='|' read -r robot hw cm ip <<EOF
$(python3 - "${HIST_FILE}" "${idx}" <<'PYEOF'
import json, sys
path, idx = sys.argv[1], int(sys.argv[2])
try:
    d = json.load(open(path))
except Exception:
    d = []
if not isinstance(d, list):
    d = []
d = [e for e in d if e.get("kind", "quick_start") == "quick_start"]
if idx >= len(d):
    print("carm_d3|mock_components||")
    sys.exit(0)
e = d[idx]
print("|".join([
    e.get("robot", "carm_d3"),
    e.get("hardware", "mock_components"),
    e.get("control_mode", ""),
    e.get("device_ip", ""),
]))
PYEOF
)
EOF
  label="$(hist_desc_at "${idx}")"
  [ -n "${label}" ] || label="历史配置"
  if [ "${robot}" = "carm_d3" ] && [ "${hw}" = "real" ]; then
    [ -n "${cm}" ] || cm="mit"
    [ -n "${ip}" ] || ip="${DEFAULT_DEVICE_IP}"
    _launch_robot "${robot}" "${hw}" "${cm}" "${ip}" "${label}"
  elif [ "${robot}" = "carm_a3" ]; then
    _launch_robot "${robot}" "mock_components" "" "" "${label}"
  else
    _launch_robot "${robot}" "mock_components" "" "" "${label}"
  fi
}

do_build() {
  local target="$1"
  local -a pkgs=()

  mapfile -t pkgs < <(collect_build_pkgs "${target}")

  if [ "${#pkgs[@]}" -eq 0 ]; then
    echo -e "${RED}[ERROR] 未在 ${WS_DIR}/src 下找到任何可编译的包${NC}"
    return 1
  fi

  if core_src_mode; then
    echo -e "${BLUE}  模式: 源码编译（src 下有核心包源码）${NC}"
  else
    echo -e "${BLUE}  模式: 核心包由 deb 提供，编译 CVTE 描述/驱动包${NC}"
  fi
  echo -e "${BLUE}  编译入口包 (${#pkgs[@]}): ${pkgs[*]}（含工作空间依赖闭包）${NC}"

  run_colcon_build --packages-up-to "${pkgs[@]}" --symlink-install
}

run_colcon_build() {
  cd "${WS_DIR}" || exit 1
  source_ros_underlay
  colcon build "$@"
}

need_cmd colcon || echo -e "${YELLOW}[WARN] 未找到 colcon，编译选项会失败（通常需要安装 ROS 发行版环境）。${NC}"

HIST_COUNT="$(history_count)"
top_choice="$(menu "${HIST_COUNT}")"

case "${top_choice}" in
  0)
    echo "退出"
    exit 0
    ;;
esac

# 历史记忆入口: [1..HIST_COUNT] 为历史启动; 之后依次为 编译 / 启动
if [ "${HIST_COUNT}" -ge 1 ] && [ "${top_choice}" -ge 1 ] && [ "${top_choice}" -le "${HIST_COUNT}" ]; then
  run_history_launch $((top_choice - 1)) || exit 1
  exit 0
fi

if [ "${top_choice}" = "$((HIST_COUNT + 1))" ]; then
  build_choice="$(build_menu)"
  case "${build_choice}" in
    1|2)
      if [ "${build_choice}" = "1" ]; then
        echo -e "${GREEN}开始编译仿真所需包...${NC}"
        if ! do_build sim; then
          echo -e "${YELLOW}编译过程中出现错误${NC}"
          exit 1
        fi
      else
        echo -e "${GREEN}开始编译真机所需包...${NC}"
        if ! do_build real; then
          echo -e "${YELLOW}编译过程中出现错误${NC}"
          exit 1
        fi
      fi
      echo -e "${GREEN}编译完成！${NC}"
      source_workspace_env || echo -e "${YELLOW}[WARN] workspace overlay 未加载，请检查 install/setup.bash${NC}"
      ;;
    0)
      echo "返回"
      ;;
    *)
      echo -e "${YELLOW}无效选项${NC}"
      exit 1
      ;;
  esac
  exit 0
fi

if [ "${top_choice}" = "$((HIST_COUNT + 2))" ]; then
  model_choice="$(model_menu)"
  case "${model_choice}" in
    1)
      mode_choice="$(launch_mode_menu)"
      case "${mode_choice}" in
        1)
          _launch_robot carm_d3 mock_components "" "" "CARM D3 双臂仿真" || exit 1
          ;;
        2)
          cm_choice="$(control_mode_menu)"
          CONTROL_MODE="$(resolve_control_mode "${cm_choice}")"
          if [ "${CONTROL_MODE}" = "INVALID" ]; then
            echo -e "${YELLOW}无效选项${NC}"
            exit 1
          fi
          if [ -z "${CONTROL_MODE}" ]; then
            echo "返回"
          else
            device_ip="$(ask_device_ip)"
            _launch_robot carm_d3 real "${CONTROL_MODE}" "${device_ip}" "CARM D3 双臂真机" || exit 1
          fi
          ;;
        0)
          echo "返回"
          ;;
        *)
          echo -e "${YELLOW}无效选项${NC}"
          exit 1
          ;;
      esac
      ;;
    2)
      echo -e "${BLUE}[INFO] CARM A3 当前仅提供仿真启动（真机驱动尚未接入）。${NC}"
      _launch_robot carm_a3 mock_components "" "" "CARM A3 单臂仿真" || exit 1
      ;;
    0)
      echo "返回"
      ;;
    *)
      echo -e "${YELLOW}无效选项${NC}"
      exit 1
      ;;
  esac
  exit 0
fi

echo -e "${YELLOW}无效选项，请重新运行脚本${NC}"
exit 1
