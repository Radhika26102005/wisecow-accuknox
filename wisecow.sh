#!/usr/bin/env bash

SRVPORT="${SRVPORT:-4499}"
RSPFILE="response"

rm -f "$RSPFILE"
mkfifo "$RSPFILE"

cleanup() {
	rm -f "$RSPFILE"
}
trap cleanup EXIT

get_api() {
	read -r line
	echo "$line"
}

handleRequest() {
	get_api >/dev/null
	mod=$(fortune)

	# Include Content-Type and the blank header/body separator so reverse proxies
	# (like Kubernetes NGINX Ingress with TLS) parse the HTTP response cleanly.
	cat <<EOF > "$RSPFILE"
HTTP/1.1 200 OK
Content-Type: text/html; charset=utf-8
Connection: close

<pre>$(cowsay "$mod")</pre>
EOF
}

prerequisites() {
	command -v cowsay >/dev/null 2>&1 &&
		command -v fortune >/dev/null 2>&1 ||
		{
			echo "Install prerequisites (cowsay and fortune)."
			exit 1
		}
}

main() {
	prerequisites
	echo "Wisdom served on port=$SRVPORT..."

	while true; do
		cat "$RSPFILE" | nc -lN "$SRVPORT" | handleRequest
		sleep 0.01
	done
}

main
