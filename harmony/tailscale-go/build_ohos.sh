#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HARMONY_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

GO_BIN="${GO_BIN:-$(command -v go || true)}"
OHOS_SDK_NATIVE="${OHOS_SDK_NATIVE:-/Applications/DevEco-Studio.app/Contents/sdk/default/openharmony/native}"
OHOS_LLVM="${OHOS_SDK_NATIVE}/llvm/bin"

OUT_LIB_DIR="${HARMONY_DIR}/entry/libs/arm64-v8a"
OUT_INC_DIR="${HARMONY_DIR}/entry/src/main/cpp/include"
OUT_SO="${OUT_LIB_DIR}/liborca_tsnet.so"
OUT_H="${OUT_INC_DIR}/liborca_tsnet.h"

mkdir -p "${OUT_LIB_DIR}" "${OUT_INC_DIR}"

if [[ -z "${GO_BIN}" || ! -x "${GO_BIN}" ]]; then
  echo "error: Go binary not found in PATH; install Go 1.27+ or set GO_BIN=/path/to/go" >&2
  exit 1
fi
if [[ ! -x "${OHOS_LLVM}/aarch64-unknown-linux-ohos-clang" ]]; then
  echo "error: OHOS clang not found at ${OHOS_LLVM}/aarch64-unknown-linux-ohos-clang" >&2
  exit 1
fi

cd "${SCRIPT_DIR}"
ORIG_GOROOT="$("${GO_BIN}" env GOROOT)"
OVERLAY_DIR="$(mktemp -d)"
trap 'rm -rf "${OVERLAY_DIR}"' EXIT

# Build a temporary GOROOT copy of src/runtime with OHOS musl-safe pthread TLS
# (avoids Go's GOMODCACHE overlay restriction and eliminates initial-exec R_AARCH64_TLS_TPREL64).
PATCHED_GOROOT="${OVERLAY_DIR}/goroot"
mkdir -p "${PATCHED_GOROOT}/src"
for item in bin pkg lib go.env; do
  if [[ -e "${ORIG_GOROOT}/${item}" ]]; then
    ln -s "${ORIG_GOROOT}/${item}" "${PATCHED_GOROOT}/${item}"
  fi
done
for src_item in "${ORIG_GOROOT}/src/"*; do
  base="$(basename "${src_item}")"
  if [[ "${base}" != "runtime" && "${base}" != "net" ]]; then
    ln -s "${src_item}" "${PATCHED_GOROOT}/src/${base}"
  fi
done
cp -R "${ORIG_GOROOT}/src/runtime" "${PATCHED_GOROOT}/src/runtime"
cp -R "${ORIG_GOROOT}/src/net" "${PATCHED_GOROOT}/src/net"
chmod -R u+w "${PATCHED_GOROOT}/src/runtime" "${PATCHED_GOROOT}/src/net"

cp "${SCRIPT_DIR}/ohos-overlay/ohos_tls_arm64.s" "${PATCHED_GOROOT}/src/runtime/tls_arm64.s"
cp "${SCRIPT_DIR}/ohos-overlay/ohos_rt0_linux_arm64.s" "${PATCHED_GOROOT}/src/runtime/rt0_linux_arm64.s"
cat "${SCRIPT_DIR}/ohos-overlay/ohos_tls_cgo.c.inc" >> "${PATCHED_GOROOT}/src/runtime/cgo/linux_syscall.c"

python3 -c '
import sys
p = sys.argv[1]
s = open(p).read()
t1 = """func interfaceTable(ifindex int) ([]Interface, error) {
\ttab, err := syscall.NetlinkRIB(syscall.RTM_GETLINK, syscall.AF_UNSPEC)
\tif err != nil {
\t\treturn nil, os.NewSyscallError("netlinkrib", err)
\t}"""
r1 = """func interfaceTable(ifindex int) ([]Interface, error) {
\ttab, err := syscall.NetlinkRIB(syscall.RTM_GETLINK, syscall.AF_UNSPEC)
\tif err != nil {
\t\tif ohosIsNetlinkDenied(err) {
\t\t\treturn ohosFallbackInterfaceTable(ifindex), nil
\t\t}
\t\treturn nil, os.NewSyscallError("netlinkrib", err)
\t}"""
assert t1 in s, "interfaceTable pattern not found"
s = s.replace(t1, r1, 1)

t2 = """func interfaceAddrTable(ifi *Interface) ([]Addr, error) {
\ttab, err := syscall.NetlinkRIB(syscall.RTM_GETADDR, syscall.AF_UNSPEC)
\tif err != nil {
\t\treturn nil, os.NewSyscallError("netlinkrib", err)
\t}"""
r2 = """func interfaceAddrTable(ifi *Interface) ([]Addr, error) {
\ttab, err := syscall.NetlinkRIB(syscall.RTM_GETADDR, syscall.AF_UNSPEC)
\tif err != nil {
\t\tif ohosIsNetlinkDenied(err) {
\t\t\treturn ohosFallbackInterfaceAddrTable(ifi), nil
\t\t}
\t\treturn nil, os.NewSyscallError("netlinkrib", err)
\t}"""
assert t2 in s, "interfaceAddrTable pattern not found"
s = s.replace(t2, r2, 1)
open(p, "w").write(s)
' "${PATCHED_GOROOT}/src/net/interface_linux.go"
cat "${SCRIPT_DIR}/ohos-overlay/ohos_interface_linux.go.inc" >> "${PATCHED_GOROOT}/src/net/interface_linux.go"

cat <<'EOF' >> "${PATCHED_GOROOT}/src/runtime/cgo/linux.go"

//go:cgo_import_static _cgo_ohos_get_g
//go:linkname _cgo_ohos_get_g _cgo_ohos_get_g
//go:linkname cgo_ohos_get_g runtime.cgo_ohos_get_g
var _cgo_ohos_get_g byte
var cgo_ohos_get_g = unsafe.Pointer(&_cgo_ohos_get_g)

//go:cgo_import_static _cgo_ohos_set_g
//go:linkname _cgo_ohos_set_g _cgo_ohos_set_g
//go:linkname cgo_ohos_set_g runtime.cgo_ohos_set_g
var _cgo_ohos_set_g byte
var cgo_ohos_set_g = unsafe.Pointer(&_cgo_ohos_set_g)
EOF

if ! grep -q '"unsafe"' "${PATCHED_GOROOT}/src/runtime/stubs_arm64.go"; then
  python3 -c '
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("package runtime\n", "package runtime\n\nimport \"unsafe\"\n", 1)
open(p, "w").write(s)
' "${PATCHED_GOROOT}/src/runtime/stubs_arm64.go"
fi
cat <<'EOF' >> "${PATCHED_GOROOT}/src/runtime/stubs_arm64.go"

var cgo_ohos_get_g unsafe.Pointer
var cgo_ohos_set_g unsafe.Pointer
EOF

TS_OMIT_TAGS="ts_omit_aws,ts_omit_bird,ts_omit_capture,ts_omit_cli,ts_omit_completion,ts_omit_drive,ts_omit_kube,ts_omit_portmapper,ts_omit_posture,ts_omit_printer,ts_omit_relayserver,ts_omit_ssh,ts_omit_syspolicy,ts_omit_tap,ts_omit_tpm,ts_omit_webclient"

echo "==> Building liborca_tsnet.so for HarmonyOS arm64-v8a (musl pthread TLS)..."
GOROOT="${PATCHED_GOROOT}" \
GOTOOLCHAIN=local \
GOOS=linux \
GOARCH=arm64 \
CGO_ENABLED=1 \
CC="${OHOS_LLVM}/aarch64-unknown-linux-ohos-clang" \
CXX="${OHOS_LLVM}/aarch64-unknown-linux-ohos-clang++" \
AR="${OHOS_LLVM}/llvm-ar" \
CGO_LDFLAGS="-fuse-ld=lld -Wl,-soname,liborca_tsnet.so" \
CGO_LDFLAGS_ALLOW="-Wl,-soname,.*" \
"${PATCHED_GOROOT}/bin/go" build \
  -buildmode=c-shared \
  -trimpath \
  -ldflags="-s -w" \
  -tags="${TS_OMIT_TAGS}" \
  -o "${OUT_SO}" \
  .

if [[ -f "${OUT_LIB_DIR}/liborca_tsnet.h" ]]; then
  mv -f "${OUT_LIB_DIR}/liborca_tsnet.h" "${OUT_H}"
fi

"${OHOS_LLVM}/llvm-strip" --strip-unneeded "${OUT_SO}"

echo "==> Built ${OUT_SO}"
ls -lh "${OUT_SO}"
echo "==> ELF dynamic dependencies:"
"${OHOS_LLVM}/llvm-readelf" -d "${OUT_SO}" | grep -E "NEEDED|SONAME" || true
echo "==> TLS relocations (must be empty for musl dlopen):"
"${OHOS_LLVM}/llvm-readelf" -r "${OUT_SO}" | grep -i tls || echo "(none)"
