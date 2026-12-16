#!/bin/bash
set -eu
umask 077
ready() {
  curl -fsS --max-time 2 http://127.0.0.1:48734/lab-ready 2>/dev/null | grep -q '"sandbox":true' &&
    curl -fsS --max-time 2 http://127.0.0.1:48735/health >/dev/null
}
if ready; then exit 0; fi
cd "${OUTLOUD_BACKEND:-$HOME/VSCodeProjects/outloud-backend}"
lab="$HOME/Library/Application Support/Outloud Sandbox"
mkdir -p "$lab"
nohup .venv/bin/python licensing/tools/customer_lab.py </dev/null >"$lab/service.log" 2>&1 &
for ((i=0;i<80;i++)); do
  if ready; then exit 0; fi
  sleep .25
done
echo "Sandbox unavailable. See $lab/service.log" >&2
exit 1
