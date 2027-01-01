#!/usr/bin/env bash
# Basalt-Ampere: DavidAU NemoChonk Turbo Heretic IQ3_XXS + DavidAU mmproj, 512K.
# Пакет: NemoChonk-Turbo-Heretic-IQ3_XXS.basalt (эксперты IQ/MXFP4 не переквантованы).
# Профиль: 28x512, получен из штатного 29x512 удалением строки MTP.
# По умолчанию: 512K, KV-резидент host, зрение dynamic, UI, шаблон DavidAU, порт 8100.
# Переменные: BASALT_CTX, BASALT_VISION (dynamic|off), BASALT_KV_RESIDENT (host|none),
#             BASALT_PORT, BASALT_ALIAS, BASALT_UI (1|0), BASALT_CHAT_TEMPLATE (path|none),
#             BASALT_FOREGROUND=1, BASALT_HOME.
set -u

ROOT="${BASALT_AMPER_ROOT:-$HOME/models}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BASE="${BASALT_HOME:-$ROOT/basalt-ampere/basalt-v0.12.0-ampere.4-linux-x64}"
PACK="${BASALT_PACK:-$ROOT/nemochonk-basalt/NemoChonk-Turbo-Heretic-IQ3_XXS.basalt}"
PROFILE="${BASALT_PROFILE:-$ROOT/nemochonk-basalt/profiles/mistral5-28x512.prof}"
ALIAS="${BASALT_ALIAS:-nemochonk-basalt-iq3xxs}"
HOST="${BASALT_HOST:-127.0.0.1}"
PORT="${BASALT_PORT:-8100}"
CTX="${BASALT_CTX:-524288}"
VISION="${BASALT_VISION:-dynamic}"
KV_RESIDENT="${BASALT_KV_RESIDENT:-host}"
FOREGROUND="${BASALT_FOREGROUND:-0}"
UI="${BASALT_UI:-1}"
CHAT_TEMPLATE="${BASALT_CHAT_TEMPLATE:-$ROOT/nemochonk-basalt/davidau-chat-template.jinja}"
LOG="${BASALT_LOG:-$ROOT/nemochonk-basalt/logs/basalt-${CTX}-${VISION}.log}"
PIDFILE="$ROOT/nemochonk-basalt/.basalt.pid"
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

if ss -ltn 2>/dev/null | grep -Eq "[:.]${PORT}[[:space:]]"; then
  fail "Порт $PORT уже занят. Если это Qwen4, остановите его: $SCRIPT_DIR/stop-qwen4-basalt.sh; если NemoChonk — $SCRIPT_DIR/stop-nemochonk-basalt.sh"
fi

for p in 8098 8099; do
  if ss -ltn 2>/dev/null | grep -Eq "[:.]${p}[[:space:]]"; then
    echo "⚠️  На порту $p уже работает другой сервер. На 8 ГБ VRAM может не хватить; остановите его перед запуском Basalt." >&2
  fi
done

ARGS=(serve "$PACK" --alias "$ALIAS" --host "$HOST" --port "$PORT"
      --max-context "$CTX" --expert-profile "$PROFILE")
[ "$TEMPLATE_ON" -eq 1 ] && ARGS+=(--chat-template-file "$CHAT_TEMPLATE")
case "$KV_RESIDENT" in
  ""|none|off|0) ;;
  *) ARGS+=(--kv-resident "$KV_RESIDENT") ;;
esac
case "$VISION" in
  ""|off|none|0) ;;
  *) ARGS+=(--vision "$VISION") ;;
esac
case "$UI" in
  0|off|no|false) ARGS+=(--no-ui); UI_LABEL="выкл" ;;
  *) UI_LABEL="вкл" ;;
esac

DISPLAY_HOST="$HOST"
[ "$DISPLAY_HOST" = "0.0.0.0" ] && DISPLAY_HOST="127.0.0.1"

echo "Модель:  DavidAU NemoChonk-Nano-95B-A7B Turbo Heretic IQ3_XXS"
echo "Проектор: DavidAU mmproj-NemoChonk-Nano-95B-A7B-Heretic-BF16 (внутри .basalt)"
echo "Пакет:   $PACK"
echo "Профиль: $PROFILE"
if [ "$TEMPLATE_ON" -eq 1 ]; then
  echo "Шаблон:  $CHAT_TEMPLATE (Turbo Brilliance)"
else
  echo "Шаблон:  нативный Mistral 5-энкодер"
fi
echo "Контекст: $CTX; KV: $KV_RESIDENT; зрение: $VISION; UI: $UI_LABEL; порт: $PORT"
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
echo "=== $(date -Is) start (${CTX}, ${VISION}, ${KV_RESIDENT}) ===" >> "$LOG"

cd "$BASE" || fail "Не удалось перейти в $BASE"
nohup "$BIN" "${ARGS[@]}" >> "$LOG" 2>&1 < /dev/null &
pid=$!
echo "Процесс запущен (PID $pid), жду загрузки модели..."

ready=0
for i in $(seq 1 120); do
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
  echo "Остановить: $SCRIPT_DIR/stop-nemochonk-basalt.sh"
  exit 0
fi

echo "[ERROR] Basalt не поднялся." >&2
tail -n "+${start_line}" "$LOG" 2>/dev/null | tail -40 >&2
if kill -0 "$pid" 2>/dev/null; then
  kill -TERM "$pid" 2>/dev/null || true
fi
pause_exit 1
