# QuakeKube

Host a Quake III Arena match that players can join by opening a link. [QuakeJS](https://github.com/inolen/quakejs) runs in the browser, and a native [ioquake3](https://github.com/ioquake/ioq3) dedicated server runs the match. One Docker image supplies both the game server and the content service.

This fork updates the [original QuakeKube project](https://github.com/criticalstack/quake-kube), which Critical Stack archived in 2021.

## What changed in this fork?

- **Automatic join.** The browser connects as soon as the client loads. A link can also set the player's name, so players can skip the join form.
- **Updated server.** The image builds ioquake3 from [commit `52088b9e`](https://github.com/ioquake/ioq3/commit/52088b9eae247d8e321c8dc1fb49a879652854f9) from November 2026 and runs on Alpine Linux 3.24.4.
- **Updated Go dependencies.** The browser gateway includes the [Gorilla WebSocket masking fix](https://pkg.go.dev/vuln/GO-2026-6278).
- **Read-only map hosting.** Administrators install maps on disk. The content service has no HTTP upload endpoint and can run with a read-only asset mount.

The [Dockerfile](Dockerfile) pins the base images by digest, checks the engine archive against a SHA-256 checksum, and verifies the Go modules. It regenerates the embedded browser files and runs `go test ./...` before compiling the gateway. The tests cover parts of the content and server configuration code.

## Run a local match with Docker

You need Docker with Linux containers, a POSIX shell, and the two Quake III demo distribution files listed below. The image does not include game data. Use files you have permission to serve.

### 1. Build the image

Run these commands from the repository root. Keep the same shell open for the remaining steps.

```sh
docker build -t quake-kube:local .
Q3_HOME="$(mktemp -d)"
mkdir "$Q3_HOME/assets" "$Q3_HOME/game"
printf 'Copy the two installers into %s/assets\n' "$Q3_HOME"
```

Copy these files into the printed directory. Keep their original names and leave them packed.

```text
assets/
  linuxq3ademo-1.11-6.x86.gz.sh
  linuxq3apoint-1.32b-3.x86.run
```

### 2. Configure the match and serve the files

This example starts a free-for-all on The Longest Yard. Bots fill empty slots until there are two players. An empty `server.password` disables remote console access for this local match.

```sh
cat > "$Q3_HOME/config.yaml" <<'YAML'
server:
  hostname: "QuakeKube"
  password: ""
bot:
  minPlayers: 2
maps:
  - name: q3dm17
    type: FreeForAll
    fragLimit: 25
    timeLimit: 15m
YAML

docker network create quake-local
docker run -d --rm --name quake-content --network quake-local \
  -v "$Q3_HOME/assets:/assets:ro" \
  quake-kube:local content --assets-dir=/assets
```

### 3. Start the game and join

Read the [Quake III demo license](internal/quake/server/eula.go) first. Run the following command with `--agree-eula` only if you accept the terms.

```sh
docker run -d --rm --name quake-game --network quake-local \
  -p 127.0.0.1:8080:8080 \
  -v "$Q3_HOME/game:/game" \
  -v "$Q3_HOME/config.yaml:/config.yaml:ro" \
  quake-kube:local server --agree-eula \
  --config=/config.yaml --assets-dir=/game \
  --content-server=http://quake-content:9090 \
  --server-addr=127.0.0.1:27960
```

On first launch, the server downloads the two installers from the content service, extracts the game packs into its writable directory, and generates `baseq3/server.cfg`.

Open [localhost:8080](http://localhost:8080/) to play, or [join as Ranger](http://localhost:8080/?set%20name%20Ranger). The first visit also downloads game data to the browser.

If the page is still starting, check `docker logs quake-game`. The [server info endpoint](http://localhost:8080/info) shows the current map once the engine responds.

### Stop the match

```sh
docker stop quake-game quake-content
docker network rm quake-local
```

Docker removes the containers when they stop. The configuration and extracted files remain under `$Q3_HOME`. For a permanent installation, use a persistent directory in place of the temporary one.

## Configure your server

The [sample configuration](config.yaml) shows map rotation, match limits, and bots. Adjust the map list to match your installed files. Replace the sample's default remote console password before exposing a server.

| Setting | Purpose |
| --- | --- |
| `game.password` | Password required to join the match |
| `server.password` | Remote console (RCON) password for administration |
| `server.maxClients` | Maximum number of connected players |
| `bot.minPlayers` | Target player count, including bots |
| `maps` | Ordered rotation with optional per-map limits |

Keep credentials out of join links. URLs can appear in browser history and access logs.

### Add a custom map

1. Stop both containers. Copy the same `.pk3` file into `assets/baseq3/` and `game/baseq3/` under your data directory. Create the directories if needed. The browser downloads from the first copy, and the engine loads the second.
2. Add the map's internal BSP name, without the extension, to `maps` in your configuration.
3. Run both `docker run` commands again. The content service builds its file list on the first manifest request and caches it until restart.

## Networking and Kubernetes

The browser uses one address for HTTP downloads and WebSocket traffic. The gateway forwards game packets to ioquake3 over UDP and proxies asset requests to the content service.

| Process | Default port | Role |
| --- | --- | --- |
| Browser gateway | TCP 8080 | Game page, WebSocket, assets, `/info`, `/status`, and `/metrics` |
| Content service | TCP 9090 | Internal file catalog and downloads |
| Dedicated engine | UDP 27960 | Game traffic from the gateway |

The Docker example binds the browser port to localhost. For remote players, put the gateway behind an HTTPS reverse proxy that supports WebSocket upgrades. Browser players only need the gateway. Restrict access to monitoring endpoints as appropriate.

Use [example.yaml](example.yaml) as a reference for the two-container Pod. It still points to the original image and an external content source. Before deploying this fork:

- Publish your built image to a registry your cluster can reach and use it for both containers.
- Replace the seed URL with a populated, read-only content volume. Give the game container a separate writable directory and set `--assets-dir` explicitly for each container.
- In a shared Pod, use `--content-server=http://127.0.0.1:9090`. Mount your configuration, review the license flag, and expose the gateway on TCP 8080.

## Credits and licensing

QuakeKube builds on [Critical Stack's original project](https://github.com/criticalstack/quake-kube), [QuakeJS](https://github.com/inolen/quakejs), and [ioquake3](https://github.com/ioquake/ioq3). The original project also drew on [begleysm/quakejs](https://github.com/begleysm/quakejs) for browser assets and setup guidance.

See the [repository license](LICENSE). The engine, browser client, and Quake III game data have their own licensing terms.
