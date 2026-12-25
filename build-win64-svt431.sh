#!/bin/bash
set -xeo pipefail
cd "$(dirname "$0")"

SVT_COMMIT="${SVT_COMMIT:-462771f87694e959cc1d3f9addde23d7015662e3}"
OUTPUT_DIR="${FFBUILD_OUTPUT_DIR:-$PWD/out-win64-svt431}"
BASE_VARIANT_IMAGE="${BASE_VARIANT_IMAGE:-ghcr.io/martineesmaa/ffmpeg-builds/win64-nonfree:latest}"

REPO_LC="${GITHUB_REPOSITORY:-martineesmaa/ffmpeg-builds}"
REPO_LC="${REPO_LC,,}"
LOCAL_IMAGE="local/${REPO_LC}/win64-nonfree:latest"

OVERLAY_DF="$(mktemp "$PWD/.Dockerfile.svt431.XXXXXX")"
trap 'rm -f -- "$OVERLAY_DF"' EXIT

cat >"$OVERLAY_DF" <<EOF
FROM ${BASE_VARIANT_IMAGE}
ARG SVT_COMMIT
RUN set -xe \\
    && export CFLAGS="\$CFLAGS \$STAGE_CFLAGS" CXXFLAGS="\$CXXFLAGS \$STAGE_CXXFLAGS" \\
    && rm -rf "\$FFBUILD_PREFIX/include/svt-av1" "\$FFBUILD_PREFIX/lib/libSvtAv1Enc"* "\$FFBUILD_PREFIX/lib/pkgconfig/SvtAv1Enc.pc" \\
    && rm -rf /tmp/svtav1 \\
    && git clone https://github.com/AOMediaCodec/SVT-AV1.git /tmp/svtav1 \\
    && cd /tmp/svtav1 \\
    && git checkout "\$SVT_COMMIT" \\
    && mkdir build && cd build \\
    && cmake -DCMAKE_TOOLCHAIN_FILE="\$FFBUILD_CMAKE_TOOLCHAIN" \\
             -DCMAKE_BUILD_TYPE=Release \\
             -DCMAKE_INSTALL_PREFIX="\$FFBUILD_PREFIX" \\
             -DBUILD_SHARED_LIBS=OFF \\
             -DBUILD_TESTING=OFF \\
             -DBUILD_APPS=OFF \\
             -DSVT_AV1_LTO=OFF \\
             .. \\
    && make -j"\$(nproc)" \\
    && make install \\
    && SVT_VER="\$(PKG_CONFIG_PATH="\$FFBUILD_PREFIX/lib/pkgconfig" pkg-config --modversion SvtAv1Enc)" \\
    && echo "Installed SvtAv1Enc version: \${SVT_VER}" \\
    && case "\$SVT_VER" in 4.3.1*) ;; *) echo "ERROR: expected SVT-AV1 4.3.1*, got '\$SVT_VER'" >&2; exit 1 ;; esac \\
    && rm -rf /tmp/svtav1
EOF

echo "=== Building overlay image ${LOCAL_IMAGE} with SVT-AV1 ${SVT_COMMIT} ==="
docker build --pull -f "$OVERLAY_DF" -t "$LOCAL_IMAGE" --build-arg SVT_COMMIT="$SVT_COMMIT" .

mkdir -p "$OUTPUT_DIR"
echo "=== Building FFmpeg (win64-nonfree) into ${OUTPUT_DIR} ==="
REGISTRY_OVERRIDE=local FFBUILD_OUTPUT_DIR="$OUTPUT_DIR" ./build.sh win64 nonfree

echo "=== Verifying produced binaries ==="
for bin in ffmpeg.exe ffprobe.exe ffplay.exe; do
    if [[ ! -f "$OUTPUT_DIR/bin/$bin" ]]; then
        echo "ERROR: missing expected binary $OUTPUT_DIR/bin/$bin" >&2
        exit 1
    fi
done
ls -lh "$OUTPUT_DIR/bin/"
echo "=== Done: ${OUTPUT_DIR}/bin/ ==="
