#!/usr/bin/env bash
# memoZ skill: .memoZ/ 记忆体系的内容层机器校验（对应 sync.sh --check 的元数据校验）。
# 覆盖机器能判的防腐项，把体检清单里"数行数、对索引"这类活从人/agent 手里接过来。
#
# 用法: check.sh [项目根目录]（默认当前目录）
# 退出码: 0 = 无发现；1 = 有发现（逐条 WARN 输出）或 .memoZ/ 缺失
set -uo pipefail

ROOT="${1:-.}"
ROOT="${ROOT%/}"
MEMO="$ROOT/.memoZ"
SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 阈值与 SKILL.md 健康线保持一致，调阈值只改这里
IMPL_WARN=40       # impl 行数提醒线（自查：是否复述代码/混职责；单职责超线可接受）
IMPL_HARD=60       # impl 行数强提示线（疑似超职责，拆分或说明理由）
ARCH_LINES=60       # ARCHITECTURE 一页
PROGRESS_DOING=4    # PROGRESS"进行中"条数上限
PENDING_MERGE=4     # "待合并"堆积告警线
IMPL_FILES=12       # impl 文件总数告警线
STALE_DAYS=30       # 体检超期 / 草稿老化天数

FINDINGS=0
warn() { echo "WARN: $1"; FINDINGS=$((FINDINGS + 1)); }
shopt -s nullglob

[[ -d "$MEMO" ]] || { echo "MISSING: $MEMO 不存在（记忆体系未初始化或仍是旧版根目录布局，请先迁移到 .memoZ/）"; exit 1; }

# 1. AGENTS.md 章节一致性（复用 sync.sh --check，不重复实现）
if ! bash "$SKILL_DIR/sync.sh" --check "$ROOT" >/dev/null 2>&1; then
  warn "AGENTS.md 章节缺失/被篡改/过期 → 重跑 sync.sh 同步"
fi

# 提取 INDEX.md 的局部区块：主题词表 / 决策区（## 决策 与 ## 归档区 之间）/ 归档区（## 归档区 之后）。
# 决策区与归档区都有「| 编号」行，必须分区块解析，否则互相误报。
INDEX="$MEMO/decision/INDEX.md"
vocab=""
SECT_DECISION=""
SECT_ARCHIVE=""
if [[ -f "$INDEX" ]]; then
  vocab="$(awk '/^## 主题词表/{f=1;next} /^## /{f=0} f' "$INDEX" | grep -v '^（' | tr '/' '\n' | sed 's/^ *//; s/ *$//' | grep -v '^$')"
  SECT_DECISION="$(awk '/^## 决策/{f=1;next} /^## /{if(f)exit} f' "$INDEX")"
  SECT_ARCHIVE="$(awk '/^## 归档区/{f=1;next} f' "$INDEX")"
fi

# 2. decision/：活跃 ADR 落盘布局（ADR 按主题词表分类落盘 decision/<主题>/NNNN-标题.md）
adr_rels=()   # 相对 decision/ 的路径，如 存储与数据/0001-xxx.md
if [[ -d "$MEMO/decision" ]]; then
  for f in "$MEMO"/decision/[0-9]*.md; do
    warn "decision/${f##*/} 仍是平铺旧布局 → 按其主题字段移入 decision/<主题>/（编号不变，INDEX.md 无需改）"
  done
  for d in "$MEMO"/decision/*/; do
    topic="$(basename "${d%/}")"
    [[ "$topic" == "archive" ]] && continue
    if [[ -n "$vocab" ]] && ! grep -qxF "$topic" <<< "$vocab"; then
      warn "decision/$topic/ 不在 INDEX.md 主题词表中 → 不自造文件夹：先登记词表，或改用已有主题"
    fi
    n_files=0
    for f in "$d"[0-9]*.md; do
      rel="$topic/${f##*/}"
      adr_rels+=("$rel")
      n_files=$((n_files + 1))
      t_field="$(grep -m1 -oE '^- *主题[:：] *\S.*' "$f" | sed -E 's/^- *主题[:：] *//; s/ *$//')"
      if [[ -z "$t_field" ]]; then
        warn "decision/$rel 缺主题字段 → 补上（主题必须取自词表，且等于所在文件夹名）"
      elif [[ "$t_field" != "$topic" ]]; then
        warn "decision/$rel 主题字段「$t_field」与所在文件夹不一致 → 移入 decision/$t_field/ 或改主题字段"
      fi
    done
    [[ "$n_files" -gt 0 ]] || warn "decision/$topic/ 是空文件夹 → 主题文件夹按需创建，空的删掉"
  done
fi

# 3. decision/：决策区 INDEX ↔ 活跃 ADR 互查（只扫 ## 决策 区块）
if [[ -f "$INDEX" ]]; then
  if [[ "${#adr_rels[@]}" -gt 0 ]]; then
    for rel in "${adr_rels[@]}"; do
      n="${rel##*/}"; n="${n%%-*}"
      grep -qE "^\| *$n " <<< "$SECT_DECISION" || warn "decision/$rel 未登记 INDEX.md 决策区（漏登记）"
    done
  fi
  while read -r n; do
    hit=0
    for rel in "${adr_rels[@]}"; do
      case "${rel##*/}" in "$n"-*) hit=1; break ;; esac
    done
    [[ "$hit" -eq 1 ]] || compgen -G "$MEMO/decision/$n-*.md" >/dev/null || warn "INDEX.md 决策区行 $n 无对应 ADR 文件（幽灵条目）"
  done < <(grep -oE '^\| *[0-9]{4} ' <<< "$SECT_DECISION" | tr -d '| ')
else
  warn "decision/INDEX.md 缺失"
fi

# 4. 归档区（archive/）：布局 + INDEX 归档区 ↔ 档案文件互查
#    规范：archive/<主题>/<原编号>.md，文件名即原编号（4 位数字）；正文首行保留 # ADR-NNNN: 标题。
if [[ -f "$INDEX" ]] && [[ -z "$SECT_ARCHIVE" ]]; then
  if [[ -d "$MEMO/decision/archive" ]]; then
    warn "INDEX.md 没有 ## 归档区，但 decision/archive/ 存在 → 归档区应维护，或档案误入"
  fi
fi
if [[ -d "$MEMO/decision/archive" ]]; then
  # 4a. 平铺残留：archive 根不应有任何 .md
  while IFS= read -r -d '' f; do
    warn "archive 根仍有平铺残留 ${f##*/} → 按原主题移入 archive/<主题>/<原编号>.md"
  done < <(find "$MEMO/decision/archive" -maxdepth 1 -type f -name '*.md' -print0)
  # 4b. 按主题子目录
  arch_rels=()   # 相对 archive/ 的路径，如 存储与数据/0002.md
  while IFS= read -r -d '' d; do
    topic="$(basename "$d")"
    if [[ -n "$vocab" ]] && ! grep -qxF "$topic" <<< "$vocab"; then
      warn "archive/$topic/ 不在 INDEX.md 主题词表中 → 归档也应按主题归位，不自造文件夹"
    fi
    n_files=0
    while IFS= read -r -d '' f; do
      base="${f##*/}"
      if [[ ! "$base" =~ ^[0-9]{4}\.md$ ]]; then
        warn "archive/$topic/$base 文件名必须是 <原编号>.md（如 0017.md），便于 INDEX 归档区映射查找"
        continue
      fi
      n_files=$((n_files + 1))
      arch_rels+=("$topic/$base")
      n="${base%.md}"
      first="$(head -1 "$f")"
      if ! grep -qE "^# *ADR-$n([:：]|$)" <<< "$first"; then
        warn "archive/$topic/$base 正文首行未保留原编号标题 # ADR-$n:（映射查找会断）"
      fi
    done < <(find "$d" -maxdepth 1 -type f -name '*.md' -print0)
    [[ "$n_files" -gt 0 ]] || warn "archive/$topic/ 是空文件夹 → 空的删掉"
  done < <(find "$MEMO/decision/archive" -mindepth 1 -maxdepth 1 -type d -print0)
  # 4c. INDEX 归档区 ↔ 档案文件互查
  if [[ -f "$INDEX" && -n "$SECT_ARCHIVE" ]]; then
    for rel in "${arch_rels[@]}"; do
      n="${rel##*/}"; n="${n%.md}"
      grep -qE "^\| *$n " <<< "$SECT_ARCHIVE" || warn "archive/$rel 未登记 INDEX.md 归档区（漏登记）"
    done
    while read -r n; do
      hit=0
      for rel in "${arch_rels[@]}"; do
        [[ "${rel##*/}" == "$n.md" ]] && hit=1
      done
      [[ "$hit" -eq 1 ]] || warn "INDEX.md 归档区行 $n 无对应档案文件（幽灵条目）"
    done < <(grep -oE '^\| *[0-9]{4} ' <<< "$SECT_ARCHIVE" | tr -d '| ')
  fi
fi

# 5. decision/：草稿老化（mtime 超 STALE_DAYS，提醒用户核对——理由必须人来核）
if [[ "${#adr_rels[@]}" -gt 0 ]]; then
  for rel in "${adr_rels[@]}"; do
    f="$MEMO/decision/$rel"
    if grep -q '状态.*草稿' "$f" && [[ -n "$(find "$f" -mtime +$STALE_DAYS)" ]]; then
      warn "decision/$rel 草稿悬挂超 ${STALE_DAYS} 天 → 提醒用户核对，别让草稿烂在堆里"
    fi
  done
fi

# 6. impl/：单文件行数健康线 + 文件总数（含 conventions.md）
impl_count=0
for f in "$MEMO"/impl/*.md; do
  impl_count=$((impl_count + 1))
  lines="$(wc -l < "$f" | tr -d ' ')"
  if [ "$lines" -gt "$IMPL_HARD" ]; then
    warn "impl/$(basename "$f") ${lines} 行，超 ${IMPL_HARD} 行强提示线 → 疑似超职责，拆分或说明理由（以职责为准，不以行数为准）"
  elif [ "$lines" -gt "$IMPL_WARN" ]; then
    warn "impl/$(basename "$f") ${lines} 行，超 ${IMPL_WARN} 行提醒线 → 自查是否复述代码/混职责；单职责超线可接受并在文档内批注理由"
  fi
done
[[ "$impl_count" -le "$IMPL_FILES" ]] || warn "impl/ 共 ${impl_count} 个文件（>${IMPL_FILES}）→ 在镜像代码结构的信号，退一步合并"

# 7. ARCHITECTURE.md：一页以内
if [[ -f "$MEMO/ARCHITECTURE.md" ]]; then
  arch_lines="$(wc -l < "$MEMO/ARCHITECTURE.md" | tr -d ' ')"
  [[ "$arch_lines" -le "$ARCH_LINES" ]] || warn "ARCHITECTURE.md ${arch_lines} 行，超一页（${ARCH_LINES} 行）→ 只留入口地图，超过就删"
else
  warn "ARCHITECTURE.md 缺失"
fi

# 8. PROGRESS.md：进行中条数 / 待合并堆积
if [[ -f "$MEMO/PROGRESS.md" ]]; then
  doing="$(awk '/^## /{ sec = ($0 ~ /进行中/) ? 1 : 0 } sec && /^- /{ n++ } END{ print n + 0 }' "$MEMO/PROGRESS.md")"
  [[ "$doing" -le "$PROGRESS_DOING" ]] || warn "PROGRESS.md「进行中」共 ${doing} 条（>${PROGRESS_DOING}）→ 该收口或拆分"
  pending="$(grep -c '待合并' "$MEMO/PROGRESS.md" || true)"
  [[ "$pending" -le "$PENDING_MERGE" ]] || warn "PROGRESS.md「待合并」共 ${pending} 条（>${PENDING_MERGE}）→ 合并节奏可能已停，提醒用户处理"
else
  warn "PROGRESS.md 缺失"
fi

# 9. 体检超期（.last-audit 由体检收尾时覆写）
AUDIT="$MEMO/.last-audit"
if [[ ! -f "$AUDIT" ]]; then
  warn ".memoZ/.last-audit 不存在 → 从未体检或记录丢失，建议做一次记忆体检"
elif [[ -n "$(find "$AUDIT" -mtime +$STALE_DAYS)" ]]; then
  warn "距上次体检超 ${STALE_DAYS} 天 → 建议做一次记忆体检"
fi

# 10. 易碎行号："文件:行" 写进文档的瞬间就是负债（archive/ 不查；含 // 的是 URL 的 host:port，不算）
fragile="$(grep -rnoE '[A-Za-z0-9_./-]+\.[A-Za-z0-9]+:[0-9]+' "$MEMO" --include='*.md' --exclude-dir=archive | grep -vE '//|([0-9]{1,3}\.){3}[0-9]{1,3}:[0-9]+' | head -10 || true)"
[[ -z "$fragile" ]] || warn "疑似「文件:行」行号（一改就过期，写接口名不写行号）:
$fragile"

if [[ "$FINDINGS" -eq 0 ]]; then
  echo "OK: .memoZ/ 机器校验通过"
  exit 0
fi
echo "---"
echo "共 ${FINDINGS} 项发现（均为健康线告警，按 SKILL.md 对应规则处理）"
exit 1
