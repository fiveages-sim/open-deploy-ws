#!/usr/bin/env bash
# 子模块操作（依赖 lib_common.sh；latest-tag/conf-tag 还需 lib_github.sh / lib_deb.sh）
# 全局：REPO_DIR（必填）、USE_DEB_OCS2 / USE_DEB_ARMS / USE_DEB_COMMON（0/1）、ARMS_VARIANT（full/standard）
# 源码版本模式（SOURCE_VERSION_MODE）：
#   pointer       当前子模块指针（superproject 记录的 gitlink）
#   conf-tag      deb_versions.conf 中固定的 tag
#   latest-tag    GitHub Latest 发布版 tag
#   latest-branch .gitmodules 指定分支的最新提交
#   SOURCE_SWITCH_BRANCH=1 时，latest-branch 模式检出为本地分支；默认 0（detached HEAD）
# 安全约束：
#   1) 固定版本（pointer / conf-tag / latest-tag）始终以 detached HEAD 精确检出，不移动本地分支；
#   2) 本地修改先 git stash 暂存、更新成功后恢复，绝不 reset --hard；
#   3) 顶层保护：若进入的 git 仓库就是工作空间自身，直接跳过。

SOURCE_VERSION_MODE="${SOURCE_VERSION_MODE:-pointer}"
SOURCE_SWITCH_BRANCH="${SOURCE_SWITCH_BRANCH:-0}"

# 列出 .gitmodules 中所有子模块路径
all_submodule_paths() {
  git config --file "${REPO_DIR}/.gitmodules" --get-regexp path 2>/dev/null | awk '{print $2}'
}

path_has_content() {
  local path="$1"
  [ -d "${REPO_DIR}/${path}" ] || return 1
  [ -n "$(ls -A "${REPO_DIR}/${path}" 2>/dev/null)" ]
}

path_is_git_checkout() {
  local path="$1"
  [ -e "${REPO_DIR}/${path}/.git" ] || return 1
  (cd "${REPO_DIR}/${path}" && git rev-parse --git-dir >/dev/null 2>&1)
}

# 读取 .gitmodules 中某个 path 的配置项（url / branch）
# $1 = 子模块路径  $2 = 配置键（url|branch）
submodule_config_value() {
  local path="$1" key="$2" f="${REPO_DIR}/.gitmodules"
  local section
  [ -f "${f}" ] || return 1
  section="$(git config -f "${f}" --get-regexp '^submodule\..*\.path$' 2>/dev/null \
    | awk -v p="${path}" '$2 == p { sub(/^submodule\./, "", $1); sub(/\.path$/, "", $1); print $1; exit }')"
  [ -n "${section}" ] || return 1
  git config -f "${f}" --get "submodule.${section}.${key}" 2>/dev/null
}

# 顶层子模块：已选 deb 的核心模块跳过；CVTE 描述与驱动始终作为源码拉取
should_skip_top_submodule() {
  local path="$1"
  case "${path}" in
    src/ocs2_ros2) [ "${USE_DEB_OCS2:-0}" -eq 1 ] && return 0 ;;
    src/arms_ros2_control) [ "${USE_DEB_ARMS:-0}" -eq 1 ] && return 0 ;;
    src/robot-descriptions-common) [ "${USE_DEB_COMMON:-0}" -eq 1 ] && return 0 ;;
  esac
  return 1
}

# 嵌套子模块：arms 源码模式时不初始化 hardwares/*
should_skip_nested_submodule() {
  local parent="$1" nested="$2"
  if [ "${parent}" = "src/arms_ros2_control" ] && [[ "${nested}" == hardwares/* ]]; then
    return 0
  fi
  return 1
}

source_version_label() {
  case "${1:-${SOURCE_VERSION_MODE}}" in
    pointer) echo "当前 gitmodules 指定的指针" ;;
    conf-tag) echo "conf 文件固定的 tag" ;;
    latest-tag) echo "最新发布版 tag" ;;
    latest-branch) echo "最新分支源码" ;;
    *) echo "${1:-${SOURCE_VERSION_MODE}}" ;;
  esac
}

set_source_version_mode() {
  case "${1:-}" in
    pointer|gitlink|current|1) SOURCE_VERSION_MODE="pointer" ;;
    conf-tag|conf|2) SOURCE_VERSION_MODE="conf-tag" ;;
    latest-tag|latest|release|3) SOURCE_VERSION_MODE="latest-tag" ;;
    latest-branch|branch|main|4) SOURCE_VERSION_MODE="latest-branch" ;;
    *)
      print_error "未知源码版本模式: ${1}（可用: pointer, conf-tag, latest-tag, latest-branch）"
      return 1
      ;;
  esac
  return 0
}

# 交互：选择源码子模块版本（默认 1=当前 gitmodules 指定指针）
prompt_source_version() {
  local c
  c="$(menu_select "请选择源码子模块版本" 1 \
    "当前 gitmodules 指定的指针（子模块记录的提交）" \
    "conf 文件固定的 tag（deb_versions.conf）" \
    "最新发布版 tag（GitHub Latest）" \
    "最新分支源码（.gitmodules 指定分支最新）")"
  case "${c}" in
    2) SOURCE_VERSION_MODE="conf-tag" ;;
    3) SOURCE_VERSION_MODE="latest-tag" ;;
    4) SOURCE_VERSION_MODE="latest-branch" ;;
    *) SOURCE_VERSION_MODE="pointer" ;;
  esac
  print_info "源码子模块版本: $(source_version_label "${SOURCE_VERSION_MODE}")"
}

# 交互：latest-branch 模式是否检出为分支（默认不切换，保持 detached HEAD）
prompt_source_branch_switch() {
  [ "${SOURCE_VERSION_MODE}" = "latest-branch" ] || return 0
  if confirm_yn "是否切换到 .gitmodules 指定分支（如 main/ros2；默认不切换，保持 detached HEAD）？"; then
    SOURCE_SWITCH_BRANCH=1
    print_info "子模块将检出并停留在对应分支"
  else
    SOURCE_SWITCH_BRANCH=0
    print_info "子模块保持 detached HEAD（最新分支提交）"
  fi
}

# 规范化 GitHub 仓库地址为 owner/repo
repo_url_to_slug() {
  local url="$1"
  url="${url%.git}"
  case "${url}" in
    git@github.com:*) echo "${url#git@github.com:}" ;;
    https://github.com/*) echo "${url#https://github.com/}" ;;
    http://github.com/*) echo "${url#http://github.com/}" ;;
    *) echo "" ;;
  esac
}

submodule_repo_slug() {
  local path="$1" url
  url="$(submodule_config_value "${path}" url 2>/dev/null || true)"
  [ -n "${url}" ] || return 1
  repo_url_to_slug "${url}"
}

# 从 deb_versions.conf 查找仓库对应的固定 tag；无条目返回非 0
submodule_conf_tag() {
  local path="$1" slug conf_file line prefix tag repo repo_norm
  slug="$(submodule_repo_slug "${path}")" || return 1
  [ -n "${slug}" ] || return 1
  conf_file="${DEB_CONF:-${REPO_DIR}/deb_versions.conf}"
  [ -f "${conf_file}" ] || return 1
  while IFS= read -r line || [ -n "${line}" ]; do
    line="${line%%#*}"
    line="$(trim "${line}")"
    [ -z "${line}" ] && continue
    IFS='|' read -r prefix tag repo <<< "${line}"
    tag="$(trim "${tag}")"
    repo="$(trim "${repo}")"
    repo_norm="${repo%.git}"
    if [ "${repo_norm}" = "${slug}" ]; then
      [ -z "${tag}" ] && tag="latest"
      printf '%s\n' "${tag}"
      return 0
    fi
  done < "${conf_file}"
  return 1
}

# 解析 conf 中可能出现的 latest / pre-release 浮动 tag
resolve_submodule_conf_tag() {
  local repo_slug="$1" tag="$2" label="${3:-${repo_slug}}"
  case "${tag}" in
    pre-release|prerelease|pre)
      command -v fetch_prerelease_tag >/dev/null 2>&1 || { print_error "缺少 fetch_prerelease_tag（需先 source lib_github.sh）"; return 1; }
      fetch_prerelease_tag "${repo_slug}" || {
        print_error "无法解析 ${label} 的 pre-release"
        return 1
      }
      ;;
    latest|"*")
      command -v fetch_latest_release_tag >/dev/null 2>&1 || { print_error "缺少 fetch_latest_release_tag（需先 source lib_github.sh）"; return 1; }
      fetch_latest_release_tag "${repo_slug}" || {
        print_error "无法解析 ${label} 的最新 release tag"
        return 1
      }
      ;;
    *) printf '%s\n' "${tag}" ;;
  esac
}

# 读取 superproject 记录的顶层子模块指针
submodule_pointer_sha() {
  local path="$1"
  git -C "${REPO_DIR}" ls-tree HEAD -- "${path}" 2>/dev/null | awk '{print $3}'
}

# 将顶层子模块切换到指定源码版本（保留本地修改）
# $1 = 子模块路径（相对 REPO_DIR）  $2 = 版本模式（默认 SOURCE_VERSION_MODE）
switch_submodule_version() {
  local path="$1" mode="${2:-${SOURCE_VERSION_MODE:-pointer}}"
  local dest="${REPO_DIR}/${path}"
  local pointer_sha="" repo_slug="" tag="" branch="" target_ref="" desc=""
  local stashed=0 stash_before stash_after

  [ -d "${dest}" ] || { print_warn "子模块路径不存在: ${path}"; return 0; }

  # 顶层保护：绝不操作工作空间自身所在仓库
  if [ -e "${dest}/.git" ] && [ "$(git -C "${dest}" rev-parse --show-toplevel 2>/dev/null || true)" = "${REPO_DIR}" ]; then
    print_warn "跳过 ${path}：它指向顶层工作空间仓库"
    return 0
  fi
  if ! path_is_git_checkout "${path}"; then
    print_warn "${path} 不是有效的 git 子模块，跳过"
    return 0
  fi

  pointer_sha="$(submodule_pointer_sha "${path}")"

  case "${mode}" in
    pointer)
      [ -n "${pointer_sha}" ] || { print_error "无法读取 ${path} 的子模块指针"; return 1; }
      target_ref="${pointer_sha}"
      desc="指针 ${pointer_sha:0:7}"
      ;;
    conf-tag)
      tag="$(submodule_conf_tag "${path}" 2>/dev/null || true)"
      if [ -z "${tag}" ]; then
        if [ -n "${pointer_sha}" ]; then
          print_warn "${path}: deb_versions.conf 无对应 tag，保持当前指针 ${pointer_sha:0:7}"
          tag=""
          target_ref="${pointer_sha}"
          desc="指针 ${pointer_sha:0:7}（无 conf tag）"
        else
          print_error "${path}: deb_versions.conf 无对应 tag，且无可用指针"; return 1
        fi
      else
        repo_slug="$(submodule_repo_slug "${path}" 2>/dev/null || true)"
        tag="$(resolve_submodule_conf_tag "${repo_slug}" "${tag}" "${path}")" || return 1
        target_ref="refs/tags/${tag}"
        desc="conf tag ${tag}"
      fi
      ;;
    latest-tag)
      repo_slug="$(submodule_repo_slug "${path}" 2>/dev/null || true)"
      tag=""
      if [ -n "${repo_slug}" ] && command -v fetch_latest_release_tag >/dev/null 2>&1; then
        tag="$(fetch_latest_release_tag "${repo_slug}" 2>/dev/null || true)"
      fi
      if [ -z "${tag}" ]; then
        if [ -n "${pointer_sha}" ]; then
          print_warn "${path}: 未获取到最新发布版 tag，回退到当前指针 ${pointer_sha:0:7}"
          target_ref="${pointer_sha}"
          desc="指针 ${pointer_sha:0:7}（无 release tag）"
        else
          print_error "${path}: 未获取到最新发布版 tag"; return 1
        fi
      else
        target_ref="refs/tags/${tag}"
        desc="最新发布 tag ${tag}"
      fi
      ;;
    latest-branch)
      branch="$(submodule_config_value "${path}" branch 2>/dev/null || true)"
      [ -n "${branch}" ] || branch="main"
      target_ref="refs/remotes/origin/${branch}"
      desc="分支 ${branch} 最新"
      ;;
    *)
      print_error "未知源码版本模式: ${mode}"; return 1
      ;;
  esac

  print_info "处理子模块: ${path}（${desc}）"
  if ! (
    cd "${dest}" || exit 1

    # 先刷新索引缓存，避免复制/解压导致 mtime/ctime 变化被误判为本地修改
    git update-index -q --refresh >/dev/null 2>&1 || true

    # 获取目标版本（网络失败时尽量复用本地已有 ref）
    case "${mode}" in
      latest-branch)
        if ! timeout 30 git fetch origin "refs/heads/${branch}:refs/remotes/origin/${branch}" >/dev/null 2>&1; then
          if git show-ref --verify --quiet "refs/remotes/origin/${branch}"; then
            print_warn "  ${path}: 拉取 origin/${branch} 失败，使用本地已有 origin/${branch}"
          else
            print_error "  ${path}: 拉取分支 ${branch} 失败"
            exit 1
          fi
        fi
        ;;
      conf-tag|latest-tag)
        if [ -n "${tag}" ]; then
          if ! git rev-parse --verify --quiet "refs/tags/${tag}^{commit}" >/dev/null 2>&1; then
            if ! timeout 30 git fetch origin "refs/tags/${tag}:refs/tags/${tag}" >/dev/null 2>&1; then
              print_error "  ${path}: 拉取 tag ${tag} 失败"
              exit 1
            fi
          fi
        fi
        ;;
      pointer)
        if ! git cat-file -e "${pointer_sha}^{commit}" 2>/dev/null; then
          timeout 30 git fetch origin >/dev/null 2>&1 || true
        fi
        if ! git cat-file -e "${pointer_sha}^{commit}" 2>/dev/null; then
          print_error "  ${path}: 缺少指针提交 ${pointer_sha}"
          exit 1
        fi
        ;;
    esac

    # 暂存本地修改（更新后恢复），绝不删除
    if ! git diff-index --quiet HEAD -- 2>/dev/null; then
      stash_before="$(git rev-parse --verify --quiet refs/stash || true)"
      print_warn "  ${path}: 检测到本地修改，先暂存（更新后恢复）..."
      if ! git stash push -m "Auto-stash before submodule update" >/dev/null 2>&1; then
        print_warn "  ${path}: 暂存失败，跳过更新以保留本地修改"
        exit 0
      fi
      stash_after="$(git rev-parse --verify --quiet refs/stash || true)"
      if [ -n "${stash_after}" ] && [ "${stash_after}" != "${stash_before}" ]; then
        stashed=1
      fi
    fi

    # 切换到目标版本
    case "${mode}" in
      latest-branch)
        if [ "${SOURCE_SWITCH_BRANCH:-0}" -eq 1 ]; then
          if git show-ref --verify --quiet "refs/heads/${branch}"; then
            git checkout -q "${branch}" || exit 1
            if ! git merge --ff-only "refs/remotes/origin/${branch}" >/dev/null 2>&1; then
              print_warn "  ${path}: 本地分支 ${branch} 无法快进（有本地提交或冲突），保留当前状态"
            fi
          else
            git checkout -q -B "${branch}" "refs/remotes/origin/${branch}" || exit 1
          fi
        else
          git checkout -q --detach "refs/remotes/origin/${branch}" || exit 1
        fi
        ;;
      conf-tag|latest-tag)
        if [ -n "${tag}" ]; then
          git checkout -q --detach "refs/tags/${tag}" || exit 1
        else
          git checkout -q --detach "${pointer_sha}" || exit 1
        fi
        ;;
      pointer)
        git checkout -q --detach "${pointer_sha}" || exit 1
        ;;
    esac

    # 恢复暂存的本地修改
    if [ "${stashed}" -eq 1 ]; then
      print_info "  ${path}: 恢复暂存的本地修改..."
      git stash pop >/dev/null 2>&1 \
        || print_warn "  ${path}: 暂存恢复失败（可手动执行: git -C \"${dest}\" stash pop）"
    fi
  ); then
    print_error "子模块更新失败: ${path}"
    return 1
  fi

  print_info "✓ ${path} -> $(git -C "${dest}" rev-parse --short HEAD) (${desc})"
  return 0
}

# 将子模块更新到当前分支最新（仅快进，不切换分支；本地修改 stash 恢复）
# 用于嵌套子模块（保留原有行为）
update_submodule_to_latest() {
  local path="$1"
  local stashed=0 stash_before stash_after

  if [ ! -d "${REPO_DIR}/${path}" ]; then
    print_warn "子模块路径不存在: ${path}"
    return 0
  fi

  print_info "处理子模块: ${path}"
  (
    cd "${REPO_DIR}/${path}" || { print_warn "无法进入目录 ${path}，跳过"; exit 0; }

    if ! git rev-parse --git-dir >/dev/null 2>&1; then
      print_warn "子模块 ${path} 不是有效的 git 仓库，跳过"
      exit 0
    fi

    # 顶层保护：绝不操作工作空间自身所在仓库
    if [ "$(git rev-parse --show-toplevel 2>/dev/null || true)" = "${REPO_DIR}" ]; then
      print_warn "跳过 ${path}：它指向顶层工作空间仓库（避免修改工作空间分支）"
      exit 0
    fi

    # 先刷新索引缓存，避免复制/解压导致 mtime/ctime 变化被误判为本地修改
    git update-index -q --refresh >/dev/null 2>&1 || true

    # 暂存本地修改（更新后恢复），绝不删除
    if ! git diff-index --quiet HEAD -- 2>/dev/null; then
      stash_before="$(git rev-parse --verify --quiet refs/stash || true)"
      print_warn "  检测到本地修改，先暂存（更新后恢复）..."
      if ! git stash push -m "Auto-stash before submodule update" >/dev/null 2>&1; then
        print_warn "  暂存失败，跳过更新以保留本地修改"
        exit 0
      fi
      stash_after="$(git rev-parse --verify --quiet refs/stash || true)"
      # 仅在 stash 确实创建成功时才标记为已暂存，避免空 stash 恢复报错
      if [ -n "${stash_after}" ] && [ "${stash_after}" != "${stash_before}" ]; then
        stashed=1
      fi
    fi

    print_info "  获取远程更新..."
    timeout 30 git fetch origin 2>/dev/null || print_warn "  获取远程更新失败，继续..."

    current_branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "HEAD")"
    if [ "${current_branch}" = "HEAD" ]; then
      # 游离 HEAD：仅尝试快进到 FETCH_HEAD，不切换分支
      git merge --ff-only FETCH_HEAD 2>/dev/null \
        && print_info "  已快进到远端提交" \
        || print_warn "  游离 HEAD 且无法快进，跳过（不改动分支）"
    elif git rev-parse --verify --quiet "refs/remotes/origin/${current_branch}" >/dev/null 2>&1; then
      print_info "  更新当前分支 ${current_branch} 到最新..."
      git merge --ff-only "origin/${current_branch}" 2>/dev/null \
        || print_warn "  无法快进更新（本地有未推送提交或冲突），保留当前状态"
    else
      print_warn "  远端无分支 origin/${current_branch}，跳过更新"
    fi

    # 恢复暂存的本地修改
    if [ "${stashed}" -eq 1 ]; then
      print_info "  恢复本地暂存的修改..."
      git stash pop 2>/dev/null \
        || print_warn "  暂存恢复失败（可手动执行: git -C \"${REPO_DIR}/${path}\" stash pop）"
    fi
  )
  print_info "✓ ${path} 已更新到当前分支最新（不改动分支）"
}

# 初始化/更新某个顶层子模块下的嵌套子模块（跳过 arms hardwares/*）
# $1 = 父路径（相对 REPO_DIR）
init_nested_submodules() {
  local parent_rel="$1"
  local parent_abs="${REPO_DIR}/${parent_rel}"
  local sub nested_rel

  [ -e "${parent_abs}/.git" ] && [ -f "${parent_abs}/.gitmodules" ] || return 0

  while IFS= read -r sub; do
    [ -n "${sub}" ] || continue
    if should_skip_nested_submodule "${parent_rel}" "${sub}"; then
      print_info "跳过嵌套子模块（arms 源码模式）: ${parent_rel}/${sub}"
      continue
    fi
    nested_rel="${parent_rel}/${sub}"
    git -C "${parent_abs}" submodule sync -- "${sub}" >/dev/null 2>&1 || true
    git -C "${parent_abs}" submodule update --init -- "${sub}" 2>/dev/null \
      || print_warn "初始化嵌套子模块失败: ${nested_rel}"

    # 固定版本模式：嵌套子模块保持父仓库记录的指针
    if [ "${SOURCE_VERSION_MODE}" = "latest-branch" ]; then
      update_submodule_to_latest "${nested_rel}"
    fi

    init_nested_submodules "${nested_rel}"
  done < <(git -C "${parent_abs}" config --file "${parent_abs}/.gitmodules" --get-regexp path 2>/dev/null | awk '{print $2}')
}

# 清空子模块目录内容但保留目录本身（用于源码 → deb 切换）
# $1 = 子模块路径（相对 REPO_DIR）
clear_submodule_content() {
  local path="$1"
  [ -d "${REPO_DIR}/${path}" ] || return 0
  print_info "清空子模块内容（保留目录）: ${path}"
  git -C "${REPO_DIR}" submodule deinit -f -- "${path}" >/dev/null 2>&1 || true
  # 删除目录内所有内容（含隐藏文件），目录本身保留
  find "${REPO_DIR}/${path}" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true
  rm -rf "${REPO_DIR}/.git/modules/${path}" 2>/dev/null || true
  print_info "✓ 已清空 ${path}"
}

# 模块安装状态：mixed（deb+源码都在）| deb | source | none
# $1 = 子模块路径  $2 = deb 包名
detect_module_state() {
  local path="$1" deb_pkg="$2"
  local has_deb=0 has_src=0
  is_pkg_installed "${deb_pkg}" && has_deb=1
  # arms 两个变体（full/standard）都算 arms deb
  if [ "${deb_pkg}" = "ros-${ROS_DISTRO}-arms-ros2-control-full" ] || [ "${deb_pkg}" = "ros-${ROS_DISTRO}-arms-ros2-control" ]; then
    is_pkg_installed "ros-${ROS_DISTRO}-arms-ros2-control" && has_deb=1
    is_pkg_installed "ros-${ROS_DISTRO}-arms-ros2-control-full" && has_deb=1
  fi
  path_is_git_checkout "${path}" && has_src=1
  if [ "${has_deb}" -eq 1 ] && [ "${has_src}" -eq 1 ]; then
    echo "mixed"
  elif [ "${has_deb}" -eq 1 ]; then
    echo "deb"
  elif [ "${has_src}" -eq 1 ]; then
    echo "source"
  else
    echo "none"
  fi
}

# 初始化并迭代更新所有非 deb 子模块（跳过 hardwares/*）
init_workspace_submodules() {
  local path
  local -a init_paths=()

  print_info "同步子模块配置..."
  git -C "${REPO_DIR}" submodule sync

  print_info "初始化顶层子模块（跳过已选 deb 的核心仓库）..."
  while IFS= read -r path; do
    [ -n "${path}" ] || continue
    should_skip_top_submodule "${path}" && continue
    init_paths+=("${path}")
  done < <(all_submodule_paths)

  if [ "${#init_paths[@]}" -gt 0 ]; then
    git -C "${REPO_DIR}" submodule update --init "${init_paths[@]}"
  else
    print_info "无需要初始化的源码子模块"
  fi

  print_info "将源码子模块切换到所选版本（$(source_version_label "${SOURCE_VERSION_MODE}")）..."
  for path in "${init_paths[@]}"; do
    switch_submodule_version "${path}" "${SOURCE_VERSION_MODE}" || return 1
    init_nested_submodules "${path}"
  done

  print_info ""
  print_info "当前子模块状态："
  git -C "${REPO_DIR}" submodule status
}

# 初始化并更新单个顶层子模块（含嵌套子模块）
# $1 = 顶层子模块路径（相对 REPO_DIR）
init_module_submodules() {
  local path="$1"
  print_info "拉取/更新子模块: ${path}（$(source_version_label "${SOURCE_VERSION_MODE}")）"
  git -C "${REPO_DIR}" submodule sync
  git -C "${REPO_DIR}" submodule update --init -- "${path}" \
    || print_warn "初始化 ${path} 失败"
  switch_submodule_version "${path}" "${SOURCE_VERSION_MODE}" || return 1
  init_nested_submodules "${path}"
}

# 仅对源码子模块路径运行 rosdep
run_rosdep_install() {
  local path
  local -a rosdep_paths=()

  print_info "运行 rosdep install（仅源码子模块路径）..."
  if ! command -v rosdep >/dev/null 2>&1; then
    print_error "未找到 rosdep，请先安装 ROS 环境后重试"
    print_info "  sudo apt install python3-rosdep"
    print_info "  sudo rosdep init && rosdep update"
    return 1
  fi

  while IFS= read -r path; do
    [ -n "${path}" ] || continue
    should_skip_top_submodule "${path}" && continue
    path_has_content "${path}" && rosdep_paths+=("${path}")
  done < <(all_submodule_paths)

  if [ "${#rosdep_paths[@]}" -eq 0 ]; then
    print_info "无源码路径需要 rosdep"
    return 0
  fi

  rosdep install --from-paths "${rosdep_paths[@]}" --ignore-src -r -y \
    || print_warn "rosdep 安装部分依赖失败，可稍后重试或检查 package.xml"
}
