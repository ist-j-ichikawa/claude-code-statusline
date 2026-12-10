#!/bin/bash
# Built against Claude Code 2.1.335
set -uo pipefail
readonly RST=$'\033[0m' YLW=$'\033[33m' RED=$'\033[31m'
readonly CTX_OK=$'\033[38;5;82m'
readonly DIM=$'\033[2m'
readonly ANTH=$'\033[38;5;180m' BDCK=$'\033[38;5;72m' VTEX=$'\033[38;5;33m' FNDY=$'\033[38;5;39m'
readonly GIT=$'\033[38;5;202m'
readonly DIFF_ADD=$'\033[38;5;71m'
readonly DIFF_DEL=$'\033[38;5;203m'
readonly FABLE_PAL=(98 140 182)
readonly OPUS_PAL=(130 173 215)
readonly SONNET_PAL=(25 68 110 153)
readonly HAIKU_PAL=(168 175 222)
readonly MODEL_LATEST=("opus 5.5" "sonnet 5.5" "haiku 5.5" "fable 5.2")
readonly MODEL_OLD=$'\033[38;5;244m'
readonly DIMVER=$'\033[38;5;248m'
readonly VEROLD="$RED"
readonly EFFORT_LOW=$'\033[38;5;178m'
readonly EFFORT_MED=$'\033[38;5;71m'
readonly EFFORT_HIGH=$'\033[38;5;105m'
readonly EFFORT="$EFFORT_HIGH"
readonly EFFORT_XHIGH=$'\033[38;5;99m'
readonly EFFORT_MAX_PAL=(99 170 209)

readonly FAST=$'\033[38;5;190m'
readonly SPEND=$'\033[38;5;220m'  # 将来の usage credits 用に予約
readonly COST=$'\033[38;5;179m'

readonly WT_MARKER='/.claude/worktrees/'

has_val() { [[ -n "$1" && "$1" != "null" ]]; }

# パレットは ${PAL[@]+"${PAL[@]}"} で渡す（3.2 の set -u は空配列の "${a[@]}" で落ちる）
gradient() { _paint 1 "$@"; }
_paint() {
  local _sweep=$1 _vn="$2" _txt="$3" _out="" _i _len=${#3} _idx
  shift 3
  local _pal=("$@") _n=$#
  (( _n == 0 )) && { printf -v "$_vn" '%s' "$_txt"; return; }
  # 三項演算子にしない（3.2 は未選択の分岐も評価して 0 除算で落ちる）
  local _den=$(( 2 * (_len - 1) ))
  for ((_i=0; _i<_len; _i++)); do
    if   ((_sweep && _den > 0)); then _idx=$(( (2 * _i * (_n - 1) + _len - 1) / _den ))
    elif ((_sweep));             then _idx=0
    else                              _idx=$(( _i % _n )); fi
    _out+=$'\033[38;5;'"${_pal[_idx]}"'m'"${_txt:_i:1}"
  done
  printf -v "$_vn" '%s%s' "$_out" "$RST"
}

model_key() {
  local _s="$2|${3:-}" _t _mi _out=""
  shopt -s nocasematch
  for _t in fable opus sonnet haiku; do
    [[ "$_s" == *"$_t"* ]] || continue
    if [[ "$_s" =~ $_t[-\ ]([0-9]+)([-.][0-9]+)? ]]; then
      _out="$_t ${BASH_REMATCH[1]}"
      # minor の無い tier の dated id（claude-opus-4-20250514）は第 2 group に日付が入るので捨てる
      _mi="${BASH_REMATCH[2]}"
      [[ ${#_mi} -le 3 ]] && _out="$_out${_mi/-/.}"
    else
      _out="$_t"          # 版が読めない ("Opus" 単体等) — グレーにせず tier の色
    fi
    break
  done
  shopt -u nocasematch
  printf -v "$1" '%s' "$_out"
}

model_color() {
  local _ms="$2" _key _t _lv
  model_key _key "$2" "${3:-}"
  if [[ "$_key" == *" "* ]]; then
    for _lv in ${MODEL_LATEST[@]+"${MODEL_LATEST[@]}"}; do
      _t="${_lv%% *}"
      [[ "${_key%% *}" == "$_t" ]] || continue
      if ver_older "${_key#* }" "${_lv#* }"; then
        printf -v "$1" '%s' "${MODEL_OLD}${_ms}${RST}"; return 0
      fi
      break
    done
  fi
  case "$_key" in
    fable*)  gradient "$1" "$_ms" ${FABLE_PAL[@]+"${FABLE_PAL[@]}"} ;;
    opus*)   gradient "$1" "$_ms" ${OPUS_PAL[@]+"${OPUS_PAL[@]}"} ;;
    sonnet*) gradient "$1" "$_ms" ${SONNET_PAL[@]+"${SONNET_PAL[@]}"} ;;
    haiku*)  gradient "$1" "$_ms" ${HAIKU_PAL[@]+"${HAIKU_PAL[@]}"} ;;
    *)       printf -v "$1" '%s' "$_ms" ;;
  esac
}

fmt_ctx_size() {
  format_tokens "$1" "$2"
  local _v="${!2}"
  printf -v "$2" '%s' "${_v/.0/}"
}

# 公式名は Free / Pro / Max / Ultra / Team / Enterprise。Keychain は旧名のまま
# （subscriptionType=max、rateLimitTier=default_claude_max_5x / _20x）なので表示側で畳む。
# rateLimitTier は未文書で増えうるので値を列挙せず、suffix が Nx かだけ見る（Enterprise も _max_5x を持つ）。
plan_label() {
  local _st="$2" _rt="$3" _name _tier=""
  case "$_st" in
    free)       _name="Free" ;;
    pro)        _name="Pro" ;;
    max)        _name="Max" ;;
    team)       _name="Team" ;;
    enterprise) _name="Enterprise" ;;
    *)          _name="$_st" ;;
  esac
  local _sfx="${_rt##*_}"
  if [[ "$_sfx" == *x && "${_sfx%x}" =~ ^[0-9]+$ ]]; then _tier=" $_sfx"; fi
  # Max と Ultra は倍率を名前が持つので付けない（旧 Max 20x = Ultra）。知らない倍率は Max Nx のまま出す。
  case "$_st:$_tier" in
    "max: 5x") _tier="" ;;
    "max: 20x") _name="Ultra"; _tier="" ;;
    ultra:*) _name="Ultra"; _tier="" ;;
  esac
  printf -v "$1" '%s%s' "$_name" "$_tier"
}

effort_color() {
  case "$2" in
    low)    printf -v "$1" '%s' "${EFFORT_LOW}$2${RST}" ;;
    medium) printf -v "$1" '%s' "${EFFORT_MED}$2${RST}" ;;
    high)   printf -v "$1" '%s' "${EFFORT_HIGH}$2${RST}" ;;
    xhigh)  printf -v "$1" '%s' "${EFFORT_XHIGH}$2${RST}" ;;
    max)    gradient "$1" "$2" ${EFFORT_MAX_PAL[@]+"${EFFORT_MAX_PAL[@]}"} ;;
    *)      printf -v "$1" '%s' "${EFFORT}$2${RST}" ;;
  esac
}

ver_older() {
  local i av bv arest="$1" brest="$2"
  for i in 1 2 3; do
    av="${arest%%.*}" bv="${brest%%.*}"
    [[ "$av" =~ ^[0-9]+$ && "$bv" =~ ^[0-9]+$ ]] || return 1
    # 10# で基数を固定する（2.1.08 を 8 進と読むと毎描画 stderr に漏れる）
    ((10#$av < 10#$bv)) && return 0
    ((10#$av > 10#$bv)) && return 1
    [[ "$arest" == *.* ]] && arest="${arest#*.}" || arest=0
    [[ "$brest" == *.* ]] && brest="${brest#*.}" || brest=0
  done
  return 1
}

braille_bar() {
  local pct=$1 width=5
  [[ "$pct" =~ ^[0-9]+$ ]] && pct=$((10#$pct))
  [[ "$pct" =~ ^[0-9]+$ ]] || { printf -v "$2" '%s' '     '; return; }
  local b0=' ' b1='⣀' b2='⣄' b3='⣤' b4='⣦' b5='⣶' b6='⣷' b7='⣿'
  local _bb="" level=$((pct * width * 7 / 100)) i seg varname
  ((level > width * 7)) && level=$((width * 7))
  ((level < 0)) && level=0
  for ((i = 0; i < width; i++)); do
    seg=$((level - i * 7))
    ((seg < 0)) && seg=0
    ((seg > 7)) && seg=7
    varname="b${seg}"
    _bb+="${!varname}"
  done
  printf -v "$2" '%s' "$_bb"
}

color_by_threshold() {
  local val=$1 hi=$2 mid=$3
  [[ "$val" =~ ^[0-9]+$ ]] && val=$((10#$val))   # ゼロ埋めを 8 進に読ませない
  [[ "$val" =~ ^[0-9]+$ ]] || { printf -v "$4" '%s' "$DIM"; return; }
  if ((val >= hi)); then printf -v "$4" '%s' "$RED"
  elif ((val >= mid)); then printf -v "$4" '%s' "$YLW"
  else printf -v "$4" '%s' "$CTX_OK"; fi
}

format_tokens() {
  local tok=$1
  [[ "$tok" =~ ^[0-9]+$ ]] || { printf -v "$2" '%s' '?'; return; }
  if ((tok >= 1000000)); then printf -v "$2" '%d.%dM' $((tok / 1000000)) $((tok % 1000000 / 100000))
  elif ((tok >= 1000)); then printf -v "$2" '%d.%dk' $((tok / 1000)) $((tok % 1000 / 100))
  else printf -v "$2" '%d' "$tok"
  fi
}


# --subagent で呼ばれたら何も出さない（出すと本体が non-JSON line として行ごとにログへ書く）
[[ "${1:-}" == "--subagent" ]] && exit 0

readonly CONFIG_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

# 資格情報と Keychain の suffix は上流では CLAUDE_SECURESTORAGE_CONFIG_DIR 側で決まる（定義済みなら空でも優先）。
# hash の元は env の値そのまま（上流は NFC 正規化だけで、パス解決も末尾 / の除去もしない）。
if [[ -n "${CLAUDE_SECURESTORAGE_CONFIG_DIR+x}" ]]; then
  readonly SECURESTORAGE_DIR="${CLAUDE_SECURESTORAGE_CONFIG_DIR:-$HOME/.claude}"
  readonly SECURESTORAGE_HASH_DIR="${CLAUDE_SECURESTORAGE_CONFIG_DIR}"
else
  readonly SECURESTORAGE_DIR="$CONFIG_DIR"
  readonly SECURESTORAGE_HASH_DIR="${CLAUDE_CONFIG_DIR:+$CONFIG_DIR}"
fi

readonly COLD=$'\033[38;5;111m'
readonly CACHE_WARM=$'\033[38;5;209m'
readonly LIMIT_COL=$'\033[38;5;116m'


readonly CACHE_BASE="${CLAUDE_STATUSLINE_V2_CACHE_DIR:-${TMPDIR:-/tmp}/claude-statusline-v2-$UID}"
_cfgk="${CONFIG_DIR//\//_}"
if [[ "$SECURESTORAGE_HASH_DIR" != "${CLAUDE_CONFIG_DIR:+$CONFIG_DIR}" ]]; then
  _cfgk="${_cfgk}__${SECURESTORAGE_HASH_DIR//\//_}"
fi
readonly CFG_KEY="$_cfgk"
readonly ACCT_CACHE="${CACHE_BASE}/account${CFG_KEY}"
readonly LIMIT_HI=90
readonly ACCT_TTL=300
readonly ACCT_MAX_AGE=86400
readonly ACCT_SCHEMA=1
# US は printf の書式に直接埋めない（クォートが閉じてリテラルの $037 を書く）
readonly _USEP=$'\037'

# 入れ子の index は各段に ?（? は直前の 1 段にしか効かない）。// "" は型変更を防がないので算術と時刻整形は type != "number" で守る。
# boolean は == false / == true で読む（// は false を absent に畳む）。
model="" model_id="" effort_level="" current_dir="." wt_name="" used_pct="" ctx_size=0
five_pct="" five_at="" seven_pct="" seven_at="" session_id="" session_name="" cc_version="" cost_cents=0
pc_state="" pc_cause="" pc_ttl="" pc_ep="" pc_exp="" pc_ml="" pc_mt="" pc_detail="" _NOW=0 fast_mode=false _jq_ok=1
tz_setting="" tf_setting="" five_ep="" seven_ep=""
# settings は --rawfile + fromjson? で開く（--slurpfile は壊れた JSON で抽出ごと abort する）。fromjson? は [] や 5 を通し、
# 素の形では空ストリームになって @sh の行が消えるので objects // {} で受ける。--rawfile は実在するファイルを要求する。
_settings_file="${CONFIG_DIR}/settings.json"
[[ -f "$_settings_file" && -r "$_settings_file" ]] || _settings_file=/dev/null
_jq=$(jq -r --rawfile _settings "$_settings_file" '
  (($_settings | fromjson? | objects) // {}) as $cfg
  | @sh "tz_setting=\($cfg.timeZone // "" | tostring)",
  @sh "tf_setting=\($cfg.timeFormat // "" | tostring)",
  @sh "model=\(.model?.display_name? // "" | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "model_id=\(.model?.id? // "" | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "effort_level=\(.effort?.level? // "" | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "current_dir=\(.workspace?.current_dir? // .cwd? // "." | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "wt_name=\(.worktree?.name? // "" | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "used_pct=\(.context_window?.used_percentage? // null | if type != "number" then "" else round end)",
  @sh "ctx_size=\(.context_window?.context_window_size? // 0 | if type != "number" then 0 else floor end)",
  @sh "five_pct=\(.rate_limits?.five_hour?.used_percentage? // null | if type != "number" then "" else round end)",
  @sh "five_ep=\(.rate_limits?.five_hour?.resets_at? // null | if type != "number" then "" else floor end)",
  @sh "five_at=\(.rate_limits?.five_hour?.resets_at? // null | if type != "number" then "" elif . <= now then "now" else (((. + 30) / 60 | floor) * 60 | strflocaltime("%H:%M")) end)",
  @sh "seven_pct=\(.rate_limits?.seven_day?.used_percentage? // null | if type != "number" then "" else round end)",
  @sh "seven_ep=\(.rate_limits?.seven_day?.resets_at? // null | if type != "number" then "" else floor end)",
  @sh "seven_at=\(.rate_limits?.seven_day?.resets_at? // null | if type != "number" then "" elif . <= now then "now" else (((. + 30) / 60 | floor) * 60 | strflocaltime("%w %H:%M")) end)",
  @sh "session_id=\(.session_id? // "" | tostring | if test("^[0-9A-Za-z-]+$") then . else "" end)",
  @sh "session_name=\(.session_name? // "" | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "cost_cents=\(.cost?.total_cost_usd? // 0 | if type != "number" then 0 else . * 100 | round end)",
  @sh "fast_mode=\(.fast_mode? == true)",
  @sh "pc_state=\(if (.prompt_cache|type) == "object" then (if .prompt_cache.caching_observed == false then "" elif .prompt_cache.warm == false then "cold" else "warm" end) else "" end)",
  @sh "pc_cause=\((.prompt_cache?.last_miss_cause?.causes? // []) | if type != "array" or length == 0 then "" else (.[0] | tostring | gsub("[[:cntrl:]]"; " ")) end)",
  @sh "pc_ttl=\(.prompt_cache?.ttl? // "" | tostring | if test("^[0-9]+[smh]$") then . else "" end)",
  @sh "pc_ep=\(.prompt_cache?.expires_at? // null | if type != "number" then "" else floor end)",
  @sh "pc_exp=\(.prompt_cache?.expires_at? // null | if type != "number" or . <= now then "" else ((. / 60 | floor) * 60 | strflocaltime("%H:%M")) end)",
  @sh "pc_ml=\(.prompt_cache?.last_miss_at? // null | if type != "number" or (now - .) < 0 or (now - .) >= 300 then "" else floor end)",
  @sh "pc_mt=\(.prompt_cache?.last_miss_at? // null | if type != "number" or (now - .) < 0 or (now - .) >= 300 then "" else ((. / 60 | floor) * 60 | strflocaltime("%H:%M")) end)",
  @sh "pc_detail=\((.prompt_cache?.last_miss_cause? // null) | if type != "object" then "" else
    ((.causes? // []) | if type == "array" and length > 0 then (.[0] | tostring) else "" end) as $c0
    | if $c0 == "tools_changed" then
        [(.tools_added? | if type == "number" and . > 0 then "+\(floor)" else empty end),
         (.tools_removed? | if type == "number" and . > 0 then "-\(floor)" else empty end)] | join(" ")
      else "" end end)",
  @sh "cc_version=\(.version? // "" | tostring | gsub("[[:cntrl:]]"; " "))",
  @sh "_NOW=\(now|floor)"
' 2>/dev/null) && eval "$_jq" || _jq_ok=""
# jq は空の stdin で rc=0 のまま何も出さないので、出力が空のときも失敗とみなす
[[ -n "$_jq" ]] || _jq_ok=""

# 曜日は %w から固定の英語名で引く（%a は LC_TIME 依存）。不正な TZ は libc が黙って UTC にするが、
# 本体はシステムのゾーンに戻るので落とす（-f だけでは zone.tab のような TZif でない通常ファイルを通すので TZif マジックで見る）。
readonly WDAY=(Sun Mon Tue Wed Thu Fri Sat)
_tz="" _tf12="" _tfz=""
case "$tf_setting" in
  24-hour-utc) _tz="UTC"; _tfz="Z" ;;
  12-hour)     _tf12=1 ;;
esac
if [[ -z "$_tz" ]]; then
  case "$tz_setting" in
    ""|*..*|/*|:*) : ;;
    *) if [[ -f "/usr/share/zoneinfo/$tz_setting" ]]; then
         # -f で gate する（read < f 2>/dev/null ではリダイレクト自身の失敗を黙らせられない）
         IFS= read -r -n 4 _magic < "/usr/share/zoneinfo/$tz_setting" || _magic=""
         [[ "$_magic" == TZif ]] && _tz="$tz_setting"
       fi ;;
  esac
fi
if [[ -n "$_tz" ]]; then
  export TZ="$_tz"
  _rt=$(jq -rn --arg fe "$five_ep" --arg se "$seven_ep" --arg pe "$pc_ep" --arg pm "$pc_ml" '
    @sh "five_at=\($fe | if . == "" then "" else tonumber | if . <= now then "now" else (((. + 30) / 60 | floor) * 60 | strflocaltime("%H:%M")) end end)",
    @sh "seven_at=\($se | if . == "" then "" else tonumber | if . <= now then "now" else (((. + 30) / 60 | floor) * 60 | strflocaltime("%w %H:%M")) end end)",
    @sh "pc_exp=\($pe | if . == "" then "" else tonumber | if . <= now then "" else ((. / 60 | floor) * 60 | strflocaltime("%H:%M")) end end)",
    @sh "pc_mt=\($pm | if . == "" then "" else tonumber | ((. / 60 | floor) * 60 | strflocaltime("%H:%M")) end)"
  ' 2>/dev/null) && eval "$_rt" || true
fi

fmt_time() {
  local _v="$2"
  if [[ -z "$_v" || "$_v" == now ]]; then printf -v "$1" '%s' "$_v"; return; fi
  local _wd="" _hm="$_v"
  if [[ "$_v" =~ ^([0-6])" "(.*)$ ]]; then
    _wd="${WDAY[${BASH_REMATCH[1]}]} "; _hm="${BASH_REMATCH[2]}"
  fi
  if [[ -n "$_tf12" && "$_hm" == *:* ]]; then
    local _h="${_hm%%:*}" _ap="AM"
    local _m="${_hm#*:}"
    _h=$((10#$_h))
    ((_h >= 12)) && _ap="PM"
    ((_h > 12)) && _h=$((_h - 12))
    ((_h == 0)) && _h=12
    _hm="${_h}:${_m} ${_ap}"
  fi
  printf -v "$1" '%s' "${_wd}${_hm}${_tfz}"
}
fmt_time five_at "$five_at"
fmt_time seven_at "$seven_at"
fmt_time pc_exp "$pc_exp"
fmt_time pc_mt "$pc_mt"
[[ "$cost_cents" =~ ^[0-9]+$ ]] || cost_cents=0
[[ "$_NOW" =~ ^[0-9]+$ ]] || _NOW=0

# 宛先は sessions/<pid>.json の name（stdin の session_name は表示名で宛先ではない）。formerNames から先は過去の名前なので捨てる。
peer=""
if has_val "$session_id"; then
  for _sf in "${CONFIG_DIR}"/sessions/*.json; do
    [[ -r "$_sf" ]] || continue
    IFS= read -r _sl < "$_sf" || true
    [[ "$_sl" == *"\"sessionId\":\"${session_id}\""* ]] || continue
    _sl="${_sl%%'"formerNames"'*}"
    [[ "$_sl" == *'"name":"'* ]] || continue
    peer="${_sl#*'"name":"'}"; peer="${peer%%'"'*}"
    break
  done
fi
[[ "$peer" == *\\* ]] && peer=""
[[ -n "$peer" && "$peer" == "$session_name" ]] && peer=""

# 判定は model_id（display_name には別名が入りうる）
provider=""
if [[ "$model_id" =~ ^(global|jp|us-gov|us|eu|au|apac)\. ]] \
   || [[ "${CLAUDE_CODE_USE_BEDROCK:-}" == "1" ]] || [[ "${CLAUDE_CODE_USE_MANTLE:-}" == "1" ]]; then
  provider="bedrock"
elif [[ "${CLAUDE_CODE_USE_VERTEX:-}" == "1" ]];  then provider="vertex"
elif [[ "${CLAUDE_CODE_USE_FOUNDRY:-}" == "1" ]]; then provider="foundry"
fi

_C_plan="" _C_tier="" _C_tz="" _C_lim="" _C_at_plan=0 _C_at_lim=0 _C_ok_plan=0 _C_ok_lim=0
read_acct_cache() {
  _C_plan="" _C_tier="" _C_tz="" _C_lim="" _C_at_plan=0 _C_at_lim=0 _C_ok_plan=0 _C_ok_lim=0
  [[ -r "$ACCT_CACHE" ]] || return 0
  local _k="" _a="" _b="" _c="" _sc="" _has_ok=""
  # 末尾改行の無い行は read が rc=1 を返すので || [[ -n "$_k" ]]
  while IFS=$'\037' read -r _k _a _b _c || [[ -n "$_k" ]]; do
    case "$_k" in
      schema)    _sc="$_a" ;;
      plan)      _C_plan="$_a" ;;
      tier)      _C_tier="$_a" ;;
      tz)        _C_tz="$_a" ;;
      at.plan)   _C_at_plan="$_a" ;;
      at.limits) _C_at_lim="$_a" ;;
      ok.plan)   _C_ok_plan="$_a"; _has_ok=1 ;;
      ok.limits) _C_ok_lim="$_a"; _has_ok=1 ;;
      limit)     [[ -n "$_a" ]] && _C_lim="${_C_lim}${_C_lim:+$'\n'}${_a}${_USEP}${_b}${_USEP}${_c}" ;;
    esac
  done < "$ACCT_CACHE"
  if [[ "$_sc" != "$ACCT_SCHEMA" ]]; then
    _C_plan="" _C_tier="" _C_tz="" _C_lim="" _C_at_plan=0 _C_at_lim=0 _C_ok_plan=0 _C_ok_lim=0
    return 0
  fi
  [[ "$_C_at_plan" =~ ^[0-9]+$ ]] || _C_at_plan=0
  [[ "$_C_at_lim"  =~ ^[0-9]+$ ]] || _C_at_lim=0
  [[ "$_C_ok_plan" =~ ^[0-9]+$ ]] || _C_ok_plan=0
  [[ "$_C_ok_lim"  =~ ^[0-9]+$ ]] || _C_ok_lim=0
  if [[ -z "$_has_ok" ]]; then _C_ok_plan="$_C_at_plan"; _C_ok_lim="$_C_at_lim"; fi
  [[ "$_C_tz" == "$_tz" ]] || { _C_lim=""; _C_at_lim=0; }
  return 0
}

write_acct_cache() {
  local _o="" _rest="$_C_lim" _l
  _o="schema${_USEP}${ACCT_SCHEMA}"$'\n'
  _o="${_o}tz${_USEP}${_tz}"$'\n'
  _o="${_o}plan${_USEP}${_C_plan}"$'\n'
  _o="${_o}tier${_USEP}${_C_tier}"$'\n'
  _o="${_o}at.plan${_USEP}${_C_at_plan}"$'\n'
  _o="${_o}at.limits${_USEP}${_C_at_lim}"$'\n'
  _o="${_o}ok.plan${_USEP}${_C_ok_plan}"$'\n'
  _o="${_o}ok.limits${_USEP}${_C_ok_lim}"$'\n'
  while [[ -n "$_rest" ]]; do
    _l="${_rest%%$'\n'*}"
    if [[ "$_rest" == *$'\n'* ]]; then _rest="${_rest#*$'\n'}"; else _rest=""; fi
    [[ -n "$_l" ]] && _o="${_o}limit${_USEP}${_l}"$'\n'
  done
  local _t="${ACCT_CACHE}.tmp-$$"
  printf '%s' "$_o" > "$_t" && mv "$_t" "$ACCT_CACHE"
}

plan_type="" rate_tier="" scoped=""
fetch_account() {
  [[ -z "$provider" ]] || return 0
  read_acct_cache
  plan_type="$_C_plan" rate_tier="$_C_tier" scoped="$_C_lim"
  (( _NOW - _C_ok_plan > ACCT_MAX_AGE )) && { plan_type="" rate_tier=""; }
  (( _NOW - _C_ok_lim  > ACCT_MAX_AGE )) && scoped=""
  local _need=""
  (( _NOW - _C_at_plan > ACCT_TTL )) && _need=1
  (( _NOW - _C_at_lim  > ACCT_TTL )) && _need=1
  if [[ -n "$_need" && -z "${CLAUDE_STATUSLINE_NO_NET:-}" ]]; then
    # BSD の mkdir -p -m は最後の 1 段にしか mode を当てない（親は既存の $TMPDIR を前提にしている）
    [[ -d "$CACHE_BASE" ]] || mkdir -p -m 700 "$CACHE_BASE" 2>/dev/null
    _refresh_account() (
      local _blob="" _rec="" _tok="" _plan="" _tier="" _out="" _lim="" _lim_ok=""
      _C_at_plan="$_NOW"; _C_at_lim="$_NOW"
      write_acct_cache
      local _svc="Claude Code-credentials" _hd="$SECURESTORAGE_HASH_DIR"
      # Keychain のサービス名は config dir の sha256 先頭 8 桁で変わる。算出できなければ別アカウントを読まないよう Keychain ごと飛ばす
      local _skip=""
      if [[ -n "$_hd" ]]; then
        local _h; _h=$(printf '%s' "$_hd" | shasum -a 256 2>/dev/null) || _h=""
        _h="${_h%% *}"
        if [[ "$_h" =~ ^[0-9a-f]{8} ]]; then _svc="${_svc}-${_h:0:8}"; else _skip=1; fi
      fi
      if [[ -z "$_skip" ]] && command -v security >/dev/null 2>&1; then
        # 上流は account 属性込みで識別するので -a が必須。名前も上流と同じく USER → id -un →
        # ^[a-zA-Z0-9._-]+$ に合わなければ claude-code-user（LOGNAME は見ない）
        local _acct="${USER:-}"
        [[ -n "$_acct" ]] || _acct=$(id -un 2>/dev/null) || _acct=""
        [[ "$_acct" =~ ^[a-zA-Z0-9._-]+$ ]] || _acct="claude-code-user"
        _blob=$(security find-generic-password -s "$_svc" -a "$_acct" -w 2>/dev/null)
      fi
      # $(<f 2>/dev/null) は 3.2 で常に空になるので -r で gate する。上流はこのファイルを SECURESTORAGE_DIR 側に置く
      if [[ -z "$_blob" && -r "${SECURESTORAGE_DIR}/.credentials.json" ]]; then
        _blob=$(<"${SECURESTORAGE_DIR}/.credentials.json")
      fi
      if [[ -n "$_blob" ]]; then
        # here-string は 3.2 で一時ファイルを作る（トークンがディスクに落ちる）のでパイプで渡す
        _rec=$(printf '%s' "$_blob" | jq -r '"\(.claudeAiOauth.subscriptionType // "")\u001f\(.claudeAiOauth.rateLimitTier // "")\u001f\(.claudeAiOauth.accessToken // "")"' 2>/dev/null)
        _plan="${_rec%%$'\037'*}"; _rec="${_rec#*$'\037'}"
        _tier="${_rec%%$'\037'*}"; _tok="${_rec#*$'\037'}"
      fi
      if [[ -n "$_tok" ]]; then
        # トークンを argv に出さない（ps に漏れる）。-H @- は各行を必ずヘッダとして読む。
        # --config - は使わない（各行が設定ディレクティブになり注入経路になる）。
        _out=$(printf 'Authorization: Bearer %s\nanthropic-beta: oauth-2025-04-20\n' "$_tok" \
               | curl -s -m 4 -H @- https://api.anthropic.com/api/oauth/usage 2>/dev/null)
        # curl -s は -f 無しなので 401/429 のエラー JSON も本文で来る。.limits が配列でなければ NA を返し、良いキャッシュを空で潰さない。
        # 型不正の枠 1 件で jq が abort して全滅しないよう、型ガードと try … catch で包む。
        # resets_at は 15:59:59.6 のように来るので分に丸める（week: と 1 分ずれない）。
        _lim=$(printf '%s' "$_out" | jq -r '
          if (.limits | type) != "array" then "NA" else
          (.limits) | map(select(
              (type == "object") and (.group? == "weekly")
              and ((.scope?.model?.display_name? // "") != "")
              and ((.percent? | type) == "number")))
          | map("\(.scope.model.display_name | gsub("[[:cntrl:]]"; " "))\u001f\(.percent | round)"
                 + "\u001f" + (try (.resets_at
                     | if type == "string" then
                         (sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdate
                          | ((. + 30) / 60 | floor) * 60 | strflocaltime("%w %H:%M"))
                       else "" end) catch ""))
          | .[] end' 2>/dev/null)
        if [[ "$_lim" == "NA" ]]; then _lim=""; else _lim_ok=1; fi
      fi
      read_acct_cache
      if [[ -n "$_plan" ]]; then _C_plan="$_plan"; _C_tier="$_tier"; _C_at_plan="$_NOW"; _C_ok_plan="$_NOW"; fi
      if [[ -n "$_lim_ok" ]]; then _C_lim="$_lim"; _C_at_lim="$_NOW"; _C_ok_lim="$_NOW"; fi
      write_acct_cache
    )
    # >/dev/null 2>&1 が無いと subshell が本体の読む pipe を握り、curl -m 4 の間 EOF が来ない
    if [[ -n "${CLAUDE_STATUSLINE_SYNC_FETCH:-}" ]]; then
      _refresh_account >/dev/null 2>&1
    else
      _refresh_account >/dev/null 2>&1 & disown
    fi
  fi
  return 0
}
fetch_account

_repo="" _gd="" _d="$current_dir"
while [[ -n "$_d" && "$_d" != "/" ]]; do
  if [[ -e "$_d/.git" ]]; then _repo="$_d"; break; fi
  # ${_d%/*} は / の無い文字列を変えないので、ここで抜けないと "." で無限ループになる
  [[ "$_d" == */* ]] || break
  _d="${_d%/*}"
done
[[ -z "$_repo" && -e "/.git" ]] && _repo="/"
if [[ -z "$_repo" ]]; then
  :
elif [[ -d "$_repo/.git" ]]; then
  _gd="$_repo/.git"
elif [[ -f "$_repo/.git" ]]; then
  # worktree と submodule は `.git` が **`gitdir: <path>` 1 行のファイル**。相対パスもありうる。
  IFS= read -r _gl < "$_repo/.git" || true
  if [[ "$_gl" == "gitdir: "* ]]; then
    _gd="${_gl#gitdir: }"
    [[ "$_gd" == /* ]] || _gd="$_repo/$_gd"
  fi
fi

# -uno でも unmerged の u 行は消えないので、conflicts もこの 1 回で数えられる
branch="" ahead="" behind="" conflicts=0 _oid="" _detached=""
if [[ -n "$_repo" ]]; then
  while IFS= read -r _l; do
    case "$_l" in
      '# branch.oid '*)  _oid="${_l#\# branch.oid }" ;;
      '# branch.head '*) branch="${_l#\# branch.head }" ;;
      '# branch.ab '*)   _ab="${_l#\# branch.ab }"; ahead="${_ab%% *}"; behind="${_ab#* }" ;;
      'u '*)             conflicts=$((conflicts + 1)) ;;
    esac
  done < <(git -C "$_repo" --no-optional-locks status --porcelain=v2 -b -uno 2>/dev/null)
fi
_detached=""
if [[ "$branch" == "(detached)" ]]; then
  _detached=1
  if [[ "$_oid" =~ ^[0-9a-f]{7,} ]]; then branch="HEAD@${_oid:0:7}"; else branch="HEAD"; fi
fi
# upstream が無いと # branch.ab は出ない（空のまま算術に入れると毎描画 stderr に漏れる）
ahead="${ahead#+}"; behind="${behind#-}"
[[ "$ahead"  =~ ^[0-9]+$ ]] || ahead=0
[[ "$behind" =~ ^[0-9]+$ ]] || behind=0

# 進捗ファイルは rebase-merge が msgnum/end、rebase-apply が next/last
op="" _cf="" _tf=""
if [[ -n "$_gd" ]]; then
  if   [[ -d "$_gd/rebase-merge" ]]; then op="rebase"; _cf="$_gd/rebase-merge/msgnum"; _tf="$_gd/rebase-merge/end"
  elif [[ -d "$_gd/rebase-apply" ]]; then
    # rebase-apply は git am でも作られる。applying があれば am
    if [[ -f "$_gd/rebase-apply/applying" ]]; then op="am"; else op="rebase"; fi
    _cf="$_gd/rebase-apply/next"; _tf="$_gd/rebase-apply/last"
  elif [[ -f "$_gd/MERGE_HEAD" ]];       then op="merge"
  elif [[ -f "$_gd/CHERRY_PICK_HEAD" ]]; then op="cherry-pick"
  elif [[ -f "$_gd/REVERT_HEAD" ]];      then op="revert"
  elif [[ -f "$_gd/BISECT_LOG" ]];       then op="bisect"
  fi
  if [[ -r "$_cf" && -r "$_tf" ]]; then
    IFS= read -r _cur < "$_cf" || true
    IFS= read -r _tot < "$_tf" || true
    [[ "$_cur" =~ ^[0-9]+$ && "$_tot" =~ ^[0-9]+$ ]] && op="${op} ${_cur}/${_tot}"
  fi
fi

_path="$current_dir"
if [[ -n "$wt_name" && "$_path" == *"$WT_MARKER"* ]]; then _path="${_path%%"$WT_MARKER"*}"; fi
if [[ "$_path" == "$HOME" ]]; then _path="~"
elif [[ "$_path" == "$HOME"/* ]]; then _path="~${_path#"$HOME"}"; fi

# 最新版は Claude Code が置く <config dir>/cache/changelog.md 冒頭の "## X.Y.Z"
ver_col="$DIMVER"
if has_val "$cc_version"; then
  _latest="" _scan=0 _cl="${CONFIG_DIR}/cache/changelog.md"
  if [[ -r "$_cl" ]]; then
    while IFS= read -r _line; do
      if [[ "$_line" == '## '* ]]; then _latest="${_line#'## '}"; break; fi
      ((++_scan >= 20)) && break
    done < "$_cl"
  fi
  [[ -n "$_latest" ]] && ver_older "$cc_version" "$_latest" && ver_col="$VEROLD"
fi

line1=() line2=() line3=()

[[ -n "$_jq_ok" ]] || line1+=("${RED}jq error${RST}")
has_val "$peer" && line1+=("$peer")
case "$provider" in
  bedrock) line1+=("${BDCK}Bedrock${RST}") ;;
  vertex)  line1+=("${VTEX}Vertex${RST}") ;;
  foundry) line1+=("${FNDY}Foundry${RST}") ;;
  *) if has_val "$plan_type"; then
       plan_label _pl "$plan_type" "$rate_tier"
       line1+=("${ANTH}Anthropic(${_pl})${RST}")
     fi ;;
esac
# 本体は display_name に " (1M context)" を付けてくる（1M は 3 行目の分母 /1M が示す）
if has_val "$model"; then
  _mshow="${model% (1M context)}"
  model_color _mc "$_mshow" "$model_id"; line1+=("$_mc")
fi
if has_val "$effort_level"; then effort_color _ec "$effort_level"; line1+=("$_ec"); fi
[[ "$fast_mode" == "true" ]] && line1+=("${FAST}fast${RST}")
has_val "$cc_version" && line1+=("${ver_col}v${cc_version}${RST}")
has_val "$session_id" && line1+=("${DIM}${session_id}${RST}")

[[ "$_path" != "." ]] && line2+=("$_path")
has_val "$wt_name" && line2+=("${DIM}🌲${wt_name}${RST}")
if has_val "$branch"; then
  if [[ -n "$_detached" ]]; then line2+=("${RED}${branch}${RST}"); else line2+=("${GIT}${branch}${RST}"); fi
fi
has_val "$op" && line2+=("${RED}${op}${RST}")
((conflicts > 0)) && line2+=("${RED}!${conflicts}${RST}")
_chg=""
((ahead  > 0)) && _chg="${DIFF_ADD}↑${ahead}${RST}"
((behind > 0)) && _chg="${_chg:+$_chg }${DIFF_DEL}↓${behind}${RST}"
[[ -n "$_chg" ]] && line2+=("$_chg")

if [[ "$used_pct" =~ ^[0-9]+$ ]]; then
  braille_bar "$used_pct" _bar
  color_by_threshold "$used_pct" "$LIMIT_HI" 80 _cc
  _den=""; ((ctx_size > 0)) && { fmt_ctx_size "$ctx_size" _ds; _den="/$_ds"; }
  line3+=("${_cc}${_bar} ${used_pct}%${_den}${RST}")
fi
if ((cost_cents > 0)); then
  printf -v _cost '$%d.%02d' $((cost_cents / 100)) $((cost_cents % 100))
  line3+=("${COST}${_cost}${RST}")
fi
# warm は miss でもキャッシュを書き直すので true のまま。cold は TTL 切れか、最後の応答がキャッシュを報告しなかったときだけ。
# caching_observed == false（キャッシュを報告しないプロバイダ）では warm が常に false なので、jq 側で要素ごと落としている。
if [[ "$pc_state" == "cold" ]]; then
  line3+=("${COLD}cold${pc_ttl:+ $pc_ttl}${RST}")
elif [[ "$pc_state" == "warm" && -n "$pc_ttl$pc_exp" ]]; then
  _pcw=""; [[ -n "$pc_mt" ]] && _pcw=" miss ${pc_mt}${pc_cause:+ $pc_cause}${pc_detail:+ $pc_detail}"
  line3+=("${CACHE_WARM}cache${pc_ttl:+ $pc_ttl}${pc_exp:+ $pc_exp}${_pcw}${RST}")
fi
if [[ "$five_pct" =~ ^[0-9]+$ ]]; then
  braille_bar "$five_pct" _fb
  _fc="$LIMIT_COL"; ((10#$five_pct >= LIMIT_HI)) && _fc="$RED"
  line3+=("${_fc}5h:${_fb} ${five_pct}%${five_at:+ $five_at}${RST}")
fi
_week_shown=""
if [[ "$seven_pct" =~ ^[0-9]+$ ]] && ((seven_pct > 0)); then
  _week_shown=1
  braille_bar "$seven_pct" _sb
  _sc="${DIM}${LIMIT_COL}"; ((10#$seven_pct >= LIMIT_HI)) && _sc="$RED"
  line3+=("${_sc}week:${_sb} ${seven_pct}%${seven_at:+ $seven_at}${RST}")
fi
_rest="$scoped"
while [[ -n "$_rest" ]]; do
  _line="${_rest%%$'\n'*}"
  if [[ "$_rest" == *$'\n'* ]]; then _rest="${_rest#*$'\n'}"; else _rest=""; fi
  [[ -n "$_line" ]] || continue
  _mname="${_line%%$'\037'*}"
  _rec2="${_line#*$'\037'}"
  _mpct="${_rec2%%$'\037'*}"
  if [[ "$_rec2" == *$'\037'* ]]; then _mrst="${_rec2#*$'\037'}"; else _mrst=""; fi
  [[ -n "$_mname" && "$_mpct" =~ ^[0-9]+$ ]] || continue
  ((10#$_mpct > 0)) || continue
  fmt_time _mrst "$_mrst"
  [[ -n "$_week_shown" && "$_mrst" == "$seven_at" ]] && _mrst=""
  model_color _mcol "$_mname" "$_mname"
  braille_bar "$_mpct" _mb
  _ecol=""
  if [[ "$_mcol" == *$'\033['* ]]; then
    _et="${_mcol%$'\033[0m'}"; _et="${_et##*$'\033['}"; _et="${_et%%m*}"
    [[ "$_et" =~ ^[0-9\;]+$ ]] && _ecol=$'\033['"${_et}m"
  fi
  if ((10#$_mpct >= LIMIT_HI)); then
    line3+=("${RED}${_mname}:${_mb} ${_mpct}%${_mrst:+ $_mrst}${RST}")
  else
    line3+=("${_mcol}${_ecol}:${_mb} ${_mpct}%${_mrst:+ $_mrst}${RST}")
  fi
done

join2() {
  local _o="" _e; local _v="$1"; shift
  for _e in "$@"; do _o="${_o:+$_o  }$_e"; done
  printf -v "$_v" '%s' "$_o"
}
join2 _l1 ${line1[@]+"${line1[@]}"}
join2 _l2 ${line2[@]+"${line2[@]}"}
join2 _l3 ${line3[@]+"${line3[@]}"}
out=""
[[ -n "$_l1" ]] && out="$_l1"
[[ -n "$_l2" ]] && out="${out:+$out$'\n'}$_l2"
[[ -n "$_l3" ]] && out="${out:+$out$'\n'}$_l3"
printf '%s\n' "$out"
exit 0
