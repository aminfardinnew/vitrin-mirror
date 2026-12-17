#!/bin/bash
# Builds libplist + UxPlay (airplay) static libs for arm64 and x86_64 and merges them (plus OpenSSL) into deps/universal/
set -e
D="$HOME/BezelClone/deps"
build() { # $1 arch, $2 outdir (fresh), $3 openssl prefix
  mkdir -p "$2/plist" "$2/ap"
  A="-arch $1 -mmacosx-version-min=14.0 -O2 -w"
  cd "$D/libplist"
  for f in src/*.c libcnary/*.c; do
    clang $A -Iinclude -Isrc -Ilibcnary/include -DHAVE_STRNDUP=1 -DPACKAGE_VERSION=\"2.6\" -c "$f" -o "$2/plist/$(basename "$f" .c).o"
  done
  cd "$D/UxPlay/lib"
  for f in *.c playfair/*.c fairplay_v2/*.c llhttp/*.c dns_sd/dns_sd.c; do
    clang $A -DNOHOLD -DPLIST_210 -DPLIST_230 -I. -Iplayfair -Ifairplay_v2 -Illhttp -I"$3/include" -I"$D/libplist/include" -c "$f" -o "$2/ap/$(echo "$f" | tr / _).o"
  done
  libtool -static -o "$2/libplist.a" "$2"/plist/*.o 2>/dev/null
  libtool -static -o "$2/libairplay.a" "$2"/ap/*.o 2>/dev/null
}
STAMP=$(date +%s)
build arm64 "$D/obj-arm64-$STAMP" "$D/ossl"
build x86_64 "$D/obj-x86-$STAMP" "$D/ossl-x86"
mkdir -p "$D/universal"
lipo -create "$D/obj-arm64-$STAMP/libplist.a" "$D/obj-x86-$STAMP/libplist.a" -output "$D/universal/libplist.a"
lipo -create "$D/obj-arm64-$STAMP/libairplay.a" "$D/obj-x86-$STAMP/libairplay.a" -output "$D/universal/libairplay.a"
lipo -create "$D/ossl/lib/libcrypto.a" "$D/ossl-x86/lib/libcrypto.a" -output "$D/universal/libcrypto.a"
lipo -info "$D"/universal/*.a
