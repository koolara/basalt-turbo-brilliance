#!/usr/bin/env bash
# Basalt-Ampere: DavidAU Qwen4-35B-A3B Turbo Brilliance V2.0 NEO Q6_K + DavidAU mmproj.
# Пакет: Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K.basalt (эксперты Q6_K сохранены, next-n слой
# из GGUF удалён конвертером; в пакет добавлен DFlash2-драфтер RadixArk).
# Профиль: штатный qwen4exp-40x256.prof (40 слоёв × 256 экспертов).
# По умолчанию: 1 048 576 контекста, KV nvfp4 с 131072 resident-ячейками в VRAM
# (остальное в pinned RAM), PLE-таблица с диска, зрение dynamic, UI,
# шаблон DavidAU (Turbo Brilliance), порт 8100 (общий с NemoChonk, запуск по очереди).
# DFlash2-драфтер движок выбирает сам (--spec 8 по умолчанию); BASALT_EXTRA_ARGS="--spec 0"
# отключает спекулятивное декодирование.
# Переменные: BASALT_CTX, BASALT_VISION (dynamic|off), BASALT_KV (nvfp4|int8|k8v4|fp16),
#             BASALT_KV_RESIDENT (число ячеек или 0/off), BASALT_PLE_IO (direct|ram),
#             BASALT_PORT, BASALT_ALIAS, BASALT_UI (1|0), BASALT_CHAT_TEMPLATE (path|none),
#             BASALT_EXTRA_ARGS (дополнительные флаги движка), BASALT_ALLOW_OTHER=1,
#             BASALT_FOREGROUND=1, BASALT_HOME.
set -u

ROOT="${BASALT_AMPER_ROOT:-$HOME/models}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${BASALT_HOME:-$ROOT/basalt-ampere/basalt-v0.12.0-ampere.4-linux-x64}"
PACK="${BASALT_PACK:-$ROOT/qwen4-turbo-q6k/Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K.basalt}"
PROFILE="${BASALT_PROFILE:-$BASE/data/profiles/qwen4exp-40x256.prof}"
ALIAS="${BASALT_ALIAS:-qwen4-turbo-q6k}"
HOST="${BASALT_HOST:-127.0.0.1}"
PORT="${BASALT_PORT:-8100}"
CTX="${BASALT_CTX:-1048576}"
VISION="${BASALT_VISION:-dynamic}"
KV="${BASALT_KV:-nvfp4}"
KV_RESIDENT="${BASALT_KV_RESIDENT:-131072}"
PLE_IO="${BASALT_PLE_IO:-direct}"
FOREGROUND="${BASALT_FOREGROUND:-0}"
UI="${BASALT_UI:-1}"
CHAT_TEMPLATE="${BASALT_CHAT_TEMPLATE:-$ROOT/qwen4-turbo-q6k/davidau-chat-template.jinja}"
LOG="${BASALT_LOG:-$ROOT/qwen4-turbo-q6k/logs/basalt-${CTX}-${VISION}.log}"
PIDFILE="$ROOT/qwen4-turbo-q6k/.basalt.pid"
BIN="$BASE/bin/basalt"

pause_exit() {
  local rc="$1"
  if [ -t 0 ] && [ -z "${BASALT_NO_PAUSE:-}" ]; then
    read -r -p "Нажмите Enter, чтобы закрыть..." _
  fi
  exit "$rc"
}

fail() {
  echo "[ERROR] $*" >&2
  pause_exit 1
}

[ -x "$BIN" ] || fail "Не найден Basalt: $BIN"
[ -f "$PACK" ] || fail "Не найден пакет модели: $PACK"
[ -f "$PROFILE" ] || fail "Не найден профиль экспертов: $PROFILE"
TEMPLATE_ON=0
case "$CHAT_TEMPLATE" in
  ""|none|off|no|0) ;;
  *)
    [ -f "$CHAT_TEMPLATE" ] || fail "Не найден chat template: $CHAT_TEMPLATE"
    TEMPLATE_ON=1
    ;;
esac
[ -n "$KV" ] || fail "Пустое значение BASALT_KV"
[ -n "$PLE_IO" ] || fail "Пустое значение BASALT_PLE_IO"
case "$CTX" in
  ""|*[!0-9]*) fail "BASALT_CTX должен быть целым числом токенов" ;;
esac
case "$KV_RESIDENT" in
  ""|0|off|none)
    KV_RESIDENT=""
    ;;
  *)
    case "$KV_RESIDENT" in
      *[!0-9]*) fail "BASALT_KV_RESIDENT должен быть целым числом ячеек или 0/off" ;;
    esac
    if [ "$KV_RESIDENT" -gt "$CTX" ]; then
      KV_RESIDENT="$CTX"
    fi
    if [ "$KV_RESIDENT" -lt 20480 ]; then
      KV_RESIDENT=""
    fi
    ;;
esac

if ss -ltn 2>/dev/null | grep -Eq "[:.]${PORT}[[:space:]]"; then
  fail "Порт $PORT уже занят. Если это NemoChonk, остановите его: $SCRIPT_DIR/stop-nemochonk-basalt.sh; если Qwen4 — $SCRIPT_DIR/stop-qwen4-basalt.sh"
fi

for p in 8098 8099 8100; do
  [ "$p" = "$PORT" ] && continue
  if ss -ltn 2>/dev/null | grep -Eq "[:.]${p}[[:space:]]"; then
    if [ "${BASALT_ALLOW_OTHER:-0}" = "1" ]; then
      echo "⚠️  На порту $p работает другой сервер. На 8 ГБ VRAM и 62 ГБ RAM он может не поместиться вместе с Qwen4." >&2
    else
      fail "На порту $p уже работает другой сервер. Для Qwen4 Q6_K нужны почти все RAM и VRAM; остановите его (например, $SCRIPT_DIR/stop-nemochonk-basalt.sh) или задайте BASALT_ALLOW_OTHER=1."
    fi
  fi
done

ARGS=(serve "$PACK" --alias "$ALIAS" --host "$HOST" --port "$PORT"
      --max-context "$CTX" --expert-profile "$PROFILE"
      --kv "$KV" --ple-io "$PLE_IO")
[ -n "$KV_RESIDENT" ] && ARGS+=(--kv-resident "$KV_RESIDENT")
[ "$TEMPLATE_ON" -eq 1 ] && ARGS+=(--chat-template-file "$CHAT_TEMPLATE")
case "$VISION" in
  ""|off|none|0) ;;
  *) ARGS+=(--vision "$VISION") ;;
esac
case "$UI" in
  0|off|no|false) ARGS+=(--no-ui); UI_LABEL="выкл" ;;
  *) UI_LABEL="вкл" ;;
esac
if [ -n "${BASALT_EXTRA_ARGS:-}" ]; then
  # shellcheck disable=SC2206
  EXTRA=( ${BASALT_EXTRA_ARGS} )
  ARGS+=("${EXTRA[@]}")
fi

DISPLAY_HOST="$HOST"
[ "$DISPLAY_HOST" = "0.0.0.0" ] && DISPLAY_HOST="127.0.0.1"

echo "Модель:  DavidAU Qwen4-35B-A3B Turbo Brilliance V2.0 NEO Q6_K"
echo "Проектор: mmproj-Qwen4-35B-A3B-BF16 (внутри .basalt)"
echo "Пакет:   $PACK"
echo "Профиль: $PROFILE"
if [ "$TEMPLATE_ON" -eq 1 ]; then
  echo "Шаблон:  $CHAT_TEMPLATE (Turbo Brilliance)"
else
  echo "Шаблон:  нативный Qwen4-энкодер"
fi
echo "Контекст: $CTX; KV: $KV; resident: ${KV_RESIDENT:-выкл}; PLE: $PLE_IO; зрение: $VISION; UI: $UI_LABEL; порт: $PORT"
echo "Basalt:  $BASE"

if [ "$FOREGROUND" = "1" ]; then
  cd "$BASE" || fail "Не удалось перейти в $BASE"
  if [ "$UI_LABEL" = "вкл" ]; then
    echo "Страница: http://${DISPLAY_HOST}:${PORT}/"
  fi
  echo "Остановить: Ctrl+C"
  exec "$BIN" "${ARGS[@]}"
fi

mkdir -p "$(dirname "$LOG")" || fail "Не удалось создать каталог лога: $(dirname "$LOG")"
touch "$LOG" || fail "Не удалось создать лог: $LOG"
start_line=$(( $(wc -l < "$LOG") + 1 ))
echo "=== $(date -Is) start (${CTX}, ${VISION}, ${KV}, ${PLE_IO}, resident=${KV_RESIDENT:-off}) ===" >> "$LOG"

cd "$BASE" || fail "Не удалось перейти в $BASE"
nohup "$BIN" "${ARGS[@]}" >> "$LOG" 2>&1 < /dev/null &
pid=$!
echo "Процесс запущен (PID $pid), жду загрузки модели..."

ready=0
for i in $(seq 1 300); do
  health="$(curl -sS --max-time 2 "http://127.0.0.1:${PORT}/health" 2>/dev/null || true)"
  if printf '%s' "$health" | grep -q '"loaded": true'; then
    ready=1
    break
  fi
  if [ "$i" -ge 5 ]; then
    err="$(tail -n "+${start_line}" "$LOG" 2>/dev/null | grep -E '\[server\] (error|stopped)' | tail -1)"
    if [ -n "$err" ]; then
      echo "$err" >&2
      break
    fi
  fi
  sleep 1
done

if [ "$ready" -eq 1 ]; then
  echo "$pid" > "$PIDFILE" 2>/dev/null || true
  echo
  echo "✅ Basalt готов: API http://${DISPLAY_HOST}:${PORT}/v1 (модель ${ALIAS})"
  if [ "$UI_LABEL" = "вкл" ]; then
    echo "Страница: http://${DISPLAY_HOST}:${PORT}/"
  fi
  echo "Лог: $LOG"
  echo "Остановить: $SCRIPT_DIR/stop-qwen4-basalt.sh"
  exit 0
fi

echo "[ERROR] Basalt не поднялся." >&2
tail -n "+${start_line}" "$LOG" 2>/dev/null | tail -40 >&2
if kill -0 "$pid" 2>/dev/null; then
  kill -TERM "$pid" 2>/dev/null || true
fi
pause_exit 1
