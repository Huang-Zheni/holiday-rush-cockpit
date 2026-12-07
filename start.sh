#!/bin/sh
# Holiday Rush Cockpit: build, start and open the cockpit (macOS / Linux, Docker with Compose v2).
cd "$(dirname "$0")" || exit 1
if ! docker info >/dev/null 2>&1; then
  echo "Docker is not running. Start it, then run this again."; exit 1
fi
echo "Building and starting. The first build takes a few minutes."
docker compose up -d --build || { echo "The build or start failed; see the messages above. Ports 52773 and 1972 must be free."; exit 1; }
url=http://localhost:52773/holidayrush/index.html
i=0
until [ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost:52773/api/holidayrush/v1/)" = "200" ]; do
  i=$((i+1)); [ $i -ge 60 ] && { echo "No answer after five minutes. Check: docker compose logs sco. Then open $url"; exit 1; }
  sleep 5
done
echo "Ready: $url"
if command -v open >/dev/null 2>&1; then open "$url"; elif command -v xdg-open >/dev/null 2>&1; then xdg-open "$url"; fi
echo "To stop it later: docker compose down"
