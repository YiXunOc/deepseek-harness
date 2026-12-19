#!/usr/bin/env bash
# Build the three Desktop shared-texture addons for the isolated Linux-to-Windows local test.
set -Eeuo pipefail
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")/../../.." rev-parse --show-toplevel)"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || { echo 'Linux x86_64 required' >&2; exit 1; }
for tool in x86_64-w64-mingw32-g++ x86_64-w64-mingw32-dlltool x86_64-w64-mingw32-objdump wine winepath node file; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
headers="$repo/node_modules/node-api-headers"
[[ -s "$headers/def/node_api.def" && -s "$headers/include/node_api.h" ]] || { echo 'Node-API headers missing' >&2; exit 1; }
nodeexe="$repo/apps/desktop/.desktop-build/targets/win-x64/runtime/primary-runtime/dependencies/node/bin/node.exe"
[[ -s "$nodeexe" ]] || { echo 'Windows Node runtime missing' >&2; exit 1; }
output="$repo/apps/desktop/lib/native/win32-x64"
mkdir -p "$output"
scratch="$(mktemp -d "${TMPDIR:-$HOME/.cache}/dsh-shared-texture-XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
x86_64-w64-mingw32-dlltool --input-def "$headers/def/node_api.def" --dllname node.exe --output-lib "$scratch/libnode.a"
common=(-std=c++17 -O2 -static-libgcc -static-libstdc++ -DNAPI_VERSION=8 -I "$headers/include" -shared)
native="$repo/apps/desktop/native/shared-texture"
receiver="$repo/packages/shared-texture/frame-forwarding/native"
x86_64-w64-mingw32-g++ "${common[@]}" -DNODE_GYP_MODULE_NAME=dsh_shared_texture_hop \
  -o "$output/shared-texture-hop.node" "$native/hop.cc" "$native/hop-win32.cc" "$scratch/libnode.a"
x86_64-w64-mingw32-g++ "${common[@]}" -DNODE_GYP_MODULE_NAME=dsh_shared_texture_ingress \
  -o "$output/shared-texture-ingress.node" "$native/ingress.cc" "$native/ingress-win32.cc" "$scratch/libnode.a" -lbcrypt -ldxgi
x86_64-w64-mingw32-g++ "${common[@]}" -DNODE_GYP_MODULE_NAME=dsh_frame_forwarding -D_WIN32_WINNT=0x0602 -include stdexcept \
  -o "$output/frame-forwarding.node" "$receiver/receiver.cc" "$receiver/transport.cc" "$receiver/desktop-bridge.cc" \
  "$scratch/libnode.a" -ld3d11 -ldxgi -ladvapi32 -lbcrypt
cp "$receiver/LICENSE" "$output/frame-forwarding.LICENSE"
python3 - "$output" "$receiver/transport.h" <<'PY'
import hashlib, json, pathlib, re, sys
out, header = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]).read_text()
match = re.search(r'DSH_FRAME_FORWARDING_PROTOCOL_VERSION (\d+)', header)
if match is None: raise SystemExit('Missing frame-forwarding protocol version')
for name in ('shared-texture-hop', 'shared-texture-ingress', 'frame-forwarding'):
    record = {'platform': 'win32-x64'}
    if name == 'frame-forwarding':
        record.update(protocolVersion=int(match.group(1)), capabilities=['transferable-tx', 'producer-local-handles'])
    record['sha256'] = hashlib.sha256((out / (name + '.node')).read_bytes()).hexdigest()
    (out / (name + '.json')).write_text(json.dumps(record, indent=2) + '\n')
PY
for name in shared-texture-hop shared-texture-ingress frame-forwarding; do
  addon="$output/$name.node"
  file "$addon" | grep -q 'PE32+ executable (DLL).*x86-64'
  if x86_64-w64-mingw32-objdump -p "$addon" | grep -Eq 'DLL Name: (libgcc_s_seh-1|libstdc\+\+-6)\.dll'; then
    echo "Unexpected MinGW runtime DLL dependency: $addon" >&2; exit 1
  fi
  timeout 40 wine "$nodeexe" -e 'try { require(process.argv[1]); process.exit(0) } catch { process.exit(37) }' "$(winepath -w "$addon")" >/dev/null 2>&1
  echo "verified Windows Node load: $name"
done
node --input-type=module -e "import { verifySharedTextureAddons } from './apps/desktop/scripts/verify-shared-texture.mjs'; await verifySharedTextureAddons('./apps/desktop', { platform: 'win32', arch: 'x64' })"
echo 'SHARED_TEXTURE_OK'
