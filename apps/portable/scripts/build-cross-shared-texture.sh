#!/usr/bin/env bash
# Build the three Desktop shared-texture addons for the isolated Linux-to-Windows local test.
set -Eeuo pipefail
repo="$(git -C "$(dirname "${BASH_SOURCE[0]}")/../../.." rev-parse --show-toplevel)"
[[ "$(uname -s)" == Linux && "$(uname -m)" == x86_64 ]] || { echo 'Linux x86_64 required' >&2; exit 1; }
for tool in x86_64-w64-mingw32-g++ x86_64-w64-mingw32-dlltool x86_64-w64-mingw32-objdump wine winepath node file; do
  command -v "$tool" >/dev/null || { echo "Missing $tool" >&2; exit 1; }
done
headers="$(node -p 'require("node:path").dirname(require.resolve("node-api-headers/package.json", { paths: [process.argv[1]] }))' "$repo/apps/desktop")"
[[ -s "$headers/def/node_api.def" && -s "$headers/include/node_api.h" ]] || { echo 'Node-API headers missing' >&2; exit 1; }
nodeexe="$repo/apps/desktop/.desktop-build/targets/win-x64/runtime/primary-runtime/dependencies/node/bin/node.exe"
[[ -s "$nodeexe" ]] || { echo 'Windows Node runtime missing' >&2; exit 1; }
output="$repo/apps/desktop/lib/native/win32-x64"
mkdir -p "$output"
scratch="$(mktemp -d "${TMPDIR:-$HOME/.cache}/dsh-shared-texture-XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
x86_64-w64-mingw32-dlltool --input-def "$headers/def/node_api.def" --dllname node.exe --output-delaylib "$scratch/libnode-delay.a"
common=(-std=c++17 -O2 -static-libgcc -static-libstdc++ -DNAPI_VERSION=8 -I "$headers/include" -shared)
hook="$repo/apps/portable/src/node-api-host-hook.cc"
native="$repo/apps/desktop/native/shared-texture"
receiver="$repo/packages/shared-texture/frame-forwarding/native"
x86_64-w64-mingw32-g++ "${common[@]}" -DNODE_GYP_MODULE_NAME=dsh_shared_texture_hop \
  -o "$output/shared-texture-hop.node" "$native/hop.cc" "$native/hop-win32.cc" "$scratch/libnode-delay.a" "$hook" -ldelayimp
x86_64-w64-mingw32-g++ "${common[@]}" -DNODE_GYP_MODULE_NAME=dsh_shared_texture_ingress \
  -o "$output/shared-texture-ingress.node" "$native/ingress.cc" "$native/ingress-win32.cc" "$scratch/libnode-delay.a" "$hook" -ldelayimp -lbcrypt -ldxgi
x86_64-w64-mingw32-g++ "${common[@]}" -DNODE_GYP_MODULE_NAME=dsh_frame_forwarding -D_WIN32_WINNT=0x0602 -include stdexcept \
  -o "$output/frame-forwarding.node" "$receiver/receiver.cc" "$receiver/transport.cc" "$receiver/desktop-bridge.cc" \
  "$scratch/libnode-delay.a" "$hook" -ldelayimp -ld3d11 -ldxgi -ladvapi32 -lbcrypt
python3 - "$output" <<'PY'
import pathlib, re, struct, subprocess, sys
root = pathlib.Path(sys.argv[1])
for name in ('shared-texture-hop', 'shared-texture-ingress', 'frame-forwarding'):
    path = root / f'{name}.node'
    data = bytearray(path.read_bytes())
    if data[:2] != b'MZ': raise SystemExit(f'{path}: missing DOS/PE signature')
    pe = struct.unpack_from('<I', data, 0x3c)[0]
    if data[pe:pe + 4] != b'PE\0\0': raise SystemExit(f'{path}: invalid PE signature')
    opt = pe + 24
    if struct.unpack_from('<H', data, opt)[0] != 0x20b: raise SystemExit(f'{path}: expected PE32+')
    image_base = struct.unpack_from('<Q', data, opt + 24)[0]
    directory = opt + 112 + 13 * 8
    old_rva, old_size = struct.unpack_from('<II', data, directory)
    if old_rva == 0 or old_size == 0:
        output = subprocess.check_output(['x86_64-w64-mingw32-nm', '-n', str(path)], text=True)
        matches = re.findall(r'^([0-9a-fA-F]+) [A-Za-z] __DELAY_IMPORT_DESCRIPTOR_\S+$', output, re.M)
        if len(matches) != 1: raise SystemExit(f'{path}: expected one delay-import descriptor, found {len(matches)}')
        struct.pack_into('<II', data, directory, int(matches[0], 16) - image_base, 32)
    path.write_bytes(data)
PY
python3 - "$output" <<'PY'
import pathlib, re, struct, subprocess, sys
root = pathlib.Path(sys.argv[1])
for name in ('shared-texture-hop', 'shared-texture-ingress', 'frame-forwarding'):
    path = root / f'{name}.node'
    data = bytearray(path.read_bytes())
    if data[:2] != b'MZ': raise SystemExit(f'{path}: missing DOS/PE signature')
    pe = struct.unpack_from('<I', data, 0x3c)[0]
    if data[pe:pe + 4] != b'PE\x00\x00': raise SystemExit(f'{path}: invalid PE signature')
    opt = pe + 24
    if struct.unpack_from('<H', data, opt)[0] != 0x20b: raise SystemExit(f'{path}: expected PE32+')
    machine = struct.unpack_from('<H', data, pe + 4)[0]
    if machine != 0x8664: raise SystemExit(f'{path}: expected AMD64 PE machine')
    image_base = struct.unpack_from('<Q', data, opt + 24)[0]
    directory = opt + 112 + 13 * 8
    old_rva, old_size = struct.unpack_from('<II', data, directory)
    if old_rva == 0 or old_size == 0:
        symbols = subprocess.check_output(['x86_64-w64-mingw32-nm', '-n', str(path)], text=True)
        matches = re.findall(r'^([0-9a-fA-F]+) [A-Za-z] __DELAY_IMPORT_DESCRIPTOR_\S+$', symbols, re.M)
        if len(matches) != 1: raise SystemExit(f'{path}: expected one delay-import descriptor, found {len(matches)}')
        struct.pack_into('<II', data, directory, int(matches[0], 16) - image_base, 32)
        path.write_bytes(data)
    imports = subprocess.check_output(['x86_64-w64-mingw32-objdump', '-p', str(path)], text=True)
    ordinary = imports.split('The Import Tables', 1)[1].split('The Function Table', 1)[0]
    if re.search(r'DLL Name: node\.exe', ordinary, re.I): raise SystemExit(f'{path}: eager node.exe import remains')
    data = path.read_bytes()
    delay_rva, delay_size = struct.unpack_from('<II', data, directory)
    if delay_rva == 0 or delay_size < 32: raise SystemExit(f'{path}: invalid PE delay-import directory')
    symbols = subprocess.check_output(['x86_64-w64-mingw32-nm', str(path)], text=True)
    if '__DELAY_IMPORT_DESCRIPTOR_' not in symbols or '__pfnDliNotifyHook2' not in symbols:
        raise SystemExit(f'{path}: delay-import descriptor or host hook missing')
    print(f'{name}: PE32+ AMD64 delay-import binding validated')
PY
cp "$receiver/LICENSE" "$output/frame-forwarding.LICENSE"
python3 - "$output" "$receiver/transport.h" <<'PY'
import hashlib, json, pathlib, re, struct, subprocess, sys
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
