#!/bin/bash
# Fetches the third-party sources Vitrin Mirror is built on (pinned versions) and builds them.
set -e
cd "$(dirname "$0")"
mkdir -p deps && cd deps
[ -d UxPlay ] || { git clone https://github.com/FDH2/UxPlay.git && git -C UxPlay checkout 90adc43ffe041434cc14a4591c9758771b1c2da1; }
[ -d libplist ] || { git clone https://github.com/libimobiledevice/libplist.git && git -C libplist checkout 5f87f0618b7f05508f990c366d6b4bb4ef3349c5; }
[ -f openssl.tgz ] || curl -sL -o openssl.tgz https://github.com/openssl/openssl/releases/download/openssl-3.4.1/openssl-3.4.1.tar.gz
for A in arm64 x86_64; do
  T=$([ $A = arm64 ] && echo darwin64-arm64-cc || echo darwin64-x86_64-cc)
  O=$([ $A = arm64 ] && echo ossl || echo ossl-x86)
  [ -f $O/lib/libcrypto.a ] && continue
  mkdir -p src-$A && tar xzf openssl.tgz -C src-$A --strip-components 1
  (cd src-$A && export MACOSX_DEPLOYMENT_TARGET=14.0 && ./Configure $T no-shared no-tests no-docs no-apps -mmacosx-version-min=14.0 --prefix="$PWD/../$O" && make -j8 build_libs && make install_dev)
done
cd .. && bash build-deps-universal.sh
