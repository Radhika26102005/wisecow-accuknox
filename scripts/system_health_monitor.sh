#!/usr/bin/env bash
# Monitors Linux CPU, memory, disk usage, and running process count.
# Logs alerts to the console and a log file whenever a metric exceeds its threshold.

set -euo pipefail

CPU_THRESHOLD="${CPU_THRESHOLD:-80}"
MEM_THRESHOLD="${MEM_THRESHOLD:-80}"
DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
PROC_THRESHOLD="${PROC_THRESHOLD:-300}"
DISK_PATH="${DISK_PATH:-/}"
LOG_FILE="${LOG_FILE:-./logs/system_health.log}"

usage() {
	cat <<EOF
Usage: $(basename "$0") [options]
  -c, --cpu <pct>     CPU usage alert threshold (default: $CPU_THRESHOLD)
  -m, --mem <pct>     Memory usage alert threshold (default: $MEM_THRESHOLD)
  -d, --disk <pct>    Disk usage alert threshold (default: $DISK_THRESHOLD)
  -p, --procs <num>   Running process count threshold (default: $PROC_THRESHOLD)
  -P, --path <dir>    Filesystem mount path to check (default: $DISK_PATH)
  -l, --log <file>    Log file path (default: $LOG_FILE)
  -h, --help          Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		-c|--cpu) CPU_THRESHOLD="$2"; shift 2 ;;
		-m|--mem) MEM_THRESHOLD="$2"; shift 2 ;;
		-d|--disk) DISK_THRESHOLD="$2"; shift 2 ;;
		-p|--procs) PROC_THRESHOLD="$2"; shift 2 ;;
		-P|--path) DISK_PATH="$2"; shift 2 ;;
		-l|--log) LOG_FILE="$2"; shift 2 ;;
		-h|--help) usage; exit 0 ;;
		*) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
	esac
done

mkdir -p "$(dirname "$LOG_FILE")"

log_msg() {
	local level="$1"
	local message="$2"
	local line
	line="$(date '+%Y-%m-%d %H:%M:%S') [$level] $message"
	if [[ "$level" == "ALERT" ]]; then
		echo "$line" | tee -a "$LOG_FILE" >&2
	else
		echo "$line" | tee -a "$LOG_FILE"
	fi
}

get_cpu_usage() {
	if [[ -r /proc/stat ]]; then
		local cpu1 cpu2
		cpu1=$(awk '/^cpu / {print $2,$3,$4,$5,$6,$7,$8}' /proc/stat)
		sleep 1
		cpu2=$(awk '/^cpu / {print $2,$3,$4,$5,$6,$7,$8}' /proc/stat)
		awk -v c1="$cpu1" -v c2="$cpu2" 'BEGIN {
			split(c1, a, " "); split(c2, b, " ");
			idle1 = a[4] + a[5]; idle2 = b[4] + b[5];
			tot1 = 0; tot2 = 0;
			for (i = 1; i <= 7; i++) { tot1 += a[i]; tot2 += b[i]; }
			diff_tot = tot2 - tot1;
			diff_idle = idle2 - idle1;
			if (diff_tot <= 0) print 0;
			else printf "%.0f\n", (100 * (diff_tot - diff_idle)) / diff_tot;
		}'
	else
		top -bn1 | awk '/Cpu\(s\)/ {printf "%.0f\n", 100 - $8}'
	fi
}

get_mem_usage() {
	if [[ -r /proc/meminfo ]]; then
		awk '
			/^MemTotal:/ {total=$2}
			/^MemAvailable:/ {avail=$2}
			END {
				if (total <= 0) { print 0; exit }
				printf "%.0f\n", ((total - avail) * 100) / total
			}
		' /proc/meminfo
	else
		free | awk '/^Mem:/ {printf "%.0f\n", ($3 / $2) * 100}'
	fi
}

get_disk_usage() {
	df -P "$DISK_PATH" | awk 'NR==2 {gsub(/%/, "", $5); print $5}'
}

get_process_count() {
	ps -e --no-headers | wc -l | tr -d ' '
}

main() {
	local cpu mem disk procs alerts=0

	cpu=$(get_cpu_usage)
	mem=$(get_mem_usage)
	disk=$(get_disk_usage)
	procs=$(get_process_count)

	log_msg "INFO" "Metrics -> CPU: ${cpu}%, Memory: ${mem}%, Disk (${DISK_PATH}): ${disk}%, Processes: ${procs}"

	if (( cpu > CPU_THRESHOLD )); then
		log_msg "ALERT" "CPU usage ${cpu}% exceeded threshold (${CPU_THRESHOLD}%)"
		alerts=$((alerts + 1))
	fi

	if (( mem > MEM_THRESHOLD )); then
		log_msg "ALERT" "Memory usage ${mem}% exceeded threshold (${MEM_THRESHOLD}%)"
		alerts=$((alerts + 1))
	fi

	if (( disk > DISK_THRESHOLD )); then
		log_msg "ALERT" "Disk usage on ${DISK_PATH} at ${disk}% exceeded threshold (${DISK_THRESHOLD}%)"
		alerts=$((alerts + 1))
	fi

	if (( procs > PROC_THRESHOLD )); then
		log_msg "ALERT" "Running process count ${procs} exceeded threshold (${PROC_THRESHOLD})"
		alerts=$((alerts + 1))
	fi

	if (( alerts > 0 )); then
		log_msg "INFO" "Top 5 processes by CPU:"
		ps -eo pid,comm,%cpu,%mem --sort=-%cpu | head -n 6 | tee -a "$LOG_FILE"
		exit 1
	fi

	log_msg "INFO" "System health check passed: all metrics within thresholds."
}

main
