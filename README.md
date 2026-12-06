# QuakeKube

Host a Quake III Arena match for browser players and compatible native clients. [QuakeJS](https://github.com/inolen/quakejs) runs in the browser, and a native [ioquake3](https://github.com/ioquake/ioq3) dedicated server runs the match. One Docker image supplies both the game server and the content service.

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
  -p 127.0.0.1:9090:9090/tcp \
  -v "$Q3_HOME/assets:/assets:ro" \
  quake-kube:local content --assets-dir=/assets
```

### 3. Start the game and join

Read the [Quake III demo license](internal/quake/server/eula.go) first. Run the following command with `--agree-eula` only if you accept the terms.

```sh
docker run -d --rm --name quake-game --network quake-local \
  -p 127.0.0.1:8080:8080/tcp \
  -p 127.0.0.1:27960:27960/udp \
  -v "$Q3_HOME/game:/game" \
  -v "$Q3_HOME/config.yaml:/config.yaml:ro" \
  quake-kube:local server --agree-eula \
  --config=/config.yaml --assets-dir=/game \
  --content-server=http://quake-content:9090 \
  --server-addr=0.0.0.0:27960
```

On first launch, the server downloads the two installers from the content service, extracts the game packs into its writable directory, and generates `baseq3/server.cfg`.

Open [localhost:8080](http://localhost:8080/) to play, or [join as Ranger](http://localhost:8080/?set%20name%20Ranger). The first visit also downloads game data to the browser.

For a local native client, open the game console and enter `/connect 127.0.0.1:27960`. The [content manifest](http://localhost:9090/assets/manifest.json) lists the files served to browsers. Native clients need compatible game data and the selected map installed locally.

If the page is still starting, check `docker logs quake-game`. The [server info endpoint](http://localhost:8080/info) shows the current map once the engine responds.

### Stop the match

```sh
docker stop quake-game quake-content
docker network rm quake-local
```

Docker removes the containers when they stop. The configuration and extracted files remain under `$Q3_HOME`. For a permanent installation, use a persistent directory in place of the temporary one.

## Configure your server

The [sample configuration](config.yaml) shows map rotation, match limits, and bots. Adjust the map list to match your installed files. The example leaves remote administration disabled. To enable it, supply a strong password through a private configuration file.

| Setting | Purpose |
| --- | --- |
| `game.password` | Password required to join the match |
| `server.password` | Remote console (RCON) password for administration |
| `server.maxClients` | Maximum number of connected players |
| `bot.minPlayers` | Target player count, including bots |
| `maps` | Ordered rotation with optional per-map limits |

Keep credentials out of join links. URLs can appear in browser history and access logs.

### Add a custom map with Docker

1. Stop both containers. Copy the same `.pk3` file into `assets/baseq3/` and `game/baseq3/` under your data directory. Create the directories if needed. The browser downloads from the first copy, and the engine loads the second.
2. Add the map's internal BSP name, without the extension, to `maps` in your configuration.
3. Run both `docker run` commands again. The content service builds its file list on the first manifest request and caches it until restart.

## Deploy on Kubernetes

[example.yaml](example.yaml) runs one match per Pod. The two containers share a network. The browser gateway forwards WebSocket packets to the same UDP engine that native clients reach directly. The content service serves the file catalog and game downloads.

### Prepare the deployment

1. **Make the image available.** Build it as shown above. For a local cluster, load `quake-kube:local` into each eligible node's container runtime. For example, use `kind load docker-image quake-kube:local` with the default kind cluster. For other clusters, push the image to your registry and replace both image references in the manifest, preferably with a digest.
2. **Supply the game files.** Create and populate a PersistentVolumeClaim named `quake-assets` in the deployment namespace. Place the two packed installers listed above at the volume root. Put optional custom map packs in `baseq3/*.pk3`. The containers run as UID and GID 10001 and need read access. Keep private files off this volume.
3. **Review the configuration and license.** The ConfigMap contains a copy of [config.yaml](config.yaml). Edit the embedded copy to change the rotation. The example starts on `q3dm17` and rotates to `q3dm7`. Read the [demo license](internal/quake/server/eula.go). If you accept it, uncomment `- --agree-eula` in the server arguments. The server exits while this flag is absent.
4. **Check access.** The Service requests the three NodePorts below. Make sure they are available. Limit access with your network firewall. For public browser access, use an HTTPS reverse proxy with WebSocket support and restrict monitoring endpoints such as `/metrics`.

Apply the manifest in the namespace containing the claim:

```sh
kubectl apply -f example.yaml
kubectl rollout status deployment/quake
kubectl get service quake
```

The server readiness probe checks `/info`, which queries the engine. If startup fails, inspect `kubectl logs deployment/quake -c server` and `kubectl logs deployment/quake -c content-server`.

### Join the same match

Replace `NODE_IP` with a reachable Kubernetes node address. Local clusters running inside a VM or container may need additional port mappings. Preserve UDP when forwarding the game port.

| Access | NodePort | Pod port | How to connect |
| --- | --- | --- | --- |
| Browser and WebSocket | 30001/TCP | 8080/TCP | Open `http://NODE_IP:30001/` |
| Direct content downloads | 30002/TCP | 9090/TCP | Inspect `http://NODE_IP:30002/assets/manifest.json` |
| Native Quake client | 30003/UDP | 27960/UDP | Enter `/connect NODE_IP:30003` in the game console |

The browser can fetch assets through the gateway on port 30001. Port 30002 also exposes the content service directly. Opening that port does not configure automatic downloads for native clients. Use a compatible client and matching game packs, including custom maps.

### Storage and updates

Both containers mount the claim read-only. At startup the server copies optional map packs into its writable game directory and extracts the demo files there. Kubernetes discards that directory when the Pod is replaced. Keep the original installers and custom maps on the claim.

After changing files on the claim, restart the Deployment to refresh the catalog and game files. For a new map, also update the ConfigMap rotation and reapply the manifest. Replacing the single Pod interrupts the match.

```sh
kubectl rollout restart deployment/quake
kubectl rollout status deployment/quake
```

The example sets CPU and memory limits for a small match. Adjust them for larger packs or more players. Store any administrative credentials in a privately mounted configuration, such as a Kubernetes Secret.

## Credits and licensing

QuakeKube builds on [Critical Stack's original project](https://github.com/criticalstack/quake-kube), [QuakeJS](https://github.com/inolen/quakejs), and [ioquake3](https://github.com/ioquake/ioq3). The original project also drew on [begleysm/quakejs](https://github.com/begleysm/quakejs) for browser assets and setup guidance.

See the [repository license](LICENSE). The engine, browser client, and Quake III game data have their own licensing terms.
