#!/usr/bin/env bash

# CARM CVTE ROS2 部署工作空间初始化脚本
# 功能：逐模块 source/deb 初始化子模块，下载并安装核心 deb，支持切换/卸载/rosdep
# 说明：
#   - 核心模块（ocs2 / arms / common）方式每次运行选择，不保存配置
#   - cvte_ros2_control 与 robot-descriptions-cvte 没有 deb 发布，始终作为源码子模块
#   - 仅当有模块选择 deb 时才询问 deb 发布通道；源码子模块单独选择源码版本：
#     当前 gitmodules 指针 / conf 固定 tag / 最新发布版 tag / 最新分支源码
#   - deb 通道 conf 使用 deb_versions.conf 固定 tag（直接拼接下载路径）；
#     latest / pre-release 仅通过 GitHub API 查询下载地址
#   - 子模块本地修改先暂存，更新成功后恢复
#   - 本分支不包含主从拖动遥操作相关子模块

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${SCRIPT_DIR}"

. "${SCRIPT_DIR}/scripts/lib_common.sh"
. "${SCRIPT_DIR}/scripts/lib_github.sh"
. "${SCRIPT_DIR}/scripts/lib_deb.sh"
. "${SCRIPT_DIR}/scripts/lib_submodule.sh"

# 本次运行有效的模块方式（不保存）
USE_DEB_OCS2=1
USE_DEB_ARMS=1
USE_DEB_COMMON=1

module_short_to_path() {
  case "$1" in
    ocs2) echo "src/ocs2_ros2" ;;
    arms) echo "src/arms_ros2_control" ;;
    common) echo "src/robot-descriptions-common" ;;
  esac
}

module_short_to_deb() {
  case "$1" in
    ocs2) echo "ros-${ROS_DISTRO}-ocs2" ;;
    arms)
      if [ "${ARMS_VARIANT}" = "standard" ]; then
        echo "ros-${ROS_DISTRO}-arms-ros2-control"
      else
        echo "ros-${ROS_DISTRO}-arms-ros2-control-full"
      fi
      ;;
    common) echo "ros-${ROS_DISTRO}-robot-descriptions-common" ;;
  esac
}

get_use_deb_for_module() {
  case "$1" in
    ocs2) echo "$USE_DEB_OCS2" ;;
    arms) echo "$USE_DEB_ARMS" ;;
    common) echo "$USE_DEB_COMMON" ;;
    *) echo "0" ;;
  esac
}

set_use_deb_for_module() {
  case "$1" in
    ocs2) USE_DEB_OCS2="$2" ;;
    arms) USE_DEB_ARMS="$2" ;;
    common) USE_DEB_COMMON="$2" ;;
  esac
}

# 模块当前是否已安装 deb（arms 两个变体 full/standard 都算）
module_is_deb_installed() {
  local m="$1" pkg
  pkg="$(module_short_to_deb "$m")"
  is_pkg_installed "${pkg}" && return 0
  if [ "${m}" = "arms" ]; then
    is_pkg_installed "ros-${ROS_DISTRO}-arms-ros2-control" && return 0
    is_pkg_installed "ros-${ROS_DISTRO}-arms-ros2-control-full" && return 0
  fi
  return 1
}

# 模块安装方式是否发生变化（返回 0=需要操作）
# 既无 deb 也无源码（none）时按目标方式执行
module_needs_action() {
  local m="$1" tgt cur has_src
  tgt="$(get_use_deb_for_module "$m")"
  cur=0
  module_is_deb_installed "$m" && cur=1
  has_src=0
  path_is_git_checkout "$(module_short_to_path "$m")" && has_src=1
  if [ "${cur}" -eq 0 ] && [ "${has_src}" -eq 0 ]; then
    return 0
  fi
  # mixed 残留：目标 deb 但源码目录仍在 → 需要操作（清理源码）
  if [ "${tgt}" -eq 1 ] && [ "${has_src}" -eq 1 ]; then
    return 0
  fi
  [ "${cur}" -ne "${tgt}" ]
}

# arms 是否需要操作：安装方式变化，或已装 deb 变体与目标变体不同（需重装）
arms_needs_action() {
  local cur=""
  module_needs_action "arms" && return 0
  is_pkg_installed "ros-${ROS_DISTRO}-arms-ros2-control-full" && cur="full"
  is_pkg_installed "ros-${ROS_DISTRO}-arms-ros2-control" && cur="standard"
  [ -n "${cur}" ] && [ "${cur}" != "${ARMS_VARIANT}" ]
}

# 逐模块选择 source/deb（回车=deb）
prompt_sd() {
  local name="$1" var="$2" ans
  read -rp "  ${name} [D/s]（回车=deb）: " ans
  case "${ans}" in
    s|S|source) eval "${var}=0" ;;
    *) eval "${var}=1" ;;
  esac
}

mode_label() {
  if [ "$1" -eq 1 ]; then
    echo "deb"
  else
    echo "source"
  fi
}

# 清空本次选 deb 且目录有源码内容的子模块（只清内容，保留目录）
cleanup_deb_module_sources() {
  local -a paths=() p
  [ "$USE_DEB_OCS2" -eq 1 ] && path_has_content "src/ocs2_ros2" && paths+=("src/ocs2_ros2")
  [ "$USE_DEB_ARMS" -eq 1 ] && path_has_content "src/arms_ros2_control" && paths+=("src/arms_ros2_control")
  [ "$USE_DEB_COMMON" -eq 1 ] && path_has_content "src/robot-descriptions-common" && paths+=("src/robot-descriptions-common")

  [ "${#paths[@]}" -eq 0 ] && return 0

  echo "以下核心模块将改由 deb 提供，将清空其中内容（目录本身保留；CVTE 描述/驱动源码不受影响）："
  for p in "${paths[@]}"; do
    echo "  - ${p}"
  done
  if ! confirm_yn "确认清空上述目录内容？"; then
    print_warn "已跳过清理（可能仍占用磁盘，且可能与 deb 冲突）"
    return 0
  fi

  for p in "${paths[@]}"; do
    clear_submodule_content "${p}"
  done
  echo ""
}

# 安装本次选择的 deb 包
install_selected_debs() {
  local -a parts=() list
  [ "$USE_DEB_OCS2" -eq 1 ] && parts+=("ocs2")
  [ "$USE_DEB_COMMON" -eq 1 ] && parts+=("common")
  [ "$USE_DEB_ARMS" -eq 1 ] && parts+=("arms")
  [ "${#parts[@]}" -eq 0 ] && return 0
  local IFS=,
  list="${parts[*]}"
  install_core_debs "${list}" || print_error "deb 安装失败，请检查 deb_versions.conf 或网络连接"
}

# ===================== 各操作流程 =====================

flow_init() {
  echo ""
  echo "核心模块安装方式（d=deb, s=source，回车=deb）："
  echo "  cvte_ros2_control / robot-descriptions-cvte 始终源码"
  prompt_sd "ocs2_ros2" USE_DEB_OCS2
  prompt_sd "arms_ros2_control" USE_DEB_ARMS
  prompt_sd "robot-descriptions-common" USE_DEB_COMMON

  if [ "$USE_DEB_ARMS" -eq 1 ] && [ "$USE_DEB_OCS2" -eq 0 ]; then
    print_warn "arms 选 deb 而 ocs2 选 source：arms deb 通常依赖 ocs2 包，安装可能失败。"
  fi
  if [ "$USE_DEB_ARMS" -eq 1 ] && [ "$USE_DEB_COMMON" -eq 0 ]; then
    print_warn "arms 选 deb 而 common 选 source：arms deb 通常依赖 common 包，安装可能失败。"
  fi

  local any_deb=0
  [ "$USE_DEB_OCS2" -eq 1 ] || [ "$USE_DEB_ARMS" -eq 1 ] || [ "$USE_DEB_COMMON" -eq 1 ] && any_deb=1
  if [ "${any_deb}" -eq 1 ]; then
    prompt_channel
    if [ "$USE_DEB_ARMS" -eq 1 ]; then
      prompt_arms_variant
    fi
  fi
  # 源码子模块（含始终源码的 CVTE 描述/驱动）选择源码版本
  prompt_source_version
  prompt_source_branch_switch

  echo ""
  local summary="模块方式: ocs2=$(mode_label "$USE_DEB_OCS2"), arms=$(mode_label "$USE_DEB_ARMS"), common=$(mode_label "$USE_DEB_COMMON"), source_version=$(source_version_label "$SOURCE_VERSION_MODE")"
  if [ "${any_deb}" -eq 1 ]; then
    summary+="${summary:+, }variant=${ARMS_VARIANT}, channel=${DEB_CHANNEL}"
  fi
  print_info "${summary}"
  echo ""

  cleanup_deb_module_sources
  init_workspace_submodules
  run_rosdep_install
  install_selected_debs
}

flow_switch() {
  local m p pkg st tgt
  local -a KEEP_MODULES=()
  echo ""
  echo "当前模块状态："
  for m in ocs2 arms common; do
    p="$(module_short_to_path "$m")"
    pkg="$(module_short_to_deb "$m")"
    st="$(detect_module_state "${p}" "${pkg}")"
    print_info "  ${m}: ${st}"
  done

  echo ""
  echo "为每个模块选择目标（s=source, d=deb, k=keep，回车=keep）："
  for m in ocs2 arms common; do
    p="$(module_short_to_path "$m")"
    pkg="$(module_short_to_deb "$m")"
    st="$(detect_module_state "${p}" "${pkg}")"
    read -rp "  ${m} 当前=${st} [s/d/K]: " tgt
    tgt="${tgt:-k}"
    case "${tgt}" in
      s|S|source) set_use_deb_for_module "${m}" 0 ;;
      d|D|deb) set_use_deb_for_module "${m}" 1 ;;
      *)
        # k=keep：完全保持当前状态（含 mixed 残留），不卸载 deb、不清理源码、不安装、不拉取
        KEEP_MODULES+=("${m}")
        if module_is_deb_installed "${m}"; then
          set_use_deb_for_module "${m}" 1
        else
          set_use_deb_for_module "${m}" 0
        fi
        ;;
    esac
  done

  # 仅当有非 keep 模块目标为 deb 时才询问通道/变体
  local any_deb=0
  for m in ocs2 arms common; do
    if [[ " ${KEEP_MODULES[*]} " != *" ${m} "* ]] && [ "$(get_use_deb_for_module "${m}")" -eq 1 ]; then
      any_deb=1
    fi
  done
  if [ "${any_deb}" -eq 1 ]; then
    prompt_channel
  fi
  if [[ " ${KEEP_MODULES[*]} " != *" arms "* ]] && [ "$USE_DEB_ARMS" -eq 1 ]; then
    prompt_arms_variant
  fi

  # 有目标为 source 的模块时选择源码版本（仅变更模块会实际使用）
  local any_source=0
  for m in ocs2 arms common; do
    if [[ " ${KEEP_MODULES[*]} " != *" ${m} "* ]] && [ "$(get_use_deb_for_module "${m}")" -eq 0 ]; then
      any_source=1
    fi
  done
  if [ "${any_source}" -eq 1 ]; then
    prompt_source_version
    prompt_source_branch_switch
  fi

  # 依赖提示：arms deb 依赖 ocs2/common deb；切换 ocs2/common 到 source 时 apt 可能连带卸载 arms deb
  local final_arms final_ocs2 final_common
  final_arms="$(get_use_deb_for_module arms)"
  final_ocs2="$(get_use_deb_for_module ocs2)"
  final_common="$(get_use_deb_for_module common)"
  if [ "${final_arms}" -eq 1 ] && { [ "${final_ocs2}" -eq 0 ] || [ "${final_common}" -eq 0 ]; }; then
    print_warn "arms 选 deb 但 ocs2/common 选 source：apt 可能连带卸载 arms deb；建议同时把 arms 切到 source，或之后重新安装 arms deb。"
  fi

  # ===== 仅对改变安装方式的模块执行操作（其他模块 git/deb 均不动） =====
  local -a to_source=() to_deb=() to_clear=()

  for m in ocs2 arms common; do
    # keep：保持当前状态（含 mixed），不做任何修改
    if [[ " ${KEEP_MODULES[*]} " == *" ${m} "* ]]; then
      continue
    fi
    if [ "${m}" = "arms" ]; then
      arms_needs_action || continue
    else
      module_needs_action "${m}" || continue
    fi
    if [ "$(get_use_deb_for_module "${m}")" -eq 1 ]; then
      to_deb+=("${m}")
      path_has_content "$(module_short_to_path "${m}")" && to_clear+=("$(module_short_to_path "${m}")")
    else
      to_source+=("${m}")
    fi
  done

  if [ "${#to_source[@]}" -eq 0 ] && [ "${#to_deb[@]}" -eq 0 ] && [ "${#to_clear[@]}" -eq 0 ]; then
    print_info "没有模块改变安装方式，无需操作"
    return 0
  fi

  echo ""
  print_info "将执行以下操作（仅变更模块）："
  for m in "${to_source[@]}"; do
    print_info "  - ${m}: 卸载 deb → 拉取/更新源码子模块"
  done
  for p in "${to_clear[@]}"; do
    print_info "  - 清空子模块内容（改由 deb 提供）: ${p}"
  done
  for m in "${to_deb[@]}"; do
    print_info "  - ${m}: 安装 deb（通道: ${DEB_CHANNEL}）"
  done

  if [ "${#to_clear[@]}" -gt 0 ]; then
    if ! confirm_yn "确认清空上述源码目录内容？"; then
      print_warn "已取消（清空源码目录是破坏性操作）"
      return 0
    fi
  fi

  # 1) deb → source：仅卸载变更包 deb，仅拉取/更新变更子模块
  for m in "${to_source[@]}"; do
    uninstall_core_debs "${m}" || print_warn "卸载 ${m} deb 失败，继续..."
    init_module_submodules "$(module_short_to_path "${m}")"
  done

  # 2) source → deb：仅清空变更子模块内容，按依赖顺序一次性安装变更包 deb
  #    （必须一次性安装：若先装 arms 而 common 尚未安装，apt 会因依赖缺失失败）
  for p in "${to_clear[@]}"; do
    clear_submodule_content "${p}"
  done
  if [ "${#to_deb[@]}" -gt 0 ]; then
    local to_deb_list=""
    for m in "${to_deb[@]}"; do
      to_deb_list+="${to_deb_list:+,}${m}"
    done
    install_core_debs "${to_deb_list}" || print_error "安装核心 deb 失败（${to_deb_list}）"
  fi
}

flow_deb_only() {
  local only
  echo ""
  echo "当前已安装的核心 deb："
  show_installed_core_debs
  echo ""
  read -rp "选择要安装/更新的包（逗号分隔，如 ocs2,common；回车=全部）: " only
  only="$(echo "${only}" | tr -d '[:space:]')"

  prompt_channel
  if [ -z "${only}" ] || [[ ",${only}," == *,arms,* ]]; then
    prompt_arms_variant
  fi

  install_core_debs "${only}" || exit 1
}

flow_deb_uninstall() {
  local only
  echo ""
  echo "当前已安装的核心 deb："
  show_installed_core_debs
  echo ""
  read -rp "选择要卸载的包（逗号分隔，如 ocs2,common；回车=全部）: " only
  only="$(echo "${only}" | tr -d '[:space:]')"

  uninstall_core_debs "${only}" || exit 1
}

flow_submodule_only() {
  local m pkg
  echo ""
  echo "当前已安装的核心 deb："
  show_installed_core_debs
  echo ""
  echo "将不会拉取已安装 deb 对应模块的源码子模块"
  echo "（cvte_ros2_control / robot-descriptions-cvte 始终拉取源码）："
  for m in ocs2 arms common; do
    pkg="$(module_short_to_deb "${m}")"
    if module_is_deb_installed "${m}"; then
      echo "  - $(module_short_to_path "${m}")（${pkg} 已安装）"
      set_use_deb_for_module "${m}" 1
    else
      set_use_deb_for_module "${m}" 0
    fi
  done
  echo "  - src/cvte_ros2_control（始终源码）"
  echo "  - src/robot-descriptions-cvte（始终源码）"

  prompt_source_version
  prompt_source_branch_switch

  if ! confirm_yn "确认开始拉取/更新子模块？"; then
    echo "已取消"
    return 0
  fi

  init_workspace_submodules
}

flow_rosdep() {
  run_rosdep_install || exit 1
}

# ===================== 主入口 =====================

cd "${REPO_DIR}" || exit 1

if [ ! -d ".git" ]; then
  print_error "当前目录不是 git 仓库！"
  print_info "请先克隆 cvte-d3 分支："
  print_info "  git clone -b cvte-d3 https://github.com/fiveages-sim/open-deploy-ws.git cvte-deploy-ws"
  exit 1
fi

print_info "工作空间目录: ${REPO_DIR}"
echo ""

c="$(menu_select "请选择操作" 1 \
  "初始化工作空间（逐模块 source/deb）" \
  "切换安装方式（逐模块 source/deb/keep）" \
  "仅安装/更新核心 deb" \
  "卸载核心 deb" \
  "仅拉取/更新子模块" \
  "仅运行 rosdep")"

case "${c}" in
  2) flow_switch ;;
  3) flow_deb_only ;;
  4) flow_deb_uninstall ;;
  5) flow_submodule_only ;;
  6) flow_rosdep ;;
  *) flow_init ;;
esac

print_info ""
print_info "=========================================="
print_info "完成！"
print_info "=========================================="
print_info ""
print_info "后续步骤："
print_info "  1. source /opt/ros/${ROS_DISTRO}/setup.bash"
print_info "  2. ./quick_start.sh → 编译仿真/真机所需包"
print_info "     （CVTE 描述与 cvte_ros2_control 始终源码编译；核心模块由 deb 提供时跳过核心源码包）"
print_info ""
print_info "如需在源码与 deb 间切换，重新运行 ./init_repo.sh 并选择选项 2"
