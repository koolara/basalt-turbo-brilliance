#!/usr/bin/env bash
# Остановить только Basalt с пакетом Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K.basalt.
# NemoChonk, llama.cpp и Strata не затрагиваются. Сначала SIGTERM, затем SIGKILL по таймауту.
set -u

ROOT="${BASALT_AMPER_ROOT:-$HOME/models}"
PACK="${BASALT_PACK:-$ROOT/qwen4-turbo-q6k/Qwen4-35B-A3B-TBrill-2.0-200x-Q6_K.basalt}"
PIDFILE="$ROOT/qwen4-turbo-q6k/.basalt.pid"
PORT="${BASALT_PORT:-8100}"
UID_NUM="$(id -u)"
TIMEOUT="${BASALT_STOP_TIMEOUT:-20}"
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --dry-run|-n) DRY_RUN=1 ;;
    -h|--help)
      echo "Использование: $0 [--dry-run]"
      echo "Останавливает Basalt с пакетом $(basename "$PACK")."
      exit 0
      ;;
    *)
      echo "[ERROR] Неизвестный аргумент: $arg" >&2
      exit 2
      ;;
  esac
done

pause_exit() {
  local rc="$1"
  if [ -t 0 ] && [ -z "${BASALT_NO_PAUSE:-}" ]; then
    read -r -p "Нажмите Enter, чтобы закрыть..." _
  fi
  exit "$rc"
}

pid_alive() {
  local pid="$1" state
  kill -0 "$pid" 2>/dev/null || return 1
  state="$(ps -o stat= -p "$pid" 2>/dev/null | tr -d '[:space:]')" || return 0
  [ "$state" != "Z" ]
}

find_pids() {
  local d pid uid pidpath argv0 base arg has_pack has_serve has_sub has_server
  local -a argv
  for d in /proc/[0-9]*; do
    pid="${d##*/}"
    [ "$pid" = "$$" ] && continue
    uid="$(stat -c %u "$d" 2>/dev/null)" || continue
    [ "$uid" = "$UID_NUM" ] || continue
    mapfile -d '' -t argv < "$d/cmdline" 2>/dev/null || continue
    [ "${#argv[@]}" -ge 1 ] || continue
    argv0="${argv[0]##*/}"
    base="$argv0"
    has_pack=0; has_serve=0; has_sub=0; has_server=0
    for arg in "${argv[@]}"; do
      [ "$arg" = "$PACK" ] && has_pack=1
      [ "$arg" = "--serve" ] && has_serve=1
      [ "$arg" = "serve" ] && has_sub=1
      [ "$arg" = "serve.server" ] && has_server=1
    done
    [ "$has_pack" -eq 1 ] || continue
    if [ "$base" = "basalt" ] && { [ "$has_serve" -eq 1 ] || [ "$has_sub" -eq 1 ]; }; then
      printf '%s\n' "$pid"
    elif [[ "$base" == python* ]] && [ "$has_server" -eq 1 ]; then
      printf '%s\n' "$pid"
    fi
  done
}

mapfile -t PIDS < <(find_pids | sort -u)
if [ "${#PIDS[@]}" -eq 0 ]; then
  rm -f "$PIDFILE"
  if ss -ltn 2>/dev/null | grep -Eq "[:.]${PORT}[[:space:]]"; then
    echo "[ERROR] Порт $PORT занят, но процесс Basalt с этим пакетом не найден." >&2
    pause_exit 1
  fi
  echo "Basalt не запущен, RAM и VRAM уже свободны."
  pause_exit 0
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "Режим проверки: ничего не останавливаю."
  ps -o pid=,args= -p "${PIDS[@]}"
  exit 0
fi

echo "Остановка Basalt: PID ${PIDS[*]}"
kill -TERM "${PIDS[@]}" 2>/dev/null || true
deadline=$((SECONDS + TIMEOUT))
while :; do
  alive=0
  for pid in "${PIDS[@]}"; do
    if pid_alive "$pid"; then alive=1; break; fi
  done
  [ "$alive" -eq 0 ] && break
  [ "$SECONDS" -ge "$deadline" ] && break
  sleep 0.2
done

remaining=()
for pid in "${PIDS[@]}"; do
  pid_alive "$pid" && remaining+=("$pid")
done
if [ "${#remaining[@]}" -gt 0 ]; then
  echo "Процессы не завершились за ${TIMEOUT} с: ${remaining[*]}; SIGKILL."
  kill -KILL "${remaining[@]}" 2>/dev/null || true
  sleep 1
fi

rm -f "$PIDFILE"
if ss -ltn 2>/dev/null | grep -Eq "[:.]${PORT}[[:space:]]"; then
  echo "[ERROR] Порт $PORT всё ещё занят; проверьте процессы Basalt вручную." >&2
  pause_exit 1
fi

echo "Basalt остановлен. RAM и VRAM модели освобождены."
pause_exit 0
